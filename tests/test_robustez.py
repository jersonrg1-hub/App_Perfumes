"""Robustez: escrituras no idempotentes sin reintento ciego, anulación
verifica ID_Compra, filas_sheet nunca apunta al header, y las cachés de
stats no guardan un resultado calculado antes de una invalidación."""
from unittest.mock import MagicMock, patch

import pandas as pd
import pytest
from fastapi import HTTPException
from pydantic import ValidationError

from backend.api.models import AgradecimientoUpdate, EstadoVentaUpdate
from backend.api.routes import estadisticas as est
from backend.api.routes import ventas as ventas_route
from backend.repositories.sheets_repository import SheetsRepository


# ── 1. Reintento: appends no se repiten ante error genérico ───────────────────

def _repo():
    return SheetsRepository({})


def test_reintento_idempotente_reconecta_y_reintenta():
    repo = _repo()
    fn = MagicMock(side_effect=[ConnectionError("timeout"), "ok"])
    with patch.object(repo, "invalidate_connection") as inv:
        assert repo._ejecutar_con_reintento(fn, "lectura") == "ok"
    assert fn.call_count == 2
    inv.assert_called_once()


def test_reintento_no_idempotente_no_repite_tras_error_generico():
    repo = _repo()
    fn = MagicMock(side_effect=ConnectionError("timeout tras escribir"))
    with patch.object(repo, "invalidate_connection") as inv:
        with pytest.raises(ConnectionError):
            repo._ejecutar_con_reintento(fn, "append", idempotente=False)
    assert fn.call_count == 1
    # Igual reconecta para la próxima request
    inv.assert_called_once()


def _ws_falla_append(ids_en_hoja, *, segundo_ok=True):
    """Worksheet cuyo primer append_rows falla (timeout). col_values(1)
    devuelve lo que la hoja tiene tras el fallo."""
    ws = MagicMock()
    ws.append_rows.side_effect = (
        [ConnectionError("read timeout"), None] if segundo_ok
        else ConnectionError("read timeout")
    )
    ws.col_values.return_value = ids_en_hoja
    return ws


def _append_venta(repo, ws):
    with patch.object(repo, "_get_worksheet", return_value=ws), \
         patch.object(repo, "invalidate_connection"):
        repo.append_sale_rows([["V007", "2026-01-01"], ["V007", "2026-01-01"]])


def test_append_fallido_pero_aplicado_no_reintenta():
    """Timeout tras escribir: el ID ya está en la hoja -> éxito, sin duplicar."""
    repo = _repo()
    ws = _ws_falla_append(["ID_Compra", "V006", "V007", "V007"])
    _append_venta(repo, ws)
    assert ws.append_rows.call_count == 1


def test_append_fallido_no_aplicado_reintenta_una_vez():
    """Conexión vieja / 5xx antes de escribir: el ID no está -> reintenta."""
    repo = _repo()
    ws = _ws_falla_append(["ID_Compra", "V006"])
    _append_venta(repo, ws)
    assert ws.append_rows.call_count == 2


def test_append_no_aplicado_y_reintento_falla_propaga():
    repo = _repo()
    ws = _ws_falla_append(["ID_Compra", "V006"], segundo_ok=False)
    with pytest.raises(ConnectionError):
        _append_venta(repo, ws)
    assert ws.append_rows.call_count == 2


def test_append_si_no_se_puede_verificar_propaga_sin_reintentar():
    """Sin poder leer la hoja no se sabe si se aplicó: mejor error que duplicado."""
    repo = _repo()
    ws = _ws_falla_append([])
    ws.col_values.side_effect = ConnectionError("sigue caído")
    with pytest.raises(ConnectionError):
        _append_venta(repo, ws)
    assert ws.append_rows.call_count == 1


def test_save_quote_fallido_pero_aplicado_no_duplica():
    repo = _repo()
    ws = _ws_falla_append(["ID_Cotizacion", "C001"])
    items = [{"marca": "M", "perfume": "P", "ml": 5, "precio": 10.0, "id_perfume": "1"}]
    with patch.object(repo, "_get_worksheet", return_value=ws), \
         patch.object(repo, "get_next_quote_id", return_value="C001"), \
         patch.object(repo, "invalidate_connection"):
        assert repo.save_quote("987654321", items, 10.0) == "C001"
    assert ws.append_rows.call_count == 1


# ── 2. Anulación verifica que las filas sean de esa venta ─────────────────────

def test_anular_rechaza_filas_de_otra_venta():
    repo = MagicMock()
    repo.get_sale_rows_batch.return_value = {
        10: {"ID_Compra": "V001", "ID_Perfume": "P1", "Ml_Vendido": "5", "Estado": "Pendiente"},
        11: {"ID_Compra": "V002", "ID_Perfume": "P2", "Ml_Vendido": "5", "Estado": "Pendiente"},
    }
    body = EstadoVentaUpdate(nuevo_estado="Anulado", filas_sheet=[10, 11])

    with pytest.raises(HTTPException) as exc:
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)

    assert exc.value.status_code == 409
    repo.update_sales_multi_batch.assert_not_called()
    repo.restore_stock_batch.assert_not_called()


def test_anular_rechaza_fila_vacia():
    repo = MagicMock()
    repo.get_sale_rows_batch.return_value = {
        50: {"ID_Compra": "", "ID_Perfume": "", "Ml_Vendido": "", "Estado": ""},
    }
    body = EstadoVentaUpdate(nuevo_estado="Anulado", filas_sheet=[50])

    with pytest.raises(HTTPException) as exc:
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)

    assert exc.value.status_code == 409
    repo.update_sales_multi_batch.assert_not_called()


