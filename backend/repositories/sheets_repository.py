"""
backend/repositories/sheets_repository.py — Acceso a Google Sheets sin Streamlit.

Decisión de arquitectura: toda la lógica de red (gspread) vive en esta clase.
No hay @st.cache_resource ni @st.cache_data aquí — esas son decisiones del
consumidor (Streamlit en frontend/streamlit/cache_adapters.py, FastAPI con
su propio cache, tests con mocks).

Uso desde Streamlit:  frontend/streamlit/cache_adapters.py
Uso desde FastAPI:    instanciar SheetsRepository con credenciales de os.environ
Uso desde tests:      instanciar con credenciales de fixture o mock

Logging: usa el módulo estándar 'logging' en lugar de st.session_state,
para que funcione igual en Streamlit, FastAPI y tests.
"""
import re
import logging
import concurrent.futures
import threading
import gspread
import gspread.exceptions
import gspread.utils
import pandas as pd
from datetime import date as date_type, timedelta
from google.oauth2.service_account import Credentials
from tenacity import retry, wait_exponential, stop_after_attempt, retry_if_exception

from backend.core.config import (
    SCOPES, SHEET_NAME,
    WORKSHEET_CATALOGO, WORKSHEET_VENTAS, WORKSHEET_COTIZACIONES,
    WORKSHEET_PRECIOS_COMPLETOS,
    hoy_peru, fmt_precio, ML_BASE_DISPENSACION, es_decant, COLUMNAS_VENTAS,
)
from backend.services.cotizacion_service import construir_items_txt
logger = logging.getLogger(__name__)


class StockUpdateError(Exception):
    """La venta se guardó correctamente pero el descuento de stock falló."""
    def __init__(self, id_compra: str, causa: Exception):
        self.id_compra = id_compra
        self.causa = causa
        super().__init__(str(causa))


class PerfumeNoEncontradoError(Exception):
    """ID_Perfume no existe en el catálogo — distinto de un catálogo mal formado/vacío."""


