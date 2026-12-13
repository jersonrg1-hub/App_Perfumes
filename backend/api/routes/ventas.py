"""
backend/api/routes/ventas.py — Endpoints de ventas. Todos protegidos con X-API-Key.

Nuevo en esta versión:
  GET /cliente/{celular}  — historial + datos del cliente para autocompletar checkout
  Paginación en GET /     — limit/offset para Flutter infinite scroll
  snake_case en responses — estándar Dart/Flutter

Flujo de POST /ventas/:
  VentaRequest (Pydantic valida body)
    → cesta  = [item.model_dump() for item in body.items]
    → cliente = body.model_dump(exclude={"items"})
    → repo.register_complete_sale(cesta, cliente, MERMA_PCT)
    → invalida cache ventas + catálogo (stock cambió)
    → retorna VentaRegistrada(id_compra="V042")
"""
import threading
from datetime import date
from typing import Optional

import pandas as pd

from fastapi import APIRouter, Depends, HTTPException, Query

from backend.api.dependencies import (
    get_repo,
    get_ventas_cached,
    invalidar_cache_catalogo,
    invalidar_cache_ventas,
    parchear_cache_ventas,
    invalidar_cache_cotizaciones,
    verify_api_key,
    df_to_json_list,
    paginate_df,
    stock_lock,
)
import logging
from backend.api.routes import estadisticas as _estadisticas_mod
from backend.api.models import (
    VentaRequest,
    VentaRegistrada,
    VentaResponse,
    EstadoVentaUpdate,
    AgradecimientoUpdate,
    ClientePrevioResponse,
    Paginated,
)
from backend.repositories.sheets_repository import SheetsRepository, StockUpdateError
from backend.services.costos_service import MERMA_PCT
from backend.core.config import COL_AGRADECIDO_NUM, COL_ESTADO_NUM, COL_ESTADO_COT, es_decant

router = APIRouter(dependencies=[Depends(verify_api_key)])
logger = logging.getLogger("perfuteca.api")

_ESTADOS_VALIDOS   = {"Pendiente", "Entregado", "Anulado"}
_AGRADECIMIENTO_VALIDOS = {"Pendiente", "Enviado", "Omitido"}
_anulacion_lock     = threading.Lock()   # serializa check-update en anulaciones concurrentes
_conversion_lock    = threading.Lock()   # serializa check-y-crea al convertir cotización en venta


def _registrar_venta_o_advertir(repo: SheetsRepository, cesta: list, cliente: dict) -> tuple[str, bool]:
    """Registra la venta. Si falla el descuento de stock (StockUpdateError),
    la venta ya quedó guardada — no se relanza como 500 para no inducir
    un reintento que la duplicaría; se retorna stock_ok=False en su lugar.
    """
    try:
        with stock_lock:
            id_compra = repo.register_complete_sale(cesta, cliente, MERMA_PCT)
        return id_compra, True
    except StockUpdateError as e:
        return e.id_compra, False
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Error al registrar venta: {e}")


def _invalidar_caches_venta(*, catalogo: bool, cotizaciones: bool) -> None:
    invalidar_cache_ventas()
    if catalogo:
        invalidar_cache_catalogo()
    if cotizaciones:
        invalidar_cache_cotizaciones()
    _estadisticas_mod._invalidar_cache_stats()
    _estadisticas_mod._invalidar_cache_clientes()


@router.get(
    "/",
    response_model=Paginated[VentaResponse],
    summary="Listar ventas con paginación",
)
def listar_ventas(
    limit: int = Query(50, ge=1, le=500, description="Items por página"),
    offset: int = Query(0, ge=0, description="Items a omitir"),
    estado: Optional[str] = Query(None, description="Filtrar por estado"),
    fecha: Optional[date] = Query(None, description="Solo ventas de este día (YYYY-MM-DD)"),
    repo: SheetsRepository = Depends(get_repo),
):
    """
    Historial de ventas paginado (excluye Anuladas).
    Cada objeto incluye 'fila_sheet' — Flutter lo guarda para PUT /{id}/estado.

    Para Flutter: pantalla de historial y estadísticas. `fecha` lo usa el
    detalle de ventas de un día en Estadísticas — evita bajar todo el historial.
    Ejemplo: GET /api/v1/ventas/?limit=20&offset=0&estado=Pendiente
             GET /api/v1/ventas/?fecha=2026-12-10&limit=500
    """
    try:
        df = get_ventas_cached(repo)
    except Exception as e:
        raise HTTPException(status_code=503, detail=f"Error al cargar ventas: {e}")

    if not df.empty and estado and "Estado" in df.columns:
        df = df[df["Estado"] == estado]

    if not df.empty and fecha is not None and "Fecha" in df.columns:
        df = df[pd.to_datetime(df["Fecha"], errors="coerce").dt.date == fecha]

    if not df.empty and "Fecha" in df.columns:
        df = df.sort_values(
            ["Fecha", "fila_sheet"], ascending=[False, False], na_position="last"
        )

    return paginate_df(df, lambda p: df_to_json_list(p, snake=True), limit, offset)


