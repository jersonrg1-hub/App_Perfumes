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
import re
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
    cargar_o_503,
    error_interno,
    invalidar_derivados_ventas,
)
import logging
from backend.api.models import (
    VentaRequest,
    VentaRegistrada,
    VentaResponse,
    EstadoVentaUpdate,
    AgradecimientoUpdate,
    EdicionVentaUpdate,
    ShalomEnvioUpdate,
    ClientePrevioResponse,
    Paginated,
)
from backend.repositories.sheets_repository import SheetsRepository, StockUpdateError
from backend.services.costos_service import MERMA_PCT
from backend.core.config import (
    COL_AGRADECIDO_NUM, COL_COMPRADOR_NUM, COL_DIRECCION_NUM, COL_ESTADO_NUM,
    COL_ESTADO_COT, COL_FECHA_ENTREGADO_NUM, COL_SHALOM_CLAVE_NUM,
    COL_SHALOM_CODIGO_NUM, COL_SHALOM_ORDEN_NUM, es_decant, hoy_peru,
)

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
        # Puede que la venta sí se haya guardado (ver _append_rows_verificado):
        # se pide revisar antes de reintentar para no duplicarla.
        raise error_interno(
            "No se pudo confirmar el registro de la venta. "
            "Revisa Pendientes antes de volver a intentarlo.", e,
        )


def _filas_de_la_venta(repo: SheetsRepository, id_venta: str, filas_sheet: list[int]) -> list[dict]:
    """
    Lee (fresco, 1 batch_get) las filas indicadas y verifica que todas sean
    de id_venta. fila_sheet viene del caché/Flutter: si alguien borró o movió
    filas a mano en Sheets, apunta a otra venta (o a una fila vacía) y
    escribir ahí cambiaría la venta equivocada. 409 si alguna no corresponde.
    """
    try:
        filas_dict = repo.get_sale_rows_batch(filas_sheet)
    except Exception as e:
        logger.error("[verificar filas %s] %s: %s", id_venta, type(e).__name__, e)
        raise HTTPException(
            status_code=503, detail="No se pudo leer la venta. Intenta nuevamente.",
        )
    filas_actuales = [filas_dict[f] for f in filas_sheet]
    ajenas = [
        fila for fila, f in zip(filas_sheet, filas_actuales)
        if str(f.get("ID_Compra", "")).strip() != id_venta
    ]
    if ajenas:
        raise HTTPException(
            status_code=409,
            detail=f"Las filas {ajenas} ya no corresponden a la venta "
            f"{id_venta} (¿se editó la hoja?). Recarga e intenta de nuevo.",
        )
    return filas_actuales


def _invalidar_caches_venta(*, catalogo: bool, cotizaciones: bool) -> None:
    invalidar_cache_ventas()
    if catalogo:
        invalidar_cache_catalogo()
    if cotizaciones:
        invalidar_cache_cotizaciones()
    invalidar_derivados_ventas()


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
    df = cargar_o_503(get_ventas_cached, repo, "las ventas")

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
    df = cargar_o_503(get_ventas_cached, repo, "las ventas")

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
    df = cargar_o_503(get_ventas_cached, repo, "las ventas")

    if df.empty or "Estado" not in df.columns or "Agradecido" not in df.columns:
        return []

    mask = (df["Estado"] == "Entregado") & (
        df["Agradecido"].astype(str).str.strip() == "Pendiente"
    )
    res = df[mask].copy()
    if res.empty:
        return []

    # Compras distintas (ID_Compra) del cliente hasta este pedido inclusive,
    # en el historial no anulado (fetch_sales ya excluye anuladas) — Flutter
    # usa >1 para el mensaje de "qué alegría tenerte de vuelta". Las ventas se
    # agregan a la hoja en orden, así que la primera fila de cada compra dice
    # cuál fue antes; las posteriores a este pedido no cuentan.
    if "Celular" in df.columns:
        claves = df["Celular"].map(_clave_cliente)
        compras = (
            pd.DataFrame({"clave": claves, "id": df["ID_Compra"], "fila": df["fila_sheet"]})
            .dropna(subset=["clave"])
            .groupby(["clave", "id"], as_index=False)["fila"].min()
        )
        compras["n"] = compras.groupby("clave")["fila"].rank(method="first").astype(int)
        n_por_compra = dict(zip(zip(compras["clave"], compras["id"]), compras["n"]))
        res["Compras_Cliente"] = [
            n_por_compra.get((c, i), 1)
            for c, i in zip(claves.loc[res.index], res["ID_Compra"])
        ]
    return df_to_json_list(res, snake=True)


