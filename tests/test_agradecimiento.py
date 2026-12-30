"""Tests del flujo de agradecimiento post-entrega (columna Agradecido)."""
from unittest.mock import MagicMock, patch

import pandas as pd
import pytest
from fastapi import HTTPException

from datetime import date

from backend.core.config import (
    COLUMNAS_VENTAS, COL_AGRADECIDO_NUM, COL_ESTADO_NUM, COL_FECHA_ENTREGADO_NUM,
)
from backend.repositories.sheets_repository import SheetsRepository


def _repo_fake():
    repo = SheetsRepository.__new__(SheetsRepository)
    repo._worksheets = {}
    repo._client = None
    repo._spreadsheet = None
    repo._credentials_info = {}
    return repo


def test_columna_agradecido_es_la_14_despues_de_alias():
    assert COLUMNAS_VENTAS[13] == "Agradecido"
    assert COLUMNAS_VENTAS[12] == "alias"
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
         patch.object(repo, "_ejecutar_con_reintento", side_effect=lambda fn, ctx, **kw: fn()), \
         patch.object(repo, "fetch_catalog", return_value=MagicMock(empty=True)):
        try:
            repo.register_complete_sale(cesta, cliente, merma_pct=0.04)
        except Exception:
            pass  # update_stock_batch falla con catálogo mockeado — irrelevante acá

    filas = ws.append_rows.call_args[0][0]
    # Una venta nueva llena A-N; las columnas Shalom (O-Q) quedan vacías.
    assert len(filas[0]) == COL_AGRADECIDO_NUM
    assert filas[0][13] == ""


from backend.api.models import EstadoVentaUpdate
from backend.api.routes import ventas as ventas_route


def _sin_caches():
    return (
        patch.object(ventas_route, "invalidar_cache_ventas"),
        patch.object(ventas_route, "invalidar_cache_catalogo"),
        patch.object(ventas_route, "invalidar_derivados_ventas"),
    )




def _repo_de(id_venta):
    """Repo mock cuyas filas leídas pertenecen todas a id_venta."""
    repo = MagicMock()
    repo.get_sale_rows_batch.side_effect = lambda filas: {
        f: {"ID_Compra": id_venta} for f in filas
    }
    return repo


def test_entregado_escribe_estado_agradecido_y_fecha_entregado():
    repo = _repo_de("V001")
    body = EstadoVentaUpdate(nuevo_estado="Entregado", filas_sheet=[10, 11])
    a, b, c = _sin_caches()
    with a, b, c, \
         patch.object(ventas_route, "hoy_peru", return_value=date(2026, 12, 17)), \
         patch.object(ventas_route, "parchear_cache_ventas") as parche:
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)

    esperado = {
        COL_ESTADO_NUM: "Entregado",
        COL_AGRADECIDO_NUM: "Pendiente",
        # Texto con apóstrofo: Sheets no la convierte en fecha/serial.
        COL_FECHA_ENTREGADO_NUM: "'2026-12-17",
    }
    cambios = repo.update_sales_multi_batch.call_args[0][0]
    assert cambios == [(10, esperado), (11, esperado)]
    assert repo.update_sales_multi_batch.call_count == 1
    assert parche.call_args[0][1] == {
        "Estado": "Entregado",
        "Agradecido": "Pendiente",
        "Fecha_Entregado": "2026-12-17",
    }


def test_columna_fecha_entregado_es_la_r():
    assert COLUMNAS_VENTAS[17] == "Fecha_Entregado"
    assert COL_FECHA_ENTREGADO_NUM == 18


def test_fetch_sales_normaliza_fecha_entregado():
    repo = SheetsRepository.__new__(SheetsRepository)
    serial = (date(2026, 12, 17) - date(1899, 12, 30)).days
    datos = [
        {"ID_Compra": "V1", "Estado": "Entregado", "Fecha_Entregado": "2026-12-17"},
        {"ID_Compra": "V2", "Estado": "Entregado", "Fecha_Entregado": serial},
        {"ID_Compra": "V3", "Estado": "Entregado", "Fecha_Entregado": ""},
        {"ID_Compra": "V4", "Estado": "Entregado", "Fecha_Entregado": "basura"},
    ]
    with patch.object(repo, "_leer_registros", return_value=datos):
        df = repo.fetch_sales()
    assert list(df["Fecha_Entregado"]) == ["2026-12-17", "2026-12-17", "", ""]


def test_venta_response_acepta_fecha_entregado():
    from backend.api.models import VentaResponse
    v = VentaResponse(
        id_compra="V001", comprador="Ana", celular="987654321",
        id_perfume="P1", fecha_entregado="2026-12-17",
    )
    assert v.fecha_entregado == "2026-12-17"