class SheetsRepository:
    """
    Encapsula todo el acceso a datos de Google Sheets.

    Sin dependencias de Streamlit — puede usarse desde cualquier contexto
    (FastAPI, scripts, tests). El caching es responsabilidad del consumidor.

    Ejemplo de uso en FastAPI:
        import os, json
        from backend.repositories.sheets_repository import SheetsRepository
        creds = json.loads(os.environ["GCP_SERVICE_ACCOUNT"])
        repo = SheetsRepository(creds)
        df = repo.fetch_catalog()
    """

    def __init__(self, credentials_info: dict):
        self._credentials_info = credentials_info
        self._client: gspread.Client | None = None
        self._spreadsheet: gspread.Spreadsheet | None = None
        self._worksheets: dict[str, gspread.Worksheet] = {}
        # RLock (no Lock): _get_worksheet -> _get_spreadsheet -> _get_client se
        # llaman anidados bajo el mismo lock. Necesario desde que
        # register_complete_sale lanza fetch_catalog() en un hilo de fondo
        # mientras el hilo principal sigue con append_sale_rows() — sin esto,
        # ambos hilos podian ver _client/_spreadsheet en None a la vez y
        # crear/descartar clientes gspread duplicados.
        self._conn_lock = threading.RLock()

    # ── Conexión ──────────────────────────────────────────────────────────────

    def _get_client(self) -> gspread.Client:
        if self._client is None:
            with self._conn_lock:
                if self._client is None:
                    creds = Credentials.from_service_account_info(
                        self._credentials_info, scopes=SCOPES
                    )
                    self._client = gspread.authorize(creds)
        return self._client

    def _get_spreadsheet(self) -> gspread.Spreadsheet:
        if self._spreadsheet is None:
            with self._conn_lock:
                if self._spreadsheet is None:
                    self._spreadsheet = self._get_client().open(SHEET_NAME)
        return self._spreadsheet

    def _get_worksheet(self, name: str) -> gspread.Worksheet:
        if name not in self._worksheets:
            with self._conn_lock:
                if name not in self._worksheets:
                    self._worksheets[name] = self._get_spreadsheet().worksheet(name)
        return self._worksheets[name]

    def invalidate_connection(self) -> None:
        """Fuerza reconexión en el próximo acceso (útil tras errores de red)."""
        with self._conn_lock:
            self._client = None
            self._spreadsheet = None
            self._worksheets.clear()

    # ── Resiliencia ───────────────────────────────────────────────────────────

    @staticmethod
    def _es_rate_limit(exc: Exception) -> bool:
        return (
            isinstance(exc, gspread.exceptions.APIError)
            and getattr(getattr(exc, "response", None), "status_code", None) == 429
        )

    def _ejecutar_con_reintento(self, fn, contexto: str, *, idempotente: bool = True):
        """
        Envuelve fn() con resiliencia ante errores de la API de Google.
        - 429 Rate Limit: backoff exponencial (2s → 60s, 5 intentos). Seguro
          siempre: Google rechaza la request antes de aplicarla.
        - Otros errores: reconecta y, solo si idempotente, reintenta una vez.

        idempotente=False para appends (append_rows): un timeout de red puede
        llegar DESPUÉS de que Sheets ya escribió las filas — reintentar a
        ciegas las duplicaría. Se reconecta y se relanza el error; quien
        llama decide (ver _append_rows_verificado, que verifica y reintenta).
        Lecturas y escrituras de valor absoluto (update/batch_update de una
        celda a un valor fijo) sí son idempotentes: repetirlas da lo mismo.
        """
        @retry(
            retry=retry_if_exception(self._es_rate_limit),
            wait=wait_exponential(multiplier=1, min=2, max=60),
            stop=stop_after_attempt(5),
            reraise=True,
        )
        def _intentar():
            return fn()

        try:
            return _intentar()
        except Exception as e:
            if self._es_rate_limit(e):
                logger.error(f"[{contexto}] Rate limit persistente tras 5 intentos")
                raise
            self.invalidate_connection()
            if not idempotente:
                logger.error(
                    f"[{contexto}] {type(e).__name__} — escritura no idempotente, "
                    f"sin reintento (pudo haberse aplicado): {e}"
                )
                raise
            logger.warning(f"[{contexto}] {type(e).__name__} — reconectando y reintentando...")
            return fn()

    # ── Helpers internos ──────────────────────────────────────────────────────

    @staticmethod
    def _make_tag_set(valor_str) -> frozenset:
        """Normaliza un CSV de etiquetas a frozenset para filtrado O(1)."""
        if not valor_str or str(valor_str).strip().lower() in ("", "nan", "none"):
            return frozenset()
        return frozenset(
            v.strip().lower().capitalize()
            for v in str(valor_str).split(",")
            if v.strip()
        )

    @staticmethod
    def _parse_fecha(v):
        """Convierte serial numérico de Sheets o string a pd.Timestamp."""
        if v is None or v == "":
            return pd.NaT
        if isinstance(v, (int, float)):
            try:
                return pd.Timestamp(date_type(1899, 12, 30) + timedelta(days=int(v)))
            except Exception:
                return pd.NaT
        return pd.to_datetime(str(v).strip(), errors="coerce")

    @staticmethod
    def _extraer_ids_numericos(ids_col) -> list[int]:
        return [
            int(m.group(1))
            for id_val in ids_col
            if (m := re.search(r"(\d+)", str(id_val)))
        ]

    # ── Lecturas ──────────────────────────────────────────────────────────────

    def fetch_catalog(self, enrich: bool = True) -> pd.DataFrame:
        """
        Carga el catálogo completo. Por defecto lo enriquece con columnas
        pre-computadas para filtrado (búsqueda, tags). enrich=False evita ese
        costo cuando solo se necesitan columnas crudas (ej. localizar una fila
        por ID_Perfume para un ajuste puntual de Stock_ml).
        """
        def _fetch():
            return self._get_worksheet(WORKSHEET_CATALOGO).get_all_records(
                value_render_option="UNFORMATTED_VALUE"
            )

        datos = self._ejecutar_con_reintento(_fetch, "fetch_catalog")
        df = pd.DataFrame(datos)

        if not df.empty:
            df["fila_sheet"] = range(2, len(df) + 2)
            for col in ["precio", "costo", "ml_disponibles", "stock", "Stock_ml"]:
                if col in df.columns:
                    df[col] = pd.to_numeric(df[col], errors="coerce").fillna(0)

            if enrich:
                # Columnas pre-computadas para filtrado eficiente
                if "Nombre" in df.columns:
                    df["Nombre_lower"] = df["Nombre"].str.lower().fillna("")
                if "Marca" in df.columns:
                    df["Marca_lower"] = df["Marca"].str.lower().fillna("")
                    df["Marca_limpia"] = df["Marca"].str.strip().str.strip("*").str.strip()

                for col in ["Notas", "Perfil_Olfativo", "ocasion", "estacion", "hora"]:
                    if col in df.columns:
                        df[f"{col}_set"] = df[col].apply(self._make_tag_set)

        return df

    def fetch_sales(self) -> pd.DataFrame:
        """Carga ventas, parsea fechas y filtra anuladas."""
        def _fetch():
            return self._get_worksheet(WORKSHEET_VENTAS).get_all_records(
                value_render_option="UNFORMATTED_VALUE"
            )

        datos = self._ejecutar_con_reintento(_fetch, "fetch_sales")
        if not datos:
            return pd.DataFrame()

        df = pd.DataFrame(datos)

        if not df.empty:
            if "Fecha" in df.columns:
                df["Fecha"] = df["Fecha"].apply(self._parse_fecha)
            for col in ["Precio_Cobrado", "Ml_Vendido", "precio", "cantidad", "total", "ml"]:
                if col in df.columns:
                    df[col] = pd.to_numeric(df[col], errors="coerce").fillna(0)
            for col in ["ID_Compra", "ID_Perfume", "Comprador", "Celular"]:
                if col in df.columns:
                    df[col] = df[col].astype(str)
            df["fila_sheet"] = range(2, len(df) + 2)
            if "Estado" in df.columns:
                df = df[df["Estado"] != "Anulado"].reset_index(drop=True)
                df["fila_sheet"] = df["fila_sheet"].astype(int)

        return df

    def fetch_quotes(self) -> pd.DataFrame:
        """Carga cotizaciones con fechas parseadas."""
        def _fetch():
            return self._get_worksheet(WORKSHEET_COTIZACIONES).get_all_records(
                value_render_option="UNFORMATTED_VALUE"
            )

        datos = self._ejecutar_con_reintento(_fetch, "fetch_quotes")
        if not datos:
            return pd.DataFrame()

        df = pd.DataFrame(datos)

        if not df.empty:
            df["fila_sheet"] = range(2, len(df) + 2)
            if "Fecha" in df.columns:
                df["Fecha"] = df["Fecha"].apply(self._parse_fecha)
            if "Total" in df.columns:
                df["Total"] = pd.to_numeric(df["Total"], errors="coerce").fillna(0)

        return df

    def fetch_precios_completos(self) -> pd.DataFrame:
        """
        Carga precios de frascos completos desde Precios_Completos.
        Descarta filas sin ID_Perfume (arrastre de fórmulas más allá de los
        datos, que en Marca/Nombre produce #N/A pero en ID_Perfume queda vacío).
        Columnas resultantes: ID_Perfume (str), Ml (int), Precio (float).
        """
        def _fetch():
            return self._get_worksheet(WORKSHEET_PRECIOS_COMPLETOS).get_all_records(
                value_render_option="UNFORMATTED_VALUE"
            )

        datos = self._ejecutar_con_reintento(_fetch, "fetch_precios_completos")
        if not datos:
            return pd.DataFrame(columns=["ID_Perfume", "Ml", "Precio"])

        df = pd.DataFrame(datos)
        df = df[df["ID_Perfume"].astype(str).str.strip() != ""]
        df["ID_Perfume"] = df["ID_Perfume"].astype(str)
        df["Ml"] = pd.to_numeric(df["Ml"], errors="coerce")
        df["Precio"] = pd.to_numeric(df["Precio"], errors="coerce")
        df = df.dropna(subset=["Ml", "Precio"]).reset_index(drop=True)
        return df

    # ── IDs correlativos ──────────────────────────────────────────────────────

    def get_next_sale_id(self) -> str:
        def _fetch():
            return self._get_worksheet(WORKSHEET_VENTAS).col_values(1)[1:]  # skip header
        ids_col = self._ejecutar_con_reintento(_fetch, "get_next_sale_id")
        if not ids_col:
            return "V001"
        ids = self._extraer_ids_numericos(ids_col)
        if not ids:
            return "V001"
        siguiente = max(ids) + 1
        ids_set = set(ids)
        while siguiente in ids_set:
            siguiente += 1
        return f"V{siguiente:03d}"

    def get_next_quote_id(self) -> str:
        def _fetch():
            return self._get_worksheet(WORKSHEET_COTIZACIONES).col_values(1)[1:]  # skip header
        ids_col = self._ejecutar_con_reintento(_fetch, "get_next_quote_id")
        if not ids_col:
            return "C001"
        ids = self._extraer_ids_numericos(ids_col)
        if not ids:
            return "C001"
        return f"C{max(ids) + 1:03d}"

    # ── Escrituras ────────────────────────────────────────────────────────────

    def _append_rows_verificado(self, worksheet: str, rows: list[list], contexto: str) -> None:
        """
        append_rows sin duplicar ante fallos ambiguos. rows[0][0] es el ID
        (V###/C###) que identifica la escritura.

        Si el append falla con algo que no es 429 (timeout, conexión vieja
        tras inactividad, 5xx de Google), no se sabe si Sheets alcanzó a
        escribir. Se relee la columna de IDs: si el ID ya está, el append se
        aplicó -> éxito; si no está, se reintenta UNA vez. Si ni siquiera se
        puede verificar, se propaga el error original: un error visible es
        preferible a una venta duplicada.
        """
        id_ref = str(rows[0][0])

        def _write():
            self._get_worksheet(worksheet).append_rows(
                rows, value_input_option="USER_ENTERED"
            )

        try:
            self._ejecutar_con_reintento(_write, contexto, idempotente=False)
            return
        except Exception as e:
            if self._es_rate_limit(e):
                raise
            error_original = e

        try:
            ids = self._get_worksheet(worksheet).col_values(1)
        except Exception as e_verif:
            logger.error(
                f"[{contexto}] no se pudo verificar si {id_ref} se escribió "
                f"({type(e_verif).__name__}) — sin reintento"
            )
            raise error_original

        if id_ref in ids:
            logger.warning(f"[{contexto}] {id_ref} sí se escribió pese al error — sin reintento")
            return
        logger.warning(f"[{contexto}] {id_ref} no se escribió — reintentando una vez")
        _write()

    def append_sale_rows(self, rows: list[list]) -> None:
        self._append_rows_verificado(WORKSHEET_VENTAS, rows, "append_sale_rows")

    def mark_sales_delivered_batch(self, filas: list[int], col_estado: int) -> None:
        peticiones = [
            {
                "range": gspread.utils.rowcol_to_a1(fila, col_estado),
                "values": [["Entregado"]],
            }
            for fila in filas
        ]
        def _write():
            self._get_worksheet(WORKSHEET_VENTAS).batch_update(peticiones)
        self._ejecutar_con_reintento(_write, "mark_sales_delivered_batch")

    def update_quote_status(
        self, nuevo_estado: str, fila_sheet: int, col_estado: int
    ) -> None:
        celda = gspread.utils.rowcol_to_a1(int(fila_sheet), col_estado)
        def _write():
            self._get_worksheet(WORKSHEET_COTIZACIONES).update(celda, [[nuevo_estado]])
        self._ejecutar_con_reintento(_write, "update_quote_status")

    def save_quote(
        self, celular: str, items: list[dict], total: float, alias: str | None = None,
    ) -> str:
        """Guarda una cotización y retorna el ID asignado."""
        id_cotizacion = self.get_next_quote_id()
        items_txt = construir_items_txt(items)
        fila = [
            id_cotizacion,
            str(hoy_peru()),
            celular,
            items_txt,
            round(float(total), 2),
            "Enviado",
            alias or "",
        ]
        self._append_rows_verificado(WORKSHEET_COTIZACIONES, [fila], "save_quote")
        return id_cotizacion

    @staticmethod
    def _col_stock(df_catalogo: pd.DataFrame) -> int:
        """Índice de columna (1-based, para rowcol_to_a1) de Stock_ml en la hoja Catalogo."""
        sheet_cols = [c for c in df_catalogo.columns if c != "fila_sheet"]
        return sheet_cols.index("Stock_ml") + 1

    @staticmethod
    def _clamp_stock(valor_actual: float, delta: float) -> tuple[float, bool]:
        """Aplica delta a valor_actual y clampea a 0 mínimo. Retorna (nuevo_valor, hubiera_sido_negativo)."""
        nuevo = valor_actual + delta
        return max(0.0, nuevo), nuevo < 0

    def update_stock_batch(
        self, items_vendidos: list[dict], merma_pct: float, df_catalogo: pd.DataFrame
    ) -> None:
        """Descuenta stock en batch considerando merma. Caller provee df_catalogo."""
        df_cat = df_catalogo
        if df_cat.empty or "fila_sheet" not in df_cat.columns:
            raise ValueError("Catálogo vacío o sin fila_sheet")
        if not {"Stock_ml", "ID_Perfume"}.issubset(df_cat.columns):
            raise ValueError("Faltan columnas ID_Perfume o Stock_ml en Catalogo")

        col_stock = self._col_stock(df_cat)

        ml_por_id: dict[str, float] = {}
        for item in items_vendidos:
            id_perf = str(item["id_perfume"])
            ml_por_id[id_perf] = ml_por_id.get(id_perf, 0) + self._ml_con_merma(item["ml"], merma_pct)

        peticiones = []
        for _, row in df_cat[df_cat["ID_Perfume"].astype(str).isin(ml_por_id)].iterrows():
            id_fila = str(row["ID_Perfume"])
            valor_actual = float(row["Stock_ml"]) if row["Stock_ml"] else 0.0
            ml_necesario = ml_por_id[id_fila]
            nuevo_valor, insuficiente = self._clamp_stock(valor_actual, -ml_necesario)
            if insuficiente:
                logger.warning(
                    f"Stock insuficiente ID {id_fila}: disponible={valor_actual}ml, "
                    f"vendido={ml_necesario}ml (incl. merma {merma_pct:.0%}) — fijando en 0"
                )
            peticiones.append({
                "range": gspread.utils.rowcol_to_a1(int(row["fila_sheet"]), col_stock),
                "values": [[nuevo_valor]],
            })

        if peticiones:
            def _write():
                self._get_worksheet(WORKSHEET_CATALOGO).batch_update(peticiones)
            self._ejecutar_con_reintento(_write, "update_stock_batch")

    @staticmethod
    def _ml_con_merma(ml_vendido: float, merma_pct: float) -> float:
        """ml reales a descontar/reponer del stock (base de dispensación + merma)."""
        ml_float = float(ml_vendido)
        ml_base  = ML_BASE_DISPENSACION.get(int(ml_float), ml_float)
        return ml_base * (1 + merma_pct)

    def add_stock(self, id_perfume: str, ml_delta: float) -> float:
        """
        Ajusta Stock_ml de un perfume (positivo agrega, negativo quita).
        Clampea a 0 mínimo — mismo criterio que update_stock_batch.

        A diferencia de update_stock_batch/restore_stock_batch (que reciben
        df_catalogo del caller, normalmente el cache de 30 min), este método
        hace su propio fetch_catalog(enrich=False) sin cache justo antes de
        escribir — igual que register_complete_sale — para minimizar la
        ventana de carrera entre lectura y escritura en un ajuste manual
        puntual. enrich=False evita construir columnas de búsqueda (Nombre_lower,
        tags, etc.) que este método no usa, solo para localizar una fila.

        Lanza PerfumeNoEncontradoError si id_perfume no existe (→ 404 en la API).
        Lanza ValueError si el catálogo está vacío o mal formado (→ 503, problema
        de datos/infra, no de que el perfume no exista).
        """
        df_cat = self.fetch_catalog(enrich=False)
        if df_cat.empty or "fila_sheet" not in df_cat.columns:
            raise ValueError("Catálogo vacío o sin fila_sheet")
        if not {"Stock_ml", "ID_Perfume"}.issubset(df_cat.columns):
            raise ValueError("Faltan columnas ID_Perfume o Stock_ml en Catalogo")

        fila = df_cat[df_cat["ID_Perfume"].astype(str) == str(id_perfume)]
        if fila.empty:
            raise PerfumeNoEncontradoError(f"ID_Perfume '{id_perfume}' no encontrado en el catalogo")

        row = fila.iloc[0]
        col_stock = self._col_stock(df_cat)

        stock_actual = float(row["Stock_ml"])
        nuevo_valor, hubiera_sido_negativo = self._clamp_stock(stock_actual, float(ml_delta))
        if hubiera_sido_negativo:
            logger.warning(
                f"[add_stock] ID {id_perfume}: {stock_actual}ml {ml_delta:+.1f}ml "
                f"resultaría negativo — fijando en 0"
            )

        celda = gspread.utils.rowcol_to_a1(int(row["fila_sheet"]), col_stock)
        def _write():
            self._get_worksheet(WORKSHEET_CATALOGO).update(celda, [[nuevo_valor]])
        self._ejecutar_con_reintento(_write, "add_stock")

        return nuevo_valor

    def get_sale_rows_batch(self, filas_sheet: list[int]) -> dict[int, dict]:
        """Lee varias filas de Ventas_Pendientes en una sola llamada API (batch_get).

        Reemplaza N llamadas get_sale_row en loop — usado al anular una venta
        con varios items/filas (ver ARCHITECTURE.md, único patrón O(N) conocido).
        """
        if not filas_sheet:
            return {}
        n_cols = len(COLUMNAS_VENTAS)
        rangos = [
            f"{gspread.utils.rowcol_to_a1(fila, 1)}:{gspread.utils.rowcol_to_a1(fila, n_cols)}"
            for fila in filas_sheet
        ]
        def _fetch():
            return self._get_worksheet(WORKSHEET_VENTAS).batch_get(rangos)
        resultados = self._ejecutar_con_reintento(_fetch, "get_sale_rows_batch")

        filas_dict: dict[int, dict] = {}
        for fila, valores in zip(filas_sheet, resultados):
            fila_valores = valores[0] if valores else []
            # Padding: la API omite celdas finales vacías de la fila
            padded = list(fila_valores) + [''] * max(0, n_cols - len(fila_valores))
            filas_dict[fila] = dict(zip(COLUMNAS_VENTAS, padded))
        return filas_dict

    def restore_stock_batch(
        self, items_anulados: list[dict], merma_pct: float, df_catalogo: pd.DataFrame
    ) -> None:
        """
        Repone stock en batch al anular una venta — inverso de update_stock_batch.
        Agrega por ID_Perfume antes de escribir (igual que update_stock_batch):
        si la orden anulada tiene 2+ items del mismo perfume, sumarlos primero
        evita que una escritura posterior pise la reposición de la anterior.
        Caller provee df_catalogo. items_anulados: [{"id_perfume": ..., "ml": ...}, ...]
        """
        df_cat = df_catalogo
        if df_cat.empty or "fila_sheet" not in df_cat.columns:
            raise ValueError("Catálogo vacío o sin fila_sheet")
        if not {"Stock_ml", "ID_Perfume"}.issubset(df_cat.columns):
            raise ValueError("Faltan columnas ID_Perfume o Stock_ml en Catalogo")

        col_stock = self._col_stock(df_cat)

        ml_por_id: dict[str, float] = {}
        for item in items_anulados:
            id_perf = str(item["id_perfume"])
            ml_por_id[id_perf] = ml_por_id.get(id_perf, 0) + self._ml_con_merma(item["ml"], merma_pct)

        peticiones = []
        for id_perf, ml_reponer in ml_por_id.items():
            fila = df_cat[df_cat["ID_Perfume"].astype(str) == id_perf]
            if fila.empty:
                logger.warning(f"[restore_stock_batch] ID_Perfume {id_perf} no encontrado en catalogo")
                continue
            row = fila.iloc[0]
            nuevo_valor = float(row["Stock_ml"]) + ml_reponer
            peticiones.append({
                "range": gspread.utils.rowcol_to_a1(int(row["fila_sheet"]), col_stock),
                "values": [[nuevo_valor]],
            })

        if peticiones:
            def _write():
                self._get_worksheet(WORKSHEET_CATALOGO).batch_update(peticiones)
            self._ejecutar_con_reintento(_write, "restore_stock_batch")

    def update_sales_multi_batch(
        self, filas_cambios: list[tuple[int, dict[int, object]]]
    ) -> None:
        peticiones = [
            {
                "range": gspread.utils.rowcol_to_a1(int(fila_sheet), int(col_num)),
                "values": [[valor]],
            }
            for fila_sheet, cambios in filas_cambios
            for col_num, valor in cambios.items()
        ]
        if peticiones:
            def _write():
                self._get_worksheet(WORKSHEET_VENTAS).batch_update(
                    peticiones, value_input_option="USER_ENTERED"
                )
            self._ejecutar_con_reintento(_write, "update_sales_multi_batch")

    def register_complete_sale(
        self,
        cesta: list[dict],
        cliente: dict,
        merma_pct: float,
    ) -> str:
        """
        Operación atómica: genera ID, guarda filas y descuenta stock.

        Si el stock falla, propaga StockUpdateError con el id_compra ya
        guardado — la UI puede advertir sin perder la venta.

        fetch_catalog() se lanza en segundo plano justo después de generar el ID
        (no depende de append_sale_rows), así corre en paralelo con esa escritura
        en vez de esperar a que termine — ahorra ~1 round-trip a Sheets. Su
        resultado solo se espera (.result()) DENTRO del try, después de que la
        venta ya quedó guardada: si fetch_catalog falla, debe seguir cayendo en
        StockUpdateError (best-effort — la venta ya está guardada, un catálogo
        caído no puede bloquear el registro de la venta ni convertirse en un
        error 500 de registro).

        Si la cesta es 100% completos (ningún ml de decant), ni siquiera se
        lanza fetch_catalog(): esos ítems no tocan Stock_ml, así que esperar
        un fetch que no se va a usar solo agregaría latencia y un posible
        StockUpdateError falso si ese fetch fallara.
        """
        id_compra = self.get_next_sale_id()
        cesta_decant = [item for item in cesta if es_decant(item["ml"])]

        cat_future = None
        if cesta_decant:
            _executor = concurrent.futures.ThreadPoolExecutor(max_workers=1)
            cat_future = _executor.submit(self.fetch_catalog)
            _executor.shutdown(wait=False)  # no bloquea; el future sigue corriendo en su hilo

        filas = [
            [
                id_compra,
                cliente["fecha"],
                cliente["comprador"].strip().title(),
                cliente["celular"],
                str(item["id_perfume"]),
                str(item["ml"]),
                round(float(item["precio"]), 2),
                item["metodo"],
                cliente["tipo_envio"],
                cliente["direccion"].strip().title(),
                (cliente.get("distrito") or "").strip().title(),
                "Pendiente",
                cliente.get("alias") or "",
                "",  # Agradecido — se llena al marcar Entregado
            ]
            for item in cesta
        ]

        self.append_sale_rows(filas)

        if cesta_decant:
            try:
                df_cat = cat_future.result()
                self.update_stock_batch(cesta_decant, merma_pct, df_cat)
            except Exception as e:
                logger.error(f"[register_complete_sale/stock] {type(e).__name__}: {e}")
                raise StockUpdateError(id_compra, e)

        return id_compra
