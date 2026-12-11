from datetime import date

import pandas as pd

from backend.api.routes import ventas as ventas_mod


def _df():
    return pd.DataFrame([
        {"ID_Compra": "V001", "Fecha": pd.Timestamp("2026-12-09"), "Estado": "Entregado", "fila_sheet": 2},
        {"ID_Compra": "V002", "Fecha": pd.Timestamp("2026-12-10"), "Estado": "Entregado", "fila_sheet": 3},
        {"ID_Compra": "V002", "Fecha": pd.Timestamp("2026-12-10"), "Estado": "Entregado", "fila_sheet": 4},
        {"ID_Compra": "V003", "Fecha": pd.Timestamp("2026-12-10"), "Estado": "Pendiente", "fila_sheet": 5},
        {"ID_Compra": "V004", "Fecha": pd.NaT,                     "Estado": "Entregado", "fila_sheet": 6},
    ])


def _listar(monkeypatch, **kwargs):
    monkeypatch.setattr(ventas_mod, "get_ventas_cached", lambda repo: _df())
    params = {"limit": 500, "offset": 0, "estado": None, "fecha": None, "repo": None}
    params.update(kwargs)
    return ventas_mod.listar_ventas(**params)


def test_fecha_devuelve_solo_ventas_de_ese_dia(monkeypatch):
    r = _listar(monkeypatch, fecha=date(2026, 12, 10))
    assert r["total"] == 3
    assert {i["id_compra"] for i in r["items"]} == {"V002", "V003"}


def test_fecha_sin_ventas_devuelve_vacio(monkeypatch):
    r = _listar(monkeypatch, fecha=date(2026, 12, 1))
    assert r["total"] == 0
    assert r["items"] == []


def test_fecha_combinada_con_estado(monkeypatch):
    r = _listar(monkeypatch, fecha=date(2026, 12, 10), estado="Pendiente")
    assert [i["id_compra"] for i in r["items"]] == ["V003"]


def test_sin_fecha_devuelve_todo(monkeypatch):
    r = _listar(monkeypatch)
    assert r["total"] == 5