def test_anulado_no_toca_agradecido():
    repo = MagicMock()
    repo.get_sale_rows_batch.return_value = {
        10: {"ID_Compra": "V001", "ID_Perfume": "P001", "Ml_Vendido": "100", "Estado": "Pendiente"},
    }
    body = EstadoVentaUpdate(nuevo_estado="Anulado", filas_sheet=[10])
    a, b, c = _sin_caches()
    with a, b, c:
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)

    cambios = repo.update_sales_multi_batch.call_args[0][0]
    assert cambios == [(10, {COL_ESTADO_NUM: "Anulado"})]


def _df_ventas():
    base = {"Comprador": "Ana", "Celular": "987654321", "ID_Perfume": "P1"}
    return pd.DataFrame([
        {**base, "ID_Compra": "V001", "Estado": "Entregado", "Agradecido": "Pendiente", "fila_sheet": 2},
        {**base, "ID_Compra": "V001", "Estado": "Entregado", "Agradecido": "Pendiente", "fila_sheet": 3},
        {**base, "ID_Compra": "V002", "Estado": "Entregado", "Agradecido": "", "fila_sheet": 4},
        {**base, "ID_Compra": "V003", "Estado": "Entregado", "Agradecido": "Enviado", "fila_sheet": 5},
        {**base, "ID_Compra": "V004", "Estado": "Entregado", "Agradecido": "Omitido", "fila_sheet": 6},
        {**base, "ID_Compra": "V005", "Estado": "Pendiente", "Agradecido": "", "fila_sheet": 7},
    ])


def test_por_agradecer_solo_entregados_con_agradecido_pendiente(monkeypatch):
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: _df_ventas())
    r = ventas_route.listar_por_agradecer(repo=None)
    assert [v["fila_sheet"] for v in r] == [2, 3]
    assert all(v["agradecido"] == "Pendiente" for v in r)


def test_por_agradecer_sin_columna_devuelve_vacio(monkeypatch):
    df = _df_ventas().drop(columns=["Agradecido"])
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: df)
    assert ventas_route.listar_por_agradecer(repo=None) == []


def test_por_agradecer_df_vacio(monkeypatch):
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: pd.DataFrame())
    assert ventas_route.listar_por_agradecer(repo=None) == []


def test_venta_response_acepta_agradecido():
    from backend.api.models import VentaResponse
    v = VentaResponse(
        id_compra="V001", comprador="Ana", celular="987654321",
        id_perfume="P1", agradecido="Pendiente",
    )
    assert v.agradecido == "Pendiente"


from backend.api.models import AgradecimientoUpdate


@pytest.mark.parametrize("valor", ["Enviado", "Omitido", "Pendiente"])
def test_agradecimiento_escribe_valor_en_todas_las_filas(valor):
    repo = _repo_de("V001")
    body = AgradecimientoUpdate(valor=valor, filas_sheet=[10, 11])
    with patch.object(ventas_route, "parchear_cache_ventas") as parche:
        r = ventas_route.actualizar_agradecimiento("V001", body, repo=repo)

    assert repo.update_sales_multi_batch.call_args[0][0] == [
        (10, {COL_AGRADECIDO_NUM: valor}),
        (11, {COL_AGRADECIDO_NUM: valor}),
    ]
    parche.assert_called_once_with([10, 11], {"Agradecido": valor})
    assert r == {"id_venta": "V001", "agradecido": valor}


def test_agradecimiento_valor_invalido_422():
    repo = MagicMock()
    body = AgradecimientoUpdate(valor="Quizas", filas_sheet=[10])
    with pytest.raises(HTTPException) as exc:
        ventas_route.actualizar_agradecimiento("V001", body, repo=repo)
    assert exc.value.status_code == 422
    repo.update_sales_multi_batch.assert_not_called()


def test_agradecimiento_error_sheets_500():
    repo = _repo_de("V001")
    repo.update_sales_multi_batch.side_effect = RuntimeError("sheets caido")
    body = AgradecimientoUpdate(valor="Enviado", filas_sheet=[10])
    with pytest.raises(HTTPException) as exc:
        ventas_route.actualizar_agradecimiento("V001", body, repo=repo)
    assert exc.value.status_code == 500


