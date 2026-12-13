"""Mejoras backend: lock de IDs de cotización, verificación de filas en
todos los PUT de ventas, transiciones finales de cotización, total_compras
por pedido, warning de restock, ml solo decants y edición de nombre/dirección."""
import threading
from datetime import date
from unittest.mock import MagicMock, patch

import pandas as pd
import pytest
from fastapi import HTTPException
from pydantic import ValidationError

from backend.api import dependencies as deps
from backend.api.models import (
    AgradecimientoUpdate, EdicionVentaUpdate, EstadoCotizacionUpdate, EstadoVentaUpdate,
)
from backend.api.routes import cotizaciones as cot_route
from backend.api.routes import estadisticas as est
from backend.api.routes import ventas as ventas_route
from backend.core.config import COL_COMPRADOR_NUM, COL_DIRECCION_NUM
from backend.repositories.sheets_repository import SheetsRepository


def _repo_de(id_venta):
    repo = MagicMock()
    repo.get_sale_rows_batch.side_effect = lambda filas: {
        f: {"ID_Compra": id_venta} for f in filas
    }
    return repo


def _repo_ajeno():
    """Fila 11 pertenece a otra venta (hoja editada a mano)."""
    repo = MagicMock()
    repo.get_sale_rows_batch.return_value = {
        10: {"ID_Compra": "V001"}, 11: {"ID_Compra": "V002"},
    }
    return repo


# ── 1. save_quote: IDs únicos con POST concurrentes ───────────────────────────

def test_save_quote_concurrente_no_repite_id():
    repo = SheetsRepository({})
    hoja = ["ID_Cotizacion"]
    ws = MagicMock()
    ws.col_values.side_effect = lambda col: list(hoja)

    def _append(rows, **kw):
        threading.Event().wait(0.05)  # ventana entre leer ID y escribir
        hoja.extend(r[0] for r in rows)
    ws.append_rows.side_effect = _append

    items = [{"marca": "M", "perfume": "P", "ml": 5, "precio": 10.0, "id_perfume": "1"}]
    ids = []
    with patch.object(repo, "_get_worksheet", return_value=ws):
        hilos = [
            threading.Thread(target=lambda: ids.append(repo.save_quote("987654321", items, 10.0)))
            for _ in range(3)
        ]
        for h in hilos:
            h.start()
        for h in hilos:
            h.join()

    assert sorted(ids) == ["C001", "C002", "C003"]


# ── find_quote ────────────────────────────────────────────────────────────────

def test_find_quote_devuelve_fila_y_estado_con_padding():
    repo = SheetsRepository({})
    ws = MagicMock()
    # La API omite celdas vacías al final: C003 sin Estado
    ws.batch_get.return_value = [[["C001"], ["C002"], ["C003"]], [["Enviado"], ["Aceptada"]]]
    with patch.object(repo, "_get_worksheet", return_value=ws):
        assert repo.find_quote("C002") == (3, "Aceptada")
        assert repo.find_quote("C003") == (4, "")
        assert repo.find_quote("C999") is None
    assert ws.batch_get.call_args[0][0] == ["A2:A", "F2:F"]
    ws.get_all_records.assert_not_called()


# ── 6. Transiciones de cotización ─────────────────────────────────────────────

@pytest.mark.parametrize("actual", ["Aceptada", "Anulado"])
def test_put_cotizacion_estado_final_no_cambia(actual):
    repo = MagicMock()
    repo.find_quote.return_value = (5, actual)
    with pytest.raises(HTTPException) as exc:
        cot_route.actualizar_estado_cotizacion(
            "C001", EstadoCotizacionUpdate(nuevo_estado="Enviado"), repo
        )
    assert exc.value.status_code == 409
    repo.update_quote_status.assert_not_called()


def test_put_cotizacion_mismo_estado_es_idempotente_sin_escribir():
    repo = MagicMock()
    repo.find_quote.return_value = (5, "Aceptada")
    with patch.object(cot_route, "invalidar_cache_cotizaciones"):
        r = cot_route.actualizar_estado_cotizacion(
            "C001", EstadoCotizacionUpdate(nuevo_estado="Aceptada"), repo
        )
    assert r == {"id_cotizacion": "C001", "estado": "Aceptada"}
    repo.update_quote_status.assert_not_called()


def test_put_cotizacion_enviado_a_anulado_escribe():
    repo = MagicMock()
    repo.find_quote.return_value = (5, "Enviado")
    with patch.object(cot_route, "invalidar_cache_cotizaciones"):
        cot_route.actualizar_estado_cotizacion(
            "C001", EstadoCotizacionUpdate(nuevo_estado="Anulado"), repo
        )
    assert repo.update_quote_status.call_args.kwargs["fila_sheet"] == 5


