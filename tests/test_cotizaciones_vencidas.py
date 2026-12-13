"""Cotizaciones sin respuesta (Enviado/Confirmado) con más de 14 días pasan a
'Vencida': se calcula en el servicio, se escribe en 1 batch_update y se
aplica a lo sumo una vez por día al cargar el caché de cotizaciones."""
from datetime import date
from unittest.mock import MagicMock, patch

import pandas as pd

from backend.api import dependencies as deps
from backend.core.config import COL_ESTADO_COT, ESTADO_COT_VENCIDA
from backend.repositories.sheets_repository import SheetsRepository
from backend.services.cotizacion_service import filas_a_vencer

HOY = date(2026, 12, 13)  # limite = 2026-11-29


def _df(filas):
    df = pd.DataFrame(filas, columns=["ID_Cotizacion", "Fecha", "Estado", "fila_sheet"])
    df["Fecha"] = pd.to_datetime(df["Fecha"])
    return df


# ── Servicio puro ─────────────────────────────────────────────────────────────

def test_vence_solo_pendientes_con_mas_de_14_dias():
    df = _df([
        ("C001", "2026-11-28", "Enviado", 2),     # 15 días → vence
        ("C002", "2026-11-29", "Enviado", 3),     # 14 días justos → aún se ve en la app
        ("C003", "2026-11-01", "Confirmado", 4),  # vence
        ("C004", "2026-11-01", "Aceptada", 5),    # final, no se toca
        ("C005", "2026-11-01", "Anulado", 6),
        ("C006", "2026-11-01", "Vencida", 7),     # ya vencida
        ("C007", "2026-11-01", "enviado ", 8),    # tolera mayúsculas/espacios
    ])
    assert filas_a_vencer(df, HOY) == [2, 4, 8]


def test_fecha_invalida_no_vence():
    df = _df([("C001", None, "Enviado", 2)])
    assert filas_a_vencer(df, HOY) == []


def test_df_vacio_o_sin_columnas():
    assert filas_a_vencer(pd.DataFrame(), HOY) == []
    assert filas_a_vencer(pd.DataFrame({"Estado": ["Enviado"]}), HOY) == []


# ── Repositorio ───────────────────────────────────────────────────────────────

def _repo_fake():
    repo = SheetsRepository.__new__(SheetsRepository)
    repo._worksheets = {}
    repo._client = None
    repo._spreadsheet = None
    repo._credentials_info = {}
    return repo


def test_update_quotes_status_batch_una_sola_llamada():
    repo = _repo_fake()
    ws = MagicMock()
    with patch.object(repo, "_get_worksheet", return_value=ws), \
         patch.object(repo, "_ejecutar_con_reintento", side_effect=lambda fn, ctx, **kw: fn()):
        repo.update_quotes_status_batch([2, 8], "Vencida")

    ws.batch_update.assert_called_once()
    peticiones = ws.batch_update.call_args[0][0]
    col = chr(ord("A") + COL_ESTADO_COT - 1)
    assert peticiones == [
        {"range": f"{col}2", "values": [["Vencida"]]},
        {"range": f"{col}8", "values": [["Vencida"]]},
    ]


def test_update_quotes_status_batch_sin_filas_no_escribe():
    repo = _repo_fake()
    ws = MagicMock()
    with patch.object(repo, "_get_worksheet", return_value=ws):
        repo.update_quotes_status_batch([], "Vencida")
    ws.batch_update.assert_not_called()


# ── Caché: aplica una vez por día ─────────────────────────────────────────────

def _repo_con(df):
    repo = MagicMock()
    repo.fetch_quotes.side_effect = lambda: df.copy()
    return repo


def _reset():
    deps.invalidar_cache_cotizaciones()
    deps._dia_vencimiento_cot = None


def test_cache_marca_vencidas_en_hoja_y_en_memoria():
    _reset()
    df = _df([("C001", "2026-11-01", "Enviado", 2), ("C002", "2026-12-12", "Enviado", 3)])
    repo = _repo_con(df)
    with patch.object(deps, "hoy_peru", return_value=HOY):
        res = deps.get_cotizaciones_cached(repo)

    repo.update_quotes_status_batch.assert_called_once_with([2], ESTADO_COT_VENCIDA)
    assert list(res["Estado"]) == [ESTADO_COT_VENCIDA, "Enviado"]
    _reset()


def test_cache_no_repite_el_mismo_dia():
    _reset()
    df = _df([("C001", "2026-11-01", "Enviado", 2)])
    repo = _repo_con(df)
    with patch.object(deps, "hoy_peru", return_value=HOY):
        deps.get_cotizaciones_cached(repo)
        deps.invalidar_cache_cotizaciones()
        deps.get_cotizaciones_cached(repo)
    assert repo.update_quotes_status_batch.call_count == 1
    _reset()


def test_fallo_al_escribir_no_rompe_la_lectura_y_reintenta():
    _reset()
    df = _df([("C001", "2026-11-01", "Enviado", 2)])
    repo = _repo_con(df)
    repo.update_quotes_status_batch.side_effect = [RuntimeError("quota"), None]
    with patch.object(deps, "hoy_peru", return_value=HOY):
        res = deps.get_cotizaciones_cached(repo)
        assert list(res["Estado"]) == ["Enviado"]  # no se marcó en memoria
        deps.invalidar_cache_cotizaciones()
        res = deps.get_cotizaciones_cached(repo)
    assert repo.update_quotes_status_batch.call_count == 2
    assert list(res["Estado"]) == [ESTADO_COT_VENCIDA]
    _reset()