# ── 3. filas_sheet nunca apunta al header ─────────────────────────────────────

@pytest.mark.parametrize("modelo, extra", [
    (EstadoVentaUpdate, {"nuevo_estado": "Entregado"}),
    (AgradecimientoUpdate, {"valor": "Enviado"}),
])
@pytest.mark.parametrize("fila", [0, 1, -3])
def test_filas_sheet_rechaza_header_y_negativos(modelo, extra, fila):
    with pytest.raises(ValidationError):
        modelo(filas_sheet=[5, fila], **extra)


def test_filas_sheet_acepta_desde_2():
    assert EstadoVentaUpdate(nuevo_estado="Entregado", filas_sheet=[2, 3]).filas_sheet == [2, 3]


# ── 4. Caché de stats no guarda resultado obsoleto ────────────────────────────

import backend.api.dependencies as deps


def _df_ventas():
    return pd.DataFrame({
        "ID_Compra": ["V1"], "Estado": ["Pendiente"], "Fecha": [pd.Timestamp("2026-01-05")],
        "Precio_Cobrado": [10.0], "Ml_Vendido": [5], "ID_Perfume": ["1"],
        "Celular": ["987654321"], "Tipo_Envio": ["Shalom"], "Distrito": ["Lima"],
        "Comprador": ["Ana"], "Direccion": ["Av 1"],
    })


_ENDPOINTS = [
    ("get_resumen", "_compute_resumen", deps.cache_resumen),
    ("get_historico", "_compute_historico", deps.cache_historico),
    ("get_clientes", "_compute_clientes", deps.cache_clientes),
]


def _llamar(endpoint):
    kwargs = {"limit": 30, "offset": 0, "q": None} if endpoint == "get_clientes" else {}
    return getattr(est, endpoint)(repo=MagicMock(), **kwargs)


@pytest.mark.parametrize("endpoint, compute, cache", _ENDPOINTS)
def test_invalidacion_durante_calculo_no_deja_cache_obsoleto(endpoint, compute, cache):
    deps.invalidar_derivados_ventas()
    original = getattr(est, compute)

    def compute_con_invalidacion(*args, **kwargs):
        resultado = original(*args, **kwargs)
        # Una venta llega mientras se calcula con datos ya viejos
        deps.invalidar_derivados_ventas()
        return resultado

    with patch.object(est, "get_ventas_cached", return_value=_df_ventas()), \
         patch.object(est, compute, side_effect=compute_con_invalidacion):
        _llamar(endpoint)

    assert cache.valor is None


@pytest.mark.parametrize("endpoint, compute, cache", _ENDPOINTS)
def test_sin_invalidacion_si_guarda_cache_y_no_recalcula(endpoint, compute, cache):
    deps.invalidar_derivados_ventas()
    with patch.object(est, "get_ventas_cached", return_value=_df_ventas()) as cargar:
        _llamar(endpoint)
        _llamar(endpoint)
    assert cache.valor is not None
    assert cargar.call_count == 1
    deps.invalidar_derivados_ventas()


def test_carga_fallida_da_503_sin_detalle_tecnico():
    deps.invalidar_derivados_ventas()
    with patch.object(est, "get_ventas_cached", side_effect=RuntimeError("token secreto xyz")):
        with pytest.raises(HTTPException) as exc:
            est.get_resumen(repo=MagicMock())
    assert exc.value.status_code == 503
    assert "xyz" not in exc.value.detail


# ── 10. Mismo criterio de "venta válida" en resumen, clientes e histórico ─────

def test_estado_vacio_no_cuenta_en_ninguna_metrica():
    from backend.core.config import hoy_peru
    hoy = pd.Timestamp(hoy_peru())
    valida = _df_ventas().assign(Fecha=hoy)
    df = pd.concat([valida, valida.assign(ID_Compra="V2", Estado="")], ignore_index=True)

    resumen = est._compute_resumen(df, 0)
    historico = est._compute_historico(df)
    clientes = est._compute_clientes(df)

    assert resumen["hoy"]["ventas"] == 1 and resumen["mes"]["total"] == 10.0
    assert historico["total_ventas"] == 1 and historico["total_ingresos"] == 10.0
    assert clientes[0]["total_compras"] == 1 and clientes[0]["total_gastado"] == 10.0


# ── 11. fecha de venta validada; health en UTC con zona ──────────────────────

from backend.api.models import VentaRequest


def _venta(fecha):
    return VentaRequest(
        comprador="Ana", celular="987654321", direccion="Av 1", tipo_envio="Shalom",
        fecha=fecha,
        items=[{"perfume": "P", "marca": "M", "id_perfume": "1", "ml": 5,
                "precio": 10.0, "metodo": "Yape"}],
    )


def test_fecha_iso_valida_se_mantiene_como_texto():
    v = _venta("2026-12-13")
    assert v.fecha == "2026-12-13"
    # va directo a la fila de Sheets: debe seguir siendo str
    assert isinstance(v.model_dump()["fecha"], str)


@pytest.mark.parametrize("mala", ["13/12/2026", "2026-13-01", "hoy", "", "2026-12-13T10:00:00"])
def test_fecha_invalida_rechazada(mala):
    with pytest.raises(ValidationError):
        _venta(mala)


def test_health_timestamp_utc():
    from backend.api.main import health
    ts = health()["timestamp"]
    assert ts.endswith("Z") and "+00:00" not in ts