def test_listar_cotizaciones_fecha_desde(monkeypatch):
    df = pd.DataFrame([
        {"ID_Cotizacion": "C001", "Fecha": pd.Timestamp("2026-12-01"), "Celular": "9", "Estado": "Enviado"},
        {"ID_Cotizacion": "C002", "Fecha": pd.Timestamp("2026-12-10"), "Celular": "9", "Estado": "Enviado"},
    ])
    monkeypatch.setattr(cot_route, "get_cotizaciones_cached", lambda repo: df)
    r = cot_route.listar_cotizaciones(
        limit=50, offset=0, estado=None, fecha_desde=date(2026, 12, 5), repo=None
    )
    assert [c["id_cotizacion"] for c in r["items"]] == ["C002"]


# ── 2. Entregado / agradecimiento verifican filas ─────────────────────────────

def test_entregado_rechaza_filas_de_otra_venta():
    repo = _repo_ajeno()
    body = EstadoVentaUpdate(nuevo_estado="Entregado", filas_sheet=[10, 11])
    with pytest.raises(HTTPException) as exc:
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)
    assert exc.value.status_code == 409
    repo.update_sales_multi_batch.assert_not_called()


def test_agradecimiento_rechaza_filas_de_otra_venta():
    repo = _repo_ajeno()
    body = AgradecimientoUpdate(valor="Enviado", filas_sheet=[10, 11])
    with pytest.raises(HTTPException) as exc:
        ventas_route.actualizar_agradecimiento("V001", body, repo=repo)
    assert exc.value.status_code == 409
    repo.update_sales_multi_batch.assert_not_called()


def test_verificacion_sin_poder_leer_da_503_sin_escribir():
    repo = MagicMock()
    repo.get_sale_rows_batch.side_effect = ConnectionError("caido")
    body = EstadoVentaUpdate(nuevo_estado="Entregado", filas_sheet=[10])
    with pytest.raises(HTTPException) as exc:
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)
    assert exc.value.status_code == 503
    repo.update_sales_multi_batch.assert_not_called()


# ── 3. total_compras cuenta pedidos ───────────────────────────────────────────

def test_cliente_total_compras_cuenta_pedidos_no_items(monkeypatch):
    base = {"Celular": "987654321", "Comprador": "Ana", "Direccion": "Av 1",
            "Tipo_Envio": "Shalom", "Metodo_Pago": "Yape", "ID_Perfume": "P1"}
    df = pd.DataFrame([
        {**base, "ID_Compra": "V001", "fila_sheet": 2},
        {**base, "ID_Compra": "V001", "fila_sheet": 3},
        {**base, "ID_Compra": "V001", "fila_sheet": 4},
        {**base, "ID_Compra": "V002", "fila_sheet": 5},
    ])
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: df)
    r = ventas_route.ventas_por_cliente("987654321", repo=None)
    assert r["resumen"]["total_compras"] == 2


# ── 4. Restock fallido → warning ──────────────────────────────────────────────

def test_anular_con_restock_fallido_devuelve_warning():
    repo = MagicMock()
    repo.get_sale_rows_batch.return_value = {
        10: {"ID_Compra": "V001", "ID_Perfume": "P1", "Ml_Vendido": "5", "Estado": "Pendiente"},
    }
    repo.fetch_catalog.side_effect = ConnectionError("sheets caido")
    body = EstadoVentaUpdate(nuevo_estado="Anulado", filas_sheet=[10])
    with patch.object(ventas_route, "invalidar_cache_catalogo"), \
         patch.object(ventas_route, "invalidar_derivados_ventas"):
        r = ventas_route.actualizar_estado_venta("V001", body, repo=repo)
    assert r["estado"] == "Anulado"
    assert "stock" in r["warning"]


# ── 5. register_complete_sale usa catálogo sin enriquecer ─────────────────────

def test_register_complete_sale_fetch_catalog_sin_enrich():
    repo = SheetsRepository({})
    cliente = {"fecha": "2026-12-13", "comprador": "ana", "celular": "987654321",
               "direccion": "av 1", "tipo_envio": "Shalom"}
    cesta = [{"id_perfume": "P1", "ml": 5, "precio": 20.0, "metodo": "Yape"}]
    with patch.object(repo, "get_next_sale_id", return_value="V001"), \
         patch.object(repo, "append_sale_rows"), \
         patch.object(repo, "update_stock_batch"), \
         patch.object(repo, "fetch_catalog", return_value=pd.DataFrame()) as fc:
        repo.register_complete_sale(cesta, cliente, 0.04)
    fc.assert_called_once_with(enrich=False)


# ── 7. ml solo decants ────────────────────────────────────────────────────────

def _df_stats():
    hoy = pd.Timestamp(est.hoy_peru())
    base = {"Celular": "9", "Estado": "Entregado", "Fecha": hoy, "Tipo_Envio": "Shalom"}
    return pd.DataFrame([
        {**base, "ID_Compra": "V001", "ID_Perfume": "P1", "Ml_Vendido": 5, "Precio_Cobrado": 20.0},
        {**base, "ID_Compra": "V001", "ID_Perfume": "P2", "Ml_Vendido": 10, "Precio_Cobrado": 35.0},
        {**base, "ID_Compra": "V002", "ID_Perfume": "P3", "Ml_Vendido": 100, "Precio_Cobrado": 300.0},
    ])


