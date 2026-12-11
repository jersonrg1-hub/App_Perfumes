"""Tests del flujo de agradecimiento post-entrega (columna Agradecido)."""
from unittest.mock import MagicMock, patch

import pandas as pd
import pytest
from fastapi import HTTPException

from backend.core.config import COLUMNAS_VENTAS, COL_AGRADECIDO_NUM, COL_ESTADO_NUM
from backend.repositories.sheets_repository import SheetsRepository


def _repo_fake():
    repo = SheetsRepository.__new__(SheetsRepository)
    repo._worksheets = {}
    repo._client = None
    repo._spreadsheet = None
    repo._credentials_info = {}
    return repo


def test_columna_agradecido_es_la_14_despues_de_alias():
    assert COLUMNAS_VENTAS[-1] == "Agradecido"
    assert COLUMNAS_VENTAS[-2] == "alias"
    assert COL_AGRADECIDO_NUM == 14


def test_register_complete_sale_escribe_agradecido_vacio():
    repo = _repo_fake()
    ws = MagicMock()
    ws.col_values.return_value = ["ID_Compra"]

    cesta = [{"id_perfume": "P001", "ml": 5, "precio": 25.0, "metodo": "Yape"}]
    cliente = {
        "fecha": "2026-12-11", "comprador": "ana", "celular": "987654321",
        "direccion": "av test 123", "distrito": "surco", "tipo_envio": "Shalom",
    }

    with patch.object(repo, "_get_worksheet", return_value=ws), \
         patch.object(repo, "_ejecutar_con_reintento", side_effect=lambda fn, ctx: fn()), \
         patch.object(repo, "fetch_catalog", return_value=MagicMock(empty=True)):
        try:
            repo.register_complete_sale(cesta, cliente, merma_pct=0.04)
        except Exception:
            pass  # update_stock_batch falla con catálogo mockeado — irrelevante acá

    filas = ws.append_rows.call_args[0][0]
    assert len(filas[0]) == len(COLUMNAS_VENTAS)
    assert filas[0][13] == ""


from backend.api.models import EstadoVentaUpdate
from backend.api.routes import ventas as ventas_route


def _sin_caches():
    return (
        patch.object(ventas_route, "invalidar_cache_ventas"),
        patch.object(ventas_route, "invalidar_cache_catalogo"),
        patch.object(ventas_route._estadisticas_mod, "_invalidar_cache_stats"),
        patch.object(ventas_route._estadisticas_mod, "_invalidar_cache_clientes"),
    )


def test_entregado_escribe_estado_y_agradecido_pendiente():
    repo = MagicMock()
    body = EstadoVentaUpdate(nuevo_estado="Entregado", filas_sheet=[10, 11])
    a, b, c, d = _sin_caches()
    with a, b, c, d:
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)

    cambios = repo.update_sales_multi_batch.call_args[0][0]
    assert cambios == [
        (10, {COL_ESTADO_NUM: "Entregado", COL_AGRADECIDO_NUM: "Pendiente"}),
        (11, {COL_ESTADO_NUM: "Entregado", COL_AGRADECIDO_NUM: "Pendiente"}),
    ]


def test_anulado_no_toca_agradecido():
    repo = MagicMock()
    repo.get_sale_rows_batch.return_value = {
        10: {"ID_Perfume": "P001", "Ml_Vendido": "100", "Estado": "Pendiente"},
    }
    body = EstadoVentaUpdate(nuevo_estado="Anulado", filas_sheet=[10])
    a, b, c, d = _sin_caches()
    with a, b, c, d:
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)

    cambios = repo.update_sales_multi_batch.call_args[0][0]
    assert cambios == [(10, {COL_ESTADO_NUM: "Anulado"})]
