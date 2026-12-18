"""Datos del envío Shalom (Nro. de orden, código y clave) en las filas de una
venta: columnas nuevas O-Q de Ventas_Pendientes, PUT /ventas/{id}/shalom."""
from unittest.mock import MagicMock, patch

import pandas as pd
import pytest
from fastapi import HTTPException
from pydantic import ValidationError

from backend.api import dependencies as deps
from backend.api.models import ShalomEnvioUpdate, VentaResponse
from backend.api.routes import ventas as ventas_route
from backend.core.config import (
    COL_AGRADECIDO_NUM, COL_SHALOM_CLAVE_NUM, COL_SHALOM_CODIGO_NUM,
    COL_SHALOM_ORDEN_NUM, COLUMNAS_VENTAS,
)
from backend.repositories.sheets_repository import SheetsRepository


@pytest.fixture(autouse=True)
def _cache_ventas_limpio():
    # guardar_envio_shalom lee el caché de ventas (orden repetida): sin esto,
    # un test con repo MagicMock deja un DataFrame falso para los demás.
    deps._cache_ventas.clear()
    yield
    deps._cache_ventas.clear()


def test_columnas_shalom_van_despues_de_agradecido():
    assert COL_AGRADECIDO_NUM == 14
    assert COLUMNAS_VENTAS[14:17] == ["Shalom_Orden", "Shalom_Codigo", "Shalom_Clave"]
    assert (COL_SHALOM_ORDEN_NUM, COL_SHALOM_CODIGO_NUM, COL_SHALOM_CLAVE_NUM) == (15, 16, 17)


# ── Modelo ────────────────────────────────────────────────────────────────────

def test_modelo_normaliza():
    b = ShalomEnvioUpdate(orden=" 100000001 ", codigo=" k7px ", clave=" 4821 ", filas_sheet=[2])
    assert (b.orden, b.codigo, b.clave) == ("100000001", "K7PX", "4821")


@pytest.mark.parametrize("campo", ["orden", "codigo", "clave"])
def test_modelo_rechaza_vacios(campo):
    datos = {"orden": "100000001", "codigo": "K7PX", "clave": "4821", "filas_sheet": [2]}
    datos[campo] = "   "
    with pytest.raises(ValidationError):
        ShalomEnvioUpdate(**datos)


def test_modelo_orden_solo_digitos():
    with pytest.raises(ValidationError):
        ShalomEnvioUpdate(orden="10000A001", codigo="K7PX", clave="4821", filas_sheet=[2])


@pytest.mark.parametrize("codigo", ["K7P", "K7PX1", "K7-X", "K7 X", "ＫＸ７Ｐ"])
def test_modelo_codigo_4_alfanumericos(codigo):
    with pytest.raises(ValidationError):
        ShalomEnvioUpdate(orden="100000001", codigo=codigo, clave="4821", filas_sheet=[2])


@pytest.mark.parametrize("codigo", ["K7PX", "4821", "abcd"])
def test_modelo_codigo_valido(codigo):
    b = ShalomEnvioUpdate(orden="100000001", codigo=codigo, clave="4821", filas_sheet=[2])
    assert b.codigo == codigo.upper()


@pytest.mark.parametrize("clave", ["1", "482", "48210", "48A1", "４８２１"])
def test_modelo_clave_4_numeros(clave):
    with pytest.raises(ValidationError):
        ShalomEnvioUpdate(orden="100000001", codigo="K7PX", clave=clave, filas_sheet=[2])


def test_venta_response_coacciona_a_texto():
    v = VentaResponse(
        id_compra="V1", comprador="Ana", celular="9", id_perfume="1",
        shalom_orden=100000001, shalom_codigo=4821, shalom_clave="",
    )
    assert (v.shalom_orden, v.shalom_codigo, v.shalom_clave) == ("100000001", "4821", "")


# ── Repositorio: fetch_sales deja los campos como texto ──────────────────────

