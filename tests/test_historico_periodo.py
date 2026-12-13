import pandas as pd

from backend.api.routes.estadisticas import _compute_historico, _empty_historico


def _df(filas):
    base = {
        "ID_Compra": "V001", "Estado": "Entregado", "Fecha": "2026-10-05",
        "Celular": "999", "Ml_Vendido": 5, "Precio_Cobrado": 15.0, "ID_Perfume": "1",
    }
    return pd.DataFrame([{**base, **f} for f in filas])


def _ids(lista):
    return [r["id_perfume"] for r in lista]


def _mes(result, clave):
    return next(m for m in result["por_mes"] if m["clave"] == clave)


def test_distritos_por_mes_solo_cuentan_ese_mes():
    df = _df([
        {"ID_Compra": "V001", "Fecha": "2026-10-05", "Distrito": "Surco"},
        {"ID_Compra": "V002", "Fecha": "2026-10-06", "Distrito": "surco "},
        {"ID_Compra": "V003", "Fecha": "2026-11-02", "Distrito": "Jesús María"},
    ])
    r = _compute_historico(df)
    oct_ = _mes(r, "2026-10")["distritos"]
    nov = _mes(r, "2026-11")["distritos"]
    assert [d["nombre"] for d in oct_] == ["Surco"]
    assert oct_[0]["pedidos"] == 2
    assert oct_[0]["total_soles"] == 30.0
    assert [d["nombre"] for d in nov] == ["Jesus Maria"]
    # El total sigue incluyendo ambos meses.
    assert {d["nombre"] for d in r["ranking_distritos"]} == {"Surco", "Jesus Maria"}


def test_distritos_por_mes_vacio_sin_columna():
    r = _compute_historico(_df([{}]))
    assert r["por_mes"][0]["distritos"] == []


def test_listas_por_mes_sin_tope_de_10():
    df = _df([{"ID_Perfume": str(i), "Ml_Vendido": 5} for i in range(15)])
    mes = _compute_historico(df)["por_mes"][0]
    assert len(mes["top_decants"]) == 15
    assert len(mes["top_perfumes"]) == 15


def test_tops_totales_separan_decants_y_completos():
    df = _df([
        {"ID_Perfume": "1", "Ml_Vendido": 10,  "Precio_Cobrado": 30.0, "Fecha": "2026-10-05"},
        {"ID_Perfume": "2", "Ml_Vendido": 100, "Precio_Cobrado": 300.0, "Fecha": "2026-10-05"},
        {"ID_Perfume": "3", "Ml_Vendido": 50,  "Precio_Cobrado": 150.0, "Fecha": "2026-11-05"},
        {"ID_Perfume": "3", "Ml_Vendido": 50,  "Precio_Cobrado": 150.0, "Fecha": "2026-11-06"},
    ])
    r = _compute_historico(df)
    assert _ids(r["top_decants_total"]) == ["1"]
    assert _ids(r["top_completos_total"]) == ["3", "2"]


def test_empty_historico_incluye_claves_nuevas():
    e = _empty_historico()
    assert e["top_decants_total"] == []
    assert e["top_completos_total"] == []
