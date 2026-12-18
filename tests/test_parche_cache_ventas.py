"""Cambiar estado/agradecimiento parchea el caché de ventas en vez de tirarlo:
la siguiente lectura no vuelve a Sheets y refleja el cambio al instante."""
from unittest.mock import MagicMock

import pandas as pd

import backend.api.dependencies as deps
from backend.api.models import AgradecimientoUpdate, EstadoVentaUpdate
from backend.api.routes import ventas as ventas_route


def _df():
    return pd.DataFrame({
        "ID_Compra":  ["V1", "V1", "V2"],
        "Estado":     ["Pendiente", "Pendiente", "Pendiente"],
        "Agradecido": ["", "", ""],
        "Fecha_Entregado": ["", "", ""],
        "fila_sheet": [2, 3, 4],
    })


def _cargar_cache(df):
    deps.invalidar_cache_ventas()
    repo = MagicMock()
    repo.fetch_sales.return_value = df
    deps.get_ventas_cached(repo)
    return repo


def test_parche_actualiza_filas_sin_refetch():
    original = _df()
    repo = _cargar_cache(original)
    deps.parchear_cache_ventas([2, 3], {"Estado": "Entregado"})

    df = deps.get_ventas_cached(repo)
    assert repo.fetch_sales.call_count == 1
    assert list(df["Estado"]) == ["Entregado", "Entregado", "Pendiente"]
    # copy-on-write: el df que otra request ya tenía no cambia bajo sus pies
    assert list(original["Estado"]) == ["Pendiente"] * 3


def test_parche_eliminar_quita_filas():
    repo = _cargar_cache(_df())
    deps.parchear_cache_ventas([4], eliminar=True)
    df = deps.get_ventas_cached(repo)
    assert list(df["fila_sheet"]) == [2, 3]
    assert list(df.index) == [0, 1]


def test_parche_sin_cache_no_hace_nada():
    deps.invalidar_cache_ventas()
    deps.parchear_cache_ventas([2], {"Estado": "Entregado"})
    repo = MagicMock()
    repo.fetch_sales.return_value = _df()
    assert list(deps.get_ventas_cached(repo)["Estado"]) == ["Pendiente"] * 3


def test_parche_columna_inexistente_invalida():
    repo = _cargar_cache(_df().drop(columns=["Agradecido"]))
    deps.parchear_cache_ventas([2], {"Agradecido": "Pendiente"})
    deps.get_ventas_cached(repo)
    assert repo.fetch_sales.call_count == 2


def _repo_de(id_venta):
    """Repo mock cuyas filas leídas pertenecen todas a id_venta."""
    repo = MagicMock()
    repo.get_sale_rows_batch.side_effect = lambda filas: {
        f: {"ID_Compra": id_venta} for f in filas
    }
    return repo


def test_put_entregado_parchea_cache():
    repo_cache = _cargar_cache(_df())
    body = EstadoVentaUpdate(nuevo_estado="Entregado", filas_sheet=[2, 3])
    ventas_route.actualizar_estado_venta("V1", body, repo=_repo_de("V1"))

    df = deps.get_ventas_cached(repo_cache)
    assert repo_cache.fetch_sales.call_count == 1
    assert list(df["Estado"]) == ["Entregado", "Entregado", "Pendiente"]
    assert list(df["Agradecido"]) == ["Pendiente", "Pendiente", ""]


def test_put_anulado_quita_filas_del_cache():
    repo_cache = _cargar_cache(_df())
    repo = MagicMock()
    repo.get_sale_rows_batch.return_value = {
        4: {"ID_Compra": "V2", "Estado": "Pendiente", "ID_Perfume": "", "Ml_Vendido": 0},
    }
    body = EstadoVentaUpdate(nuevo_estado="Anulado", filas_sheet=[4])
    ventas_route.actualizar_estado_venta("V2", body, repo=repo)

    df = deps.get_ventas_cached(repo_cache)
    assert repo_cache.fetch_sales.call_count == 1
    assert list(df["ID_Compra"]) == ["V1", "V1"]


def test_put_agradecimiento_parchea_cache():
    repo_cache = _cargar_cache(_df())
    body = AgradecimientoUpdate(valor="Enviado", filas_sheet=[3])
    ventas_route.actualizar_agradecimiento("V1", body, repo=_repo_de("V1"))

    df = deps.get_ventas_cached(repo_cache)
    assert repo_cache.fetch_sales.call_count == 1
    assert list(df["Agradecido"]) == ["", "Enviado", ""]