def test_fetch_sales_campos_shalom_como_texto():
    repo = SheetsRepository.__new__(SheetsRepository)
    datos = [{"ID_Compra": "V1", "Estado": "Pendiente", "Shalom_Orden": 100000001,
              "Shalom_Codigo": 4821, "Shalom_Clave": ""}]
    with patch.object(repo, "_leer_registros", return_value=datos):
        df = repo.fetch_sales()
    assert df.loc[0, "Shalom_Orden"] == "100000001"
    assert df.loc[0, "Shalom_Codigo"] == "4821"
    assert df.loc[0, "Shalom_Clave"] == ""


# ── Endpoint ──────────────────────────────────────────────────────────────────

def _repo_de(id_venta):
    repo = MagicMock()
    repo.get_sale_rows_batch.side_effect = lambda filas: {
        f: {"ID_Compra": id_venta} for f in filas
    }
    return repo


def _body(**kw):
    datos = {"orden": "100000001", "codigo": "0T93", "clave": "0482", "filas_sheet": [2, 3]}
    datos.update(kw)
    return ShalomEnvioUpdate(**datos)


def test_guardar_shalom_escribe_como_texto_en_todas_las_filas_y_parchea_cache():
    df = pd.DataFrame([
        {"ID_Compra": "V1", "Estado": "Pendiente", "fila_sheet": 2,
         "Shalom_Orden": "", "Shalom_Codigo": "", "Shalom_Clave": ""},
        {"ID_Compra": "V1", "Estado": "Pendiente", "fila_sheet": 3,
         "Shalom_Orden": "", "Shalom_Codigo": "", "Shalom_Clave": ""},
    ])
    deps._cache_ventas.clear()
    repo_cache = MagicMock()
    repo_cache.fetch_sales.return_value = df
    deps.get_ventas_cached(repo_cache)

    repo = _repo_de("V1")
    r = ventas_route.guardar_envio_shalom("V1", _body(), repo=repo)

    # Apóstrofo: USER_ENTERED guarda texto ("0482" no pierde el cero).
    cambio = {COL_SHALOM_ORDEN_NUM: "'100000001", COL_SHALOM_CODIGO_NUM: "'0T93",
              COL_SHALOM_CLAVE_NUM: "'0482"}
    assert repo.update_sales_multi_batch.call_args[0][0] == [(2, cambio), (3, cambio)]
    assert r == {"id_venta": "V1", "orden": "100000001", "codigo": "0T93", "clave": "0482"}

    cache = deps.get_ventas_cached(repo_cache)
    assert repo_cache.fetch_sales.call_count == 1
    assert list(cache["Shalom_Clave"]) == ["0482", "0482"]
    deps._cache_ventas.clear()


def test_guardar_shalom_rechaza_filas_de_otra_venta():
    repo = MagicMock()
    repo.get_sale_rows_batch.return_value = {2: {"ID_Compra": "V1"}, 3: {"ID_Compra": "V2"}}
    with pytest.raises(HTTPException) as exc:
        ventas_route.guardar_envio_shalom("V1", _body(), repo=repo)
    assert exc.value.status_code == 409
    repo.update_sales_multi_batch.assert_not_called()


def test_guardar_shalom_error_sheets_500():
    repo = _repo_de("V1")
    repo.update_sales_multi_batch.side_effect = RuntimeError("caido")
    with patch.object(ventas_route, "parchear_cache_ventas") as parche:
        with pytest.raises(HTTPException) as exc:
            ventas_route.guardar_envio_shalom("V1", _body(), repo=repo)
    assert exc.value.status_code == 500
    parche.assert_not_called()