def _clave_cliente(celular) -> Optional[str]:
    """Últimos 9 dígitos del celular: '+51 987 654 321' y '987654321' son el
    mismo cliente. Sin dígitos (vacío, 'nan') → None: no se junta con nadie."""
    digitos = re.sub(r"\D", "", str(celular or ""))
    return digitos[-9:] if digitos else None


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
    df = cargar_o_503(get_ventas_cached, repo, "las ventas")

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
        # Pedidos (ID_Compra distintos), no filas: una venta de 3 decants
        # ocupa 3 filas pero es una sola compra.
        total_compras=(
            int(historial["ID_Compra"].nunique())
            if "ID_Compra" in historial.columns else len(historial)
        ),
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
            # Fresco (no el caché): el estado debe ser el actual. find_quote
            # lee solo las columnas ID y Estado, no la hoja entera.
            try:
                encontrada = repo.find_quote(body.id_cotizacion)
            except Exception as e:
                logger.error("[registrar_venta/conversion] leer %s: %s: %s",
                             body.id_cotizacion, type(e).__name__, e)
                raise HTTPException(
                    status_code=503,
                    detail="No se pudo leer la cotización. Intenta nuevamente.",
                )
            if encontrada is None:
                raise HTTPException(status_code=404, detail="Cotización no encontrada")
            fila_cot_sheet, estado_actual = encontrada
            estado_cot = estado_actual.lower()
            # Solo se puede convertir una cotización pendiente (Enviado/Confirmado).
            # No solo bloquea reconvertir una ya 'Aceptada' — una 'Anulado' tampoco
            # debe poder registrarse como venta: sin este chequeo,
            # update_quote_status de abajo la reescribiría a 'Aceptada',
            # revirtiendo silenciosamente la anulación.
            if estado_cot not in ("enviado", "confirmado"):
                raise HTTPException(
                    status_code=409,
                    detail=f"Esta cotización no se puede convertir (estado actual: "
                    f"{estado_actual or 'desconocido'})",
                )

            def _marcar_aceptada_o_advertir(warning_base: str) -> Optional[str]:
                """Best-effort: la venta YA está guardada en este punto — un fallo
                acá no debe convertirse en un 500 (el cliente reintentaría y
                duplicaría la venta, justo lo que este flujo evita)."""
                try:
                    repo.update_quote_status(
                        nuevo_estado="Aceptada",
                        fila_sheet=fila_cot_sheet,
                        col_estado=COL_ESTADO_COT,
                    )
                    return None
                except Exception as e:
                    logger.error(
                        "[registrar_venta/conversion] no se pudo marcar %s como Aceptada: %s",
                        body.id_cotizacion, e,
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
    Si la reposición de stock falla, la respuesta trae 'warning' para que la
    app avise que hay que corregir el stock a mano.

    Siempre verifica (lectura fresca) que filas_sheet sigan siendo de
    id_venta antes de escribir — 409 si no. Si todas las filas ya tienen
    el estado pedido (Entregado/Pendiente), no escribe nada.
    """
    if body.nuevo_estado not in _ESTADOS_VALIDOS:
        raise HTTPException(
            status_code=422,
            detail=f"Estado invalido. Validos: {sorted(_ESTADOS_VALIDOS)}",
        )

    filas_para_restock: list[dict] = []

    if body.nuevo_estado == "Anulado":
        with _anulacion_lock:
            filas_actuales = _filas_de_la_venta(repo, id_venta, body.filas_sheet)
            if any(f.get("Estado") == "Anulado" for f in filas_actuales):
                raise HTTPException(status_code=409, detail="La venta ya está anulada")

            try:
                repo.update_sales_multi_batch([
                    (fila, {COL_ESTADO_NUM: body.nuevo_estado})
                    for fila in body.filas_sheet
                ])
            except Exception as e:
                raise error_interno("No se pudo actualizar el estado de la venta.", e)

            # Anuladas no viven en el caché (fetch_sales las excluye): se
            # quitan de memoria en vez de releer toda la hoja.
            parchear_cache_ventas(body.filas_sheet, eliminar=True)
            invalidar_derivados_ventas()

            filas_para_restock = [
                f for f in filas_actuales
                if f.get("ID_Perfume") and f.get("Ml_Vendido") and es_decant(f["Ml_Vendido"])
            ]
    else:
        filas_actuales = _filas_de_la_venta(repo, id_venta, body.filas_sheet)
        # Ya tiene ese estado (reintento tras timeout, lista vieja): no se
        # reescribe. Re-marcar Entregado reabriría el agradecimiento (quizá
        # ya Enviado) y movería Fecha_Entregado a hoy. Se invalida el caché:
        # si el primer intento escribió en Sheets pero falló antes de
        # parchearlo, la app seguiría viéndola Pendiente hasta el TTL.
        if all(f.get("Estado") == body.nuevo_estado for f in filas_actuales):
            invalidar_cache_ventas()
            invalidar_derivados_ventas()
            return {"id_venta": id_venta, "estado": body.nuevo_estado, "warning": None}
        cambios: dict[int, str] = {COL_ESTADO_NUM: body.nuevo_estado}
        parche: dict[str, object] = {"Estado": body.nuevo_estado}
        if body.nuevo_estado == "Entregado":
            # Entra a la cola de "Agradecer" en la misma escritura batch —
            # sin round-trip extra a Sheets. Estado sigue "Entregado", así que
            # estadísticas/ingresos no cambian. La fecha (Lima) dice desde qué
            # día agradecer un envío por motorizado; con apóstrofo queda texto.
            hoy = hoy_peru().isoformat()
            cambios[COL_AGRADECIDO_NUM] = "Pendiente"
            cambios[COL_FECHA_ENTREGADO_NUM] = f"'{hoy}"
            parche.update({"Agradecido": "Pendiente", "Fecha_Entregado": hoy})
        try:
            repo.update_sales_multi_batch([
                (fila, dict(cambios)) for fila in body.filas_sheet
            ])
        except Exception as e:
            raise error_interno("No se pudo actualizar el estado de la venta.", e)

        # Mismo cambio ya escrito en Sheets, aplicado al caché — la recarga
        # de pendientes/agradecer/stats que pide Flutter sale de memoria.
        parchear_cache_ventas(body.filas_sheet, parche)
        invalidar_derivados_ventas()

    warning = None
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
            logger.error("[anular_venta/restock] %s: %s", type(e).__name__, e)
            warning = (
                "Venta anulada, pero no se pudo reponer el stock. "
                "Corrígelo a mano en Stock."
            )

    return {"id_venta": id_venta, "estado": body.nuevo_estado, "warning": warning}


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
    _filas_de_la_venta(repo, id_venta, body.filas_sheet)
    try:
        repo.update_sales_multi_batch([
            (fila, {COL_AGRADECIDO_NUM: body.valor}) for fila in body.filas_sheet
        ])
    except Exception as e:
        raise error_interno("No se pudo actualizar el agradecimiento.", e)

    parchear_cache_ventas(body.filas_sheet, {"Agradecido": body.valor})
    return {"id_venta": id_venta, "agradecido": body.valor}


@router.put(
    "/{id_venta}/datos",
    summary="Corregir nombre del comprador y/o dirección de una venta",
)
def editar_datos_venta(
    id_venta: str,
    body: EdicionVentaUpdate,
    repo: SheetsRepository = Depends(get_repo),
):
    """
    Corrige Comprador y/o Direccion en todas las filas de la orden, en 1
    escritura batch. Nada más es editable (ni precios, ni ítems, ni estado).
    Verifica antes que filas_sheet sigan siendo de id_venta (409 si no).
    Parchea el caché de ventas e invalida stats (clientes muestra nombre y
    dirección).
    """
    cambios_sheet: dict[int, str] = {}
    cambios_cache: dict[str, str] = {}
    if body.comprador is not None:
        cambios_sheet[COL_COMPRADOR_NUM] = body.comprador
        cambios_cache["Comprador"] = body.comprador
    if body.direccion is not None:
        cambios_sheet[COL_DIRECCION_NUM] = body.direccion
        cambios_cache["Direccion"] = body.direccion

    _filas_de_la_venta(repo, id_venta, body.filas_sheet)
    try:
        repo.update_sales_multi_batch([
            (fila, dict(cambios_sheet)) for fila in body.filas_sheet
        ])
    except Exception as e:
        raise error_interno("No se pudieron guardar los cambios de la venta.", e)

    parchear_cache_ventas(body.filas_sheet, cambios_cache)
    invalidar_derivados_ventas()
    return {
        "id_venta": id_venta,
        "comprador": body.comprador,
        "direccion": body.direccion,
    }


def _orden_shalom_en_otra_venta(repo: SheetsRepository, orden: str, id_venta: str):
    """(id, comprador) de otra venta con ese Nro. de orden Shalom, o None.
    Usa el caché de ventas (se parchea en cada guardado). Si no se puede
    cargar, no bloquea el guardado."""
    try:
        df = get_ventas_cached(repo)
    except Exception as e:
        logger.warning("[orden repetida] no se pudo revisar: %s", e)
        return None
    if df.empty or "Shalom_Orden" not in df.columns:
        return None
    otras = df[
        (df["Shalom_Orden"].astype(str).str.strip() == orden)
        & (df["ID_Compra"].astype(str).str.strip() != id_venta)
    ]
    if otras.empty:
        return None
    fila = otras.iloc[0]
    comprador = fila.get("Comprador", "")
    if pd.isna(comprador):
        comprador = ""
    return str(fila["ID_Compra"]).strip(), str(comprador).strip()


@router.put(
    "/{id_venta}/shalom",
    summary="Guardar Nro. de orden, código y clave del envío Shalom",
)
def guardar_envio_shalom(
    id_venta: str,
    body: ShalomEnvioUpdate,
    repo: SheetsRepository = Depends(get_repo),
):
    """
    Escribe Shalom_Orden / Shalom_Codigo / Shalom_Clave en todas las filas de
    la orden, en 1 escritura batch. Se guardan como texto (apóstrofo en
    USER_ENTERED) para que una clave como "0482" no pierda el cero. No toca
    Estado ni stock: solo parchea el caché de ventas, sin invalidar stats.
    Verifica antes que filas_sheet sigan siendo de id_venta (409 si no), y
    409 `orden_repetida` si el Nro. de orden ya está en otra venta, solo si
    la app manda permitir_repetida=false (las versiones viejas no lo mandan).
    """
    _filas_de_la_venta(repo, id_venta, body.filas_sheet)
    if body.permitir_repetida is False:
        otra = _orden_shalom_en_otra_venta(repo, body.orden, id_venta)
        if otra:
            raise HTTPException(status_code=409, detail={
                "codigo": "orden_repetida", "id_venta": otra[0], "comprador": otra[1],
            })
    cambios_sheet = {
        COL_SHALOM_ORDEN_NUM: f"'{body.orden}",
        COL_SHALOM_CODIGO_NUM: f"'{body.codigo}",
        COL_SHALOM_CLAVE_NUM: f"'{body.clave}",
    }
    try:
        repo.update_sales_multi_batch([
            (fila, dict(cambios_sheet)) for fila in body.filas_sheet
        ])
    except Exception as e:
        raise error_interno("No se pudieron guardar los datos del envío Shalom.", e)

    parchear_cache_ventas(body.filas_sheet, {
        "Shalom_Orden": body.orden,
        "Shalom_Codigo": body.codigo,
        "Shalom_Clave": body.clave,
    })
    return {
        "id_venta": id_venta,
        "orden": body.orden,
        "codigo": body.codigo,
        "clave": body.clave,
    }
