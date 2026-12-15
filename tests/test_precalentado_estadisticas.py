"""Refresco en segundo plano de ventas + estadísticas (precalentado).

Debe dejar las cachés calientes sin pisar nunca lo que la app escribió
mientras se leía Sheets.
"""
import threading
from unittest.mock import MagicMock

import pandas as pd
import pytest

import backend.api.dependencies as deps
from backend.api.routes import estadisticas as est


def _venta(id_compra: str, fila: int, precio: float = 10.0) -> dict:
    return {
        "ID_Compra": id_compra, "Fecha": "2026-12-01", "Comprador": "Ana",
        "Celular": "999000111", "ID_Perfume": "1", "Ml_Vendido": 5,
        "Precio_Cobrado": precio, "Tipo_Envio": "Motorizado",
        "Direccion": "", "Distrito": "Lince", "Estado": "Entregado",
        "fila_sheet": fila,
    }


@pytest.fixture(autouse=True)
def _limpiar():
    deps.invalidar_cache_ventas()
    deps.invalidar_derivados_ventas()
    yield
    deps.invalidar_cache_ventas()
    deps.invalidar_derivados_ventas()


def test_refrescar_ventas_reemplaza_cache_vigente():
    repo = MagicMock()
    repo.fetch_sales.return_value = pd.DataFrame([_venta("V001", 2)])
    deps.get_ventas_cached(repo)

    repo.fetch_sales.return_value = pd.DataFrame([_venta("V001", 2), _venta("V002", 3)])
    assert deps.refrescar_cache_ventas(repo) is True
    assert len(deps.get_ventas_cached(repo)) == 2


def test_refrescar_ventas_no_pisa_invalidacion_durante_lectura():
    """Si la app registra una venta mientras se lee Sheets, el df leído
    (quizá sin esa venta) no se guarda."""
    viejo = pd.DataFrame([_venta("V001", 2)])
    repo = MagicMock()

    def fetch_con_escritura():
        deps.invalidar_cache_ventas()  # POST /ventas en paralelo
        return viejo

    repo.fetch_sales.side_effect = fetch_con_escritura
    assert deps.refrescar_cache_ventas(repo) is False
    with deps._lock_ventas:
        assert deps._K not in deps._cache_ventas


def test_refrescar_ventas_no_pisa_parche_durante_lectura():
    repo = MagicMock()
    repo.fetch_sales.return_value = pd.DataFrame([_venta("V001", 2)])
    deps.get_ventas_cached(repo)

    def fetch_con_parche():
        deps.parchear_cache_ventas([2], {"Estado": "Pendiente"})
        return pd.DataFrame([_venta("V001", 2)])  # lectura previa al cambio

    repo.fetch_sales.side_effect = fetch_con_parche
    assert deps.refrescar_cache_ventas(repo) is False
    assert deps.get_ventas_cached(repo)["Estado"].tolist() == ["Pendiente"]


def test_cache_derivado_refrescar_recalcula_aunque_siga_vigente():
    c = deps.CacheDerivado(ttl=300)
    assert c.obtener(lambda: "a") == "a"
    assert c.obtener(lambda: "b") == "a"  # vigente: no recalcula
    assert c.refrescar(lambda: "c") == "c"
    assert c.valor == "c"


def test_cache_derivado_refrescar_respeta_invalidacion_durante_calculo():
    c = deps.CacheDerivado(ttl=300)

    def calcular():
        c.invalidar()
        return "viejo"

    c.refrescar(calcular)
    assert c.valor is None


def test_precalentar_deja_las_tres_estadisticas_listas():
    repo = MagicMock()
    repo.fetch_sales.return_value = pd.DataFrame([_venta("V001", 2, 25.0)])

    est.precalentar_estadisticas(repo)

    assert deps.cache_historico.valor["total_ingresos"] == 25.0
    assert deps.cache_resumen.valor is not None
    assert deps.cache_clientes.valor[0]["total_gastado"] == 25.0
    # Endpoint sale de memoria: no vuelve a leer Sheets.
    llamadas = repo.fetch_sales.call_count
    assert est.get_historico(repo)["total_ingresos"] == 25.0
    assert repo.fetch_sales.call_count == llamadas


def test_precalentar_no_guarda_historico_viejo_si_entra_venta():
    """Venta registrada mientras se calcula el histórico: el cálculo con
    datos viejos se descarta y la próxima request ve la venta nueva."""
    df1 = pd.DataFrame([_venta("V001", 2, 10.0)])
    df2 = pd.DataFrame([_venta("V001", 2, 10.0), _venta("V002", 3, 30.0)])
    repo = MagicMock()
    repo.fetch_sales.return_value = df1

    original = est._compute_historico
    disparado = threading.Event()

    def compute_con_venta(df):
        r = original(df)
        if not disparado.is_set():
            disparado.set()
            repo.fetch_sales.return_value = df2
            # Igual que _invalidar_caches_venta en ventas.py
            deps.invalidar_cache_ventas()
            deps.invalidar_derivados_ventas()
        return r

    est._compute_historico = compute_con_venta
    try:
        est.precalentar_estadisticas(repo)
    finally:
        est._compute_historico = original

    assert deps.cache_historico.valor is None
    assert est.get_historico(repo)["total_ingresos"] == 40.0