def test_resumen_ml_solo_cuenta_decants():
    r = est._compute_resumen(_df_stats(), 0)
    assert r["hoy"]["ml"] == 15
    assert r["mes"]["ml"] == 15
    assert sum(d["ml"] for d in r["semanal"]) == 15
    # Soles y pedidos sí incluyen el completo
    assert r["hoy"]["total"] == 355.0 and r["hoy"]["ventas"] == 2


def test_historico_total_ml_solo_cuenta_decants():
    h = est._compute_historico(_df_stats())
    assert h["total_ml"] == 15
    assert h["por_mes"][0]["total_ml"] == 15


# ── D. Editar nombre / dirección ──────────────────────────────────────────────

def test_edicion_modelo_requiere_algun_campo():
    with pytest.raises(ValidationError):
        EdicionVentaUpdate(filas_sheet=[2])


def test_edicion_modelo_rechaza_vacio_y_aplica_title():
    with pytest.raises(ValidationError):
        EdicionVentaUpdate(comprador="   ", filas_sheet=[2])
    m = EdicionVentaUpdate(comprador="  ana perez ", direccion="av. sol 123", filas_sheet=[2])
    assert m.comprador == "Ana Perez" and m.direccion == "Av. Sol 123"


def test_edicion_modelo_rechaza_fila_header():
    with pytest.raises(ValidationError):
        EdicionVentaUpdate(comprador="Ana", filas_sheet=[1])


def _cargar_cache_ventas():
    df = pd.DataFrame([
        {"ID_Compra": "V1", "Comprador": "Ana", "Direccion": "Av 1", "Estado": "Pendiente", "fila_sheet": 2},
        {"ID_Compra": "V1", "Comprador": "Ana", "Direccion": "Av 1", "Estado": "Pendiente", "fila_sheet": 3},
        {"ID_Compra": "V2", "Comprador": "Beto", "Direccion": "Jr 2", "Estado": "Pendiente", "fila_sheet": 4},
    ])
    deps._cache_ventas.clear()
    repo_cache = MagicMock()
    repo_cache.fetch_sales.return_value = df
    deps.get_ventas_cached(repo_cache)
    return repo_cache


def test_editar_datos_escribe_parchea_cache_e_invalida_stats():
    repo_cache = _cargar_cache_ventas()
    repo = _repo_de("V1")
    body = EdicionVentaUpdate(comprador="ana maria", direccion="av 9", filas_sheet=[2, 3])
    with patch.object(ventas_route, "invalidar_derivados_ventas") as inv:
        r = ventas_route.editar_datos_venta("V1", body, repo=repo)

    cambio = {COL_COMPRADOR_NUM: "Ana Maria", COL_DIRECCION_NUM: "Av 9"}
    assert repo.update_sales_multi_batch.call_args[0][0] == [(2, cambio), (3, cambio)]
    inv.assert_called_once()
    assert r == {"id_venta": "V1", "comprador": "Ana Maria", "direccion": "Av 9"}

    df = deps.get_ventas_cached(repo_cache)
    assert repo_cache.fetch_sales.call_count == 1  # sin releer la hoja
    assert list(df["Comprador"]) == ["Ana Maria", "Ana Maria", "Beto"]
    assert list(df["Direccion"]) == ["Av 9", "Av 9", "Jr 2"]
    deps._cache_ventas.clear()


def test_editar_solo_direccion_no_toca_comprador():
    repo = _repo_de("V1")
    body = EdicionVentaUpdate(direccion="av 9", filas_sheet=[2])
    with patch.object(ventas_route, "invalidar_derivados_ventas"), \
         patch.object(ventas_route, "parchear_cache_ventas"):
        ventas_route.editar_datos_venta("V1", body, repo=repo)
    assert repo.update_sales_multi_batch.call_args[0][0] == [(2, {COL_DIRECCION_NUM: "Av 9"})]


def test_editar_datos_rechaza_filas_de_otra_venta():
    repo = _repo_ajeno()
    body = EdicionVentaUpdate(comprador="Ana", filas_sheet=[10, 11])
    with pytest.raises(HTTPException) as exc:
        ventas_route.editar_datos_venta("V001", body, repo=repo)
    assert exc.value.status_code == 409
    repo.update_sales_multi_batch.assert_not_called()


def test_editar_datos_error_sheets_500():
    repo = _repo_de("V1")
    repo.update_sales_multi_batch.side_effect = RuntimeError("caido")
    body = EdicionVentaUpdate(comprador="Ana", filas_sheet=[2])
    with pytest.raises(HTTPException) as exc:
        ventas_route.editar_datos_venta("V1", body, repo=repo)
    assert exc.value.status_code == 500