@router.get(
    "/pendientes",
    response_model=list[VentaResponse],
    summary="Ventas pendientes de entrega",
)
def listar_pendientes(repo: SheetsRepository = Depends(get_repo)):
    """
    Ventas con Estado='Pendiente'.
    Para Flutter: pantalla de despacho — lista de pedidos a entregar.
    """
    try:
        df = get_ventas_cached(repo)
    except Exception as e:
        raise HTTPException(status_code=503, detail=f"Error al cargar ventas: {e}")

    if df.empty or "Estado" not in df.columns:
        return []

    return df_to_json_list(df[df["Estado"] == "Pendiente"], snake=True)


@router.get(
    "/por-agradecer",
    response_model=list[VentaResponse],
    summary="Ventas entregadas pendientes de agradecimiento",
)
def listar_por_agradecer(repo: SheetsRepository = Depends(get_repo)):
    """
    Ventas con Estado='Entregado' y Agradecido='Pendiente'.
    Para Flutter: pestaña "Agradecer". Ventas históricas tienen Agradecido
    vacío y nunca aparecen. Sin la columna en la hoja → [].
    """
    try:
        df = get_ventas_cached(repo)
    except Exception as e:
        raise HTTPException(status_code=503, detail=f"Error al cargar ventas: {e}")

    if df.empty or "Estado" not in df.columns or "Agradecido" not in df.columns:
        return []

    mask = (df["Estado"] == "Entregado") & (
        df["Agradecido"].astype(str).str.strip() == "Pendiente"
    )
    res = df[mask].copy()
    if res.empty:
        return []

    # Compras distintas (ID_Compra) del cliente en todo el historial no anulado
    # (fetch_sales ya excluye anuladas) — Flutter usa >1 para el mensaje de
    # "qué alegría tenerte de vuelta".
    if "Celular" in df.columns:
        compras = df.groupby(df["Celular"].astype(str))["ID_Compra"].nunique()
        res["Compras_Cliente"] = (
            res["Celular"].astype(str).map(compras).fillna(1).astype(int)
        )
    return df_to_json_list(res, snake=True)


@router.get(
    "/cliente/{celular}",
    summary="Historial y datos de un cliente por celular",
)
def ventas_por_cliente(
    celular: str,
    repo: SheetsRepository = Depends(get_repo),
):
    """
    Historial de compras de un cliente + datos para autocompletar el checkout.

    Para Flutter:
    - Autocompletar nombre, dirección y método al iniciar una venta
    - Pantalla "Mis compras" del cliente
    - Retorna resumen null si el cliente no tiene historial

    Ejemplo: GET /api/v1/ventas/cliente/987654321
    Response:
      {
        "resumen": {comprador, direccion, tipo_envio, metodo_pago, total_compras},
        "compras": [...lista de ventas del cliente...]
      }
    """
    try:
        df = get_ventas_cached(repo)
    except Exception as e:
        raise HTTPException(status_code=503, detail=f"Error al cargar ventas: {e}")

    if df.empty or "Celular" not in df.columns:
        return {"resumen": None, "compras": []}

    historial = df[df["Celular"].astype(str) == celular]

    if historial.empty:
        return {"resumen": None, "compras": []}

    ultimo = historial.iloc[-1]
    resumen = ClientePrevioResponse(
        comprador=str(ultimo.get("Comprador", "") or ""),
        direccion=str(ultimo.get("Direccion", "") or ""),
        distrito=str(ultimo.get("Distrito", "") or ""),
        tipo_envio=str(ultimo.get("Tipo_Envio", "") or ""),
        metodo_pago=str(ultimo.get("Metodo_Pago", "") or ""),
        total_compras=len(historial),
        alias=str(ultimo.get("alias", "") or "") or None,
    )

    return {
        "resumen": resumen.model_dump(),
        "compras": df_to_json_list(historial, snake=True),
    }


