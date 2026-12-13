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


def test_append_sale_rows_no_duplica_si_falla_la_respuesta():
    repo = _repo()
    ws = MagicMock()
    ws.append_rows.side_effect = ConnectionError("read timeout")
    with patch.object(repo, "_get_worksheet", return_value=ws), \
         patch.object(repo, "invalidate_connection"):
        with pytest.raises(ConnectionError):
            repo.append_sale_rows([["V001"]])
    assert ws.append_rows.call_count == 1


def test_save_quote_no_duplica_si_falla_la_respuesta():
    repo = _repo()
    ws = MagicMock()
    ws.append_rows.side_effect = ConnectionError("read timeout")
    items = [{"marca": "M", "perfume": "P", "ml": 5, "precio": 10.0, "id_perfume": "1"}]
    with patch.object(repo, "_get_worksheet", return_value=ws), \
         patch.object(repo, "get_next_quote_id", return_value="C001"), \
         patch.object(repo, "invalidate_connection"):
        with pytest.raises(ConnectionError):
            repo.save_quote("987654321", items, 10.0)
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

def _df_ventas():
    return pd.DataFrame({
        "ID_Compra": ["V1"], "Estado": ["Pendiente"], "Fecha": [pd.Timestamp("2026-01-05")],
        "Precio_Cobrado": [10.0], "Ml_Vendido": [5], "ID_Perfume": ["1"],
        "Celular": ["987654321"], "Tipo_Envio": ["Shalom"], "Distrito": ["Lima"],
    })


@pytest.mark.parametrize("endpoint, compute, cache_attr", [
    ("get_resumen", "_compute_resumen", "_cache_stats"),
    ("get_historico", "_compute_historico", "_cache_historico"),
])
def test_invalidacion_durante_calculo_no_deja_cache_obsoleto(endpoint, compute, cache_attr):
    est._invalidar_cache_stats()
    original = getattr(est, compute)

    def compute_con_invalidacion(*args, **kwargs):
        resultado = original(*args, **kwargs)
        # Una venta llega mientras se calcula con datos ya viejos
        est._invalidar_cache_stats()
        return resultado

    with patch.object(est, "get_ventas_cached", return_value=_df_ventas()), \
         patch.object(est, compute, side_effect=compute_con_invalidacion):
        getattr(est, endpoint)(repo=MagicMock())

    assert getattr(est, cache_attr) is None


@pytest.mark.parametrize("endpoint, cache_attr", [
    ("get_resumen", "_cache_stats"),
    ("get_historico", "_cache_historico"),
])
def test_sin_invalidacion_si_guarda_cache(endpoint, cache_attr):
    est._invalidar_cache_stats()
    with patch.object(est, "get_ventas_cached", return_value=_df_ventas()):
        getattr(est, endpoint)(repo=MagicMock())
    assert getattr(est, cache_attr) is not None
    est._invalidar_cache_stats()