def test_por_agradecer_incluye_compras_del_cliente(monkeypatch):
    df = pd.DataFrame([
        # Ana: 2 compras distintas (V001 con 2 items + V002) → recurrente
        {"ID_Compra": "V001", "Celular": "911111111", "Comprador": "Ana", "ID_Perfume": "P1",
         "Estado": "Entregado", "Agradecido": "Pendiente", "fila_sheet": 2},
        {"ID_Compra": "V001", "Celular": "911111111", "Comprador": "Ana", "ID_Perfume": "P2",
         "Estado": "Entregado", "Agradecido": "Pendiente", "fila_sheet": 3},
        {"ID_Compra": "V002", "Celular": "911111111", "Comprador": "Ana", "ID_Perfume": "P1",
         "Estado": "Entregado", "Agradecido": "Enviado", "fila_sheet": 4},
        # Beto: 1 sola compra → nuevo
        {"ID_Compra": "V003", "Celular": "922222222", "Comprador": "Beto", "ID_Perfume": "P1",
         "Estado": "Entregado", "Agradecido": "Pendiente", "fila_sheet": 5},
    ])
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: df)
    r = ventas_route.listar_por_agradecer(repo=None)
    por_fila = {v["fila_sheet"]: v["compras_cliente"] for v in r}
    # V001 es la primera compra de Ana: la V002 posterior no la vuelve
    # "recurrente" (el mensaje diría "qué alegría tenerte de vuelta").
    assert por_fila == {2: 1, 3: 1, 5: 1}


def _venta(id_compra, celular, fila, agradecido="Pendiente"):
    return {"ID_Compra": id_compra, "Celular": celular, "Comprador": "X",
            "ID_Perfume": "P1", "Estado": "Entregado",
            "Agradecido": agradecido, "fila_sheet": fila}


def test_por_agradecer_cuenta_compras_hasta_este_pedido(monkeypatch):
    df = pd.DataFrame([
        _venta("V001", "911111111", 2, agradecido="Enviado"),
        _venta("V002", "911111111", 3),
    ])
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: df)
    r = ventas_route.listar_por_agradecer(repo=None)
    assert [v["compras_cliente"] for v in r] == [2]


def test_por_agradecer_celular_vacio_no_es_recurrente(monkeypatch):
    # Ventas sin celular no son del mismo cliente aunque compartan "".
    df = pd.DataFrame([
        _venta("V001", "", 2, agradecido="Enviado"),
        _venta("V002", "nan", 3, agradecido="Enviado"),
        _venta("V003", "", 4),
    ])
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: df)
    r = ventas_route.listar_por_agradecer(repo=None)
    assert [v["compras_cliente"] for v in r] == [1]


def test_por_agradecer_celular_con_formato_distinto_es_el_mismo(monkeypatch):
    df = pd.DataFrame([
        _venta("V001", "+51 911 111 111", 2, agradecido="Enviado"),
        _venta("V002", "911-111-111", 3),
    ])
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: df)
    r = ventas_route.listar_por_agradecer(repo=None)
    assert [v["compras_cliente"] for v in r] == [2]


def _repo_con_estado(id_venta, estado):
    repo = MagicMock()
    repo.get_sale_rows_batch.side_effect = lambda filas: {
        f: {"ID_Compra": id_venta, "Estado": estado} for f in filas
    }
    return repo


def test_entregado_otra_vez_no_reabre_agradecimiento():
    """Reintento / lista vieja: una venta ya entregada (quizá ya agradecida)
    no vuelve a la cola de Agradecer ni cambia su Fecha_Entregado."""
    repo = _repo_con_estado("V001", "Entregado")
    body = EstadoVentaUpdate(nuevo_estado="Entregado", filas_sheet=[10, 11])
    a, b, c = _sin_caches()
    with a as inv_ventas, b, c, \
         patch.object(ventas_route, "parchear_cache_ventas") as parche:
        res = ventas_route.actualizar_estado_venta("V001", body, repo=repo)

    repo.update_sales_multi_batch.assert_not_called()
    parche.assert_not_called()
    # Por si un intento anterior escribió en Sheets sin parchear el caché.
    inv_ventas.assert_called_once()
    assert res["estado"] == "Entregado"
    assert res["warning"] is None


def test_entregado_con_una_fila_aun_pendiente_si_escribe():
    repo = MagicMock()
    repo.get_sale_rows_batch.side_effect = lambda filas: {
        10: {"ID_Compra": "V001", "Estado": "Entregado"},
        11: {"ID_Compra": "V001", "Estado": "Pendiente"},
    }
    body = EstadoVentaUpdate(nuevo_estado="Entregado", filas_sheet=[10, 11])
    a, b, c = _sin_caches()
    with a, b, c, patch.object(ventas_route, "parchear_cache_ventas"):
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)

    assert repo.update_sales_multi_batch.call_count == 1