@router.post(
    "/",
    response_model=VentaRegistrada,
    summary="Registrar venta completa",
)
def registrar_venta(body: VentaRequest, repo: SheetsRepository = Depends(get_repo)):
    """
    Registra venta de forma atómica:
    1. Genera ID correlativo (V001, V002...)
    2. Guarda una fila por item en Ventas_Pendientes
    3. Descuenta stock en Catálogo (merma 4%)

    Si el stock falla (StockUpdateError) la venta queda guardada
    y se retorna con 'warning' para que Flutter lo muestre al usuario.
    Invalida cache de ventas y catálogo.

    Si body.id_cotizacion viene informado (conversión de cotización a venta):
    bajo _conversion_lock se relee el estado fresco de esa cotización y se
    rechaza con 409 si ya está 'Aceptada'. Esto cierra la ventana de doble
    venta cuando el cliente reintenta tras un timeout de red — el intento
    original pudo haber terminado bien en Sheets aunque la respuesta nunca
    llegó a Flutter. La cotización se marca 'Aceptada' aquí mismo, dentro
    del lock, inmediatamente después de crear la venta — no se depende de
    que Flutter haga ese PUT por separado más tarde.
    """
    cesta = [item.model_dump() for item in body.items]
    cliente = body.model_dump(exclude={"items", "id_cotizacion"})

    if body.id_cotizacion:
        with _conversion_lock:
            df_cot = repo.fetch_quotes()  # fresco — el estado debe ser el actual
            filas = df_cot[df_cot["ID_Cotizacion"].astype(str) == body.id_cotizacion]
            if filas.empty:
                raise HTTPException(status_code=404, detail="Cotización no encontrada")
            fila_cot = filas.iloc[0]
            estado_cot = str(fila_cot.get("Estado", "")).lower()
            # Solo se puede convertir una cotización pendiente (Enviado/Confirmado).
            # No solo bloquea reconvertir una ya 'Aceptada' — una 'Anulado' tampoco
            # debe poder registrarse como venta: sin este chequeo,
            # update_quote_status de abajo la reescribiría a 'Aceptada',
            # revirtiendo silenciosamente la anulación.
            if estado_cot not in ("enviado", "confirmado"):
                raise HTTPException(
                    status_code=409,
                    detail=f"Esta cotización no se puede convertir (estado actual: "
                    f"{fila_cot.get('Estado', 'desconocido')})",
                )

            def _marcar_aceptada_o_advertir(warning_base: str) -> Optional[str]:
                """Best-effort: la venta YA está guardada en este punto — un fallo
                acá no debe convertirse en un 500 (el cliente reintentaría y
                duplicaría la venta, justo lo que este flujo evita)."""
                try:
                    repo.update_quote_status(
                        nuevo_estado="Aceptada",
                        fila_sheet=int(fila_cot["fila_sheet"]),
                        col_estado=COL_ESTADO_COT,
                    )
                    return None
                except Exception as e:
                    logger.error(
                        f"[registrar_venta/conversion] no se pudo marcar "
                        f"{body.id_cotizacion} como Aceptada: {e}"
                    )
                    return (
                        f"{warning_base} Además, no se pudo marcar la cotización "
                        f"{body.id_cotizacion} como aceptada — verifícalo manualmente."
                    )

            id_compra, stock_ok = _registrar_venta_o_advertir(repo, cesta, cliente)
            if stock_ok:
                warning = _marcar_aceptada_o_advertir("Venta registrada.")
            else:
                warning = _marcar_aceptada_o_advertir(
                    "Venta guardada pero el stock no pudo actualizarse."
                ) or "Venta guardada pero el stock no pudo actualizarse"
            _invalidar_caches_venta(catalogo=stock_ok, cotizaciones=True)
            return VentaRegistrada(id_compra=id_compra, warning=warning)

    id_compra, stock_ok = _registrar_venta_o_advertir(repo, cesta, cliente)
    _invalidar_caches_venta(catalogo=stock_ok, cotizaciones=False)
    warning = None if stock_ok else "Venta guardada pero el stock no pudo actualizarse"
    return VentaRegistrada(id_compra=id_compra, warning=warning)