def test_fetch_sales_conserva_ceros_a_la_izquierda():
    """gspread convierte el texto "0482" en el número 482 al leer
    (numericise): las columnas Shalom deben quedar fuera de esa conversión."""
    import gspread.utils

    fila = ["V1", "Pendiente", "100000001", "0T93", "0482"]
    encabezados = ["ID_Compra", "Estado", "Shalom_Orden", "Shalom_Codigo", "Shalom_Clave"]

    def get_all_records(value_render_option=None, numericise_ignore=()):
        # Igual que gspread: índices 1-based de columnas a no convertir,
        # contados sobre la hoja real (Shalom = O-Q).
        ignore = {i - (COL_SHALOM_ORDEN_NUM - 3) for i in numericise_ignore}
        valores = gspread.utils.numericise_all(fila, ignore=ignore)
        return [dict(zip(encabezados, valores))]

    hoja = MagicMock()
    hoja.get_all_records.side_effect = get_all_records
    repo = SheetsRepository.__new__(SheetsRepository)
    with patch.object(repo, "_get_worksheet", return_value=hoja), \
         patch.object(repo, "_ejecutar_con_reintento", side_effect=lambda f, _c: f()):
        df = repo.fetch_sales()
    assert df.loc[0, "Shalom_Clave"] == "0482"
    assert df.loc[0, "Shalom_Codigo"] == "0T93"
    assert df.loc[0, "Shalom_Orden"] == "100000001"


# ── Orden repetida en otra venta ──────────────────────────────────────────────

def _cache_con(filas):
    deps._cache_ventas.clear()
    repo_cache = MagicMock()
    repo_cache.fetch_sales.return_value = pd.DataFrame(filas)
    deps.get_ventas_cached(repo_cache)


_FILA_V9 = {"ID_Compra": "V9", "Comprador": "Ana Salazar", "Estado": "Entregado",
            "fila_sheet": 9, "Shalom_Orden": "100000001", "Shalom_Codigo": "K7PX",
            "Shalom_Clave": "0240"}
_FILA_V1 = {"ID_Compra": "V1", "Comprador": "Luz", "Estado": "Pendiente",
            "fila_sheet": 2, "Shalom_Orden": "", "Shalom_Codigo": "", "Shalom_Clave": ""}


def test_guardar_shalom_orden_repetida_en_otra_venta_409():
    _cache_con([_FILA_V9, _FILA_V1])
    repo = _repo_de("V1")
    with pytest.raises(HTTPException) as exc:
        ventas_route.guardar_envio_shalom(
            "V1", _body(filas_sheet=[2], permitir_repetida=False), repo=repo)
    assert exc.value.status_code == 409
    assert exc.value.detail == {
        "codigo": "orden_repetida", "id_venta": "V9", "comprador": "Ana Salazar",
    }
    repo.update_sales_multi_batch.assert_not_called()
    deps._cache_ventas.clear()


def test_guardar_shalom_misma_venta_no_es_repetida():
    _cache_con([{**_FILA_V9, "ID_Compra": "V1", "fila_sheet": 2}])
    repo = _repo_de("V1")
    ventas_route.guardar_envio_shalom(
        "V1", _body(filas_sheet=[2], permitir_repetida=False), repo=repo)
    repo.update_sales_multi_batch.assert_called_once()
    deps._cache_ventas.clear()


def test_guardar_shalom_app_vieja_no_revisa_repetida():
    """Sin permitir_repetida (APK anterior) se guarda como antes."""
    _cache_con([_FILA_V9, _FILA_V1])
    repo = _repo_de("V1")
    ventas_route.guardar_envio_shalom("V1", _body(filas_sheet=[2]), repo=repo)
    repo.update_sales_multi_batch.assert_called_once()


def test_guardar_shalom_permitir_repetida():
    _cache_con([_FILA_V9, _FILA_V1])
    repo = _repo_de("V1")
    ventas_route.guardar_envio_shalom(
        "V1", _body(filas_sheet=[2], permitir_repetida=True), repo=repo)
    repo.update_sales_multi_batch.assert_called_once()
    deps._cache_ventas.clear()
