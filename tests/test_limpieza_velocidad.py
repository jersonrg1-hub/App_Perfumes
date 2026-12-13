"""Tests del refactor de limpieza/velocidad: parche de stock en caché,
búsqueda de fila de cotización por columna de IDs, IDs correlativos e
índice de imágenes memoizado."""
from unittest.mock import MagicMock, patch

import pandas as pd
import pytest

import backend.api.dependencies as deps
from backend.repositories.sheets_repository import SheetsRepository


def _repo() -> SheetsRepository:
    repo = SheetsRepository.__new__(SheetsRepository)
    repo._worksheets = {}
    repo._client = None
    repo._spreadsheet = None
    repo._credentials_info = {}
    return repo


@pytest.fixture(autouse=True)
def _caches_limpios():
    deps.invalidar_cache_catalogo()
    yield
    deps.invalidar_cache_catalogo()


# ── parchear_cache_catalogo_stock ─────────────────────────────────────────────

def _catalogo():
    return pd.DataFrame({"ID_Perfume": [1, 2], "Stock_ml": [10.0, 50.0], "fila_sheet": [2, 3]})


def test_parche_stock_actualiza_solo_ese_perfume_sin_mutar_original():
    original = _catalogo()
    deps._cache_catalogo[deps._K] = original

    deps.parchear_cache_catalogo_stock("1", 35.0)

    nuevo = deps._cache_catalogo[deps._K]
    assert nuevo["Stock_ml"].tolist() == [35.0, 50.0]
    assert original["Stock_ml"].tolist() == [10.0, 50.0]  # copy-on-write


def test_parche_stock_sin_cache_no_hace_nada():
    deps.parchear_cache_catalogo_stock("1", 35.0)
    assert deps._K not in deps._cache_catalogo


def test_parche_stock_perfume_desconocido_invalida():
    deps._cache_catalogo[deps._K] = _catalogo()
    deps.parchear_cache_catalogo_stock("999", 5.0)
    assert deps._K not in deps._cache_catalogo


def test_ajustar_stock_parchea_en_vez_de_invalidar():
    from backend.api.routes import catalogo as catalogo_route
    from backend.api.models import AjusteStockRequest

    deps._cache_catalogo[deps._K] = _catalogo()
    repo = MagicMock()
    repo.add_stock.return_value = 60.0

    resp = catalogo_route.ajustar_stock("2", AjusteStockRequest(ml_delta=10), repo)

    assert resp.stock_ml_nuevo == 60.0
    assert deps._cache_catalogo[deps._K]["Stock_ml"].tolist() == [10.0, 60.0]


# ── find_quote_row ────────────────────────────────────────────────────────────

def test_find_quote_row_lee_solo_columna_ids():
    repo = _repo()
    ws = MagicMock()
    ws.col_values.return_value = ["ID_Cotizacion", "C001", "C002", "C003"]
    with patch.object(repo, "_get_worksheet", return_value=ws):
        assert repo.find_quote_row("C002") == 3
        assert repo.find_quote_row("C999") is None
    ws.col_values.assert_called_with(1)
    ws.get_all_records.assert_not_called()


def test_put_cotizacion_404_si_no_existe():
    from fastapi import HTTPException
    from backend.api.routes import cotizaciones as cot_route
    from backend.api.models import EstadoCotizacionUpdate

    repo = MagicMock()
    repo.find_quote_row.return_value = None
    with pytest.raises(HTTPException) as exc:
        cot_route.actualizar_estado_cotizacion(
            "C404", EstadoCotizacionUpdate(nuevo_estado="Anulado"), repo
        )
    assert exc.value.status_code == 404
    repo.update_quote_status.assert_not_called()


# ── IDs correlativos ──────────────────────────────────────────────────────────

@pytest.mark.parametrize("ids, esperado_v, esperado_c", [
    ([], "V001", "C001"),
    (["", "x"], "V001", "C001"),
    (["V001", "V007", "V003"], "V008", "C008"),
])
def test_siguiente_id(ids, esperado_v, esperado_c):
    repo = _repo()
    ws = MagicMock()
    ws.col_values.return_value = ["ID"] + ids
    with patch.object(repo, "_get_worksheet", return_value=ws):
        assert repo.get_next_sale_id() == esperado_v
        assert repo.get_next_quote_id() == esperado_c


# ── Índice de imágenes ────────────────────────────────────────────────────────

def test_image_url_matching_y_reconstruccion(tmp_path):
    marca = tmp_path / "chanel"
    marca.mkdir()
    (marca / "coco_noir.jpg").write_bytes(b"")
    (marca / "gabrielle.png").write_bytes(b"")
    try:
        deps.construir_image_index(tmp_path)
        assert deps.get_image_url("Chanel", "Coco Noir") == "/imagenes/chanel/coco_noir.jpg"
        assert deps.get_image_url("Chanel", "Gabrielle EDP") == "/imagenes/chanel/gabrielle.png"
        assert deps.get_image_url("Dior", "Sauvage") is None

        # Reconstruir limpia la memoización: una imagen nueva se ve al instante.
        (marca / "chance.jpg").write_bytes(b"")
        assert deps.get_image_url("Chanel", "Chance") is None
        deps.construir_image_index(tmp_path)
        assert deps.get_image_url("Chanel", "Chance") == "/imagenes/chanel/chance.jpg"
    finally:
        deps.construir_image_index(tmp_path / "no_existe")


def test_df_to_json_list_snake_y_cols():
    df = pd.DataFrame({"ID_Perfume": [1], "Precio_2ml": [float("nan")], "Otra": ["x"]})
    assert deps.df_to_json_list(df, cols=["ID_Perfume", "Precio_2ml", "Falta"], snake=True) == [
        {"id_perfume": 1, "precio_2ml": None}
    ]
    assert deps.df_to_json_list(df, cols=["Otra"]) == [{"Otra": "x"}]