@router.put(
    "/{id_venta}/estado",
    summary="Actualizar estado de una venta",
)
def actualizar_estado_venta(
    id_venta: str,
    body: EstadoVentaUpdate,
    repo: SheetsRepository = Depends(get_repo),
):
    """
    Cambia el estado de una venta (Entregado / Anulado) — todas sus filas/items en 1 sola
    escritura batch a Sheets (en vez de 1 PUT + 1 escritura por fila).
    Al anular: actualiza Estado primero (operación primaria), luego repone stock
    (best-effort — si falla, Estado queda correcto y stock se puede corregir manualmente).
    Lock serializa anulaciones concurrentes para evitar doble-restock.
    """
    if body.nuevo_estado not in _ESTADOS_VALIDOS:
        raise HTTPException(
            status_code=422,
            detail=f"Estado invalido. Validos: {sorted(_ESTADOS_VALIDOS)}",
        )

    filas_para_restock: list[dict] = []

    if body.nuevo_estado == "Anulado":
        with _anulacion_lock:
            filas_dict = repo.get_sale_rows_batch(body.filas_sheet)
            filas_actuales = [filas_dict[f] for f in body.filas_sheet]
            # fila_sheet viene del caché/Flutter: si alguien borró o movió
            # filas a mano en Sheets, apunta a otra venta (o a una fila
            # vacía). Anular eso marcaría la venta equivocada y repondría
            # stock de otro perfume — se verifica con la lectura que ya hay.
            ajenas = [
                fila for fila, f in zip(body.filas_sheet, filas_actuales)
                if str(f.get("ID_Compra", "")).strip() != id_venta
            ]
            if ajenas:
                raise HTTPException(
                    status_code=409,
                    detail=f"Las filas {ajenas} ya no corresponden a la venta "
                    f"{id_venta} (¿se editó la hoja?). Recarga e intenta de nuevo.",
                )
            if any(f.get("Estado") == "Anulado" for f in filas_actuales):
                raise HTTPException(status_code=409, detail="La venta ya está anulada")

            try:
                repo.update_sales_multi_batch([
                    (fila, {COL_ESTADO_NUM: body.nuevo_estado})
                    for fila in body.filas_sheet
                ])
            except Exception as e:
                raise HTTPException(status_code=500, detail=f"Error al actualizar estado: {e}")

            # Anuladas no viven en el caché (fetch_sales las excluye): se
            # quitan de memoria en vez de releer toda la hoja.
            parchear_cache_ventas(body.filas_sheet, eliminar=True)
            _estadisticas_mod._invalidar_cache_stats()
            _estadisticas_mod._invalidar_cache_clientes()

            filas_para_restock = [
                f for f in filas_actuales
                if f.get("ID_Perfume") and f.get("Ml_Vendido") and es_decant(f["Ml_Vendido"])
            ]
    else:
        cambios: dict[int, str] = {COL_ESTADO_NUM: body.nuevo_estado}
        if body.nuevo_estado == "Entregado":
            # Entra a la cola de "Agradecer" en la misma escritura batch —
            # sin round-trip extra a Sheets. Estado sigue "Entregado", así que
            # estadísticas/ingresos no cambian.
            cambios[COL_AGRADECIDO_NUM] = "Pendiente"
        try:
            repo.update_sales_multi_batch([
                (fila, dict(cambios)) for fila in body.filas_sheet
            ])
        except Exception as e:
            raise HTTPException(status_code=500, detail=f"Error al actualizar estado: {e}")

        # Mismo cambio ya escrito en Sheets, aplicado al caché — la recarga
        # de pendientes/agradecer/stats que pide Flutter sale de memoria.
        parchear_cache_ventas(body.filas_sheet, {
            "Estado": body.nuevo_estado,
            **({"Agradecido": "Pendiente"} if body.nuevo_estado == "Entregado" else {}),
        })
        _estadisticas_mod._invalidar_cache_stats()
        _estadisticas_mod._invalidar_cache_clientes()

    if filas_para_restock:
        try:
            items_anulados = [
                {"id_perfume": f["ID_Perfume"], "ml": f["Ml_Vendido"]}
                for f in filas_para_restock
            ]
            with stock_lock:
                # fetch fresco (no cache) dentro del lock — mismo patrón que
                # add_stock/register_complete_sale, evita restock con
                # Stock_ml stale del cache de 30 min o con un write concurrente.
                df_cat = repo.fetch_catalog(enrich=False)
                repo.restore_stock_batch(items_anulados, MERMA_PCT, df_catalogo=df_cat)
            invalidar_cache_catalogo()
        except Exception as e:
            logger.error(f"[anular_venta/restock] {type(e).__name__}: {e}")

    return {"id_venta": id_venta, "estado": body.nuevo_estado}


@router.put(
    "/{id_venta}/agradecimiento",
    summary="Marcar agradecimiento de una venta entregada",
)
def actualizar_agradecimiento(
    id_venta: str,
    body: AgradecimientoUpdate,
    repo: SheetsRepository = Depends(get_repo),
):
    """
    Escribe Agradecido (Enviado / Omitido / Pendiente para deshacer) en todas
    las filas de la orden, en 1 escritura batch. No toca Estado ni stock, así
    que no invalida stats/clientes — solo el cache de ventas.
    """
    if body.valor not in _AGRADECIMIENTO_VALIDOS:
        raise HTTPException(
            status_code=422,
            detail=f"Valor invalido. Validos: {sorted(_AGRADECIMIENTO_VALIDOS)}",
        )
    try:
        repo.update_sales_multi_batch([
            (fila, {COL_AGRADECIDO_NUM: body.valor}) for fila in body.filas_sheet
        ])
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Error al actualizar agradecimiento: {e}")

    parchear_cache_ventas(body.filas_sheet, {"Agradecido": body.valor})
    return {"id_venta": id_venta, "agradecido": body.valor}
