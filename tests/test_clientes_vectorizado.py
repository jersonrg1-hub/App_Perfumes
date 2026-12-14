"""
_compute_clientes (agregado con groupby) debe dar exactamente lo mismo que
la versión anterior, que recorría cliente por cliente con pandas y en Render
tardaba segundos. _referencia es esa versión, copiada tal cual.
"""
import random
from typing import List

import pandas as pd
import pytest

from backend.api.routes.estadisticas import _compute_clientes, _ventas_validas


def _referencia(df: pd.DataFrame) -> List[dict]:
    if df.empty:
        return []

    no_anuladas = _ventas_validas(df)
    # Pre-agrupar no_anuladas por celular una sola vez — evita O(n_clientes × n_ventas)
    ent_por_cel = {cel: g for cel, g in no_anuladas.groupby("Celular")} if not no_anuladas.empty else {}

    clientes = []
    for celular, group in df.groupby("Celular"):
        if not celular:
            continue

        ent = ent_por_cel.get(celular, pd.DataFrame())
        fechas = group["Fecha"].dropna().sort_values().tolist()
        ultimo = group.iloc[-1]

        direccion = ""
        non_empty_dir = group[group["Direccion"].notna() & (group["Direccion"].str.strip() != "")]
        if not non_empty_dir.empty:
            direccion = str(non_empty_dir.iloc[-1]["Direccion"])

        distrito = ""
        if "Distrito" in group.columns:
            non_empty_dis = group[group["Distrito"].notna() & (group["Distrito"].astype(str).str.strip() != "")]
            if not non_empty_dis.empty:
                distrito = str(non_empty_dis.iloc[-1]["Distrito"])

        clientes.append({
            "celular":        str(celular),
            "nombre":         str(ultimo["Comprador"]) if "Comprador" in group.columns else str(celular),
            "direccion":      direccion,
            "distrito":       distrito,
            "total_compras":  int(ent["ID_Compra"].nunique()) if not ent.empty and "ID_Compra" in ent.columns else 0,
            "total_items":    len(ent),
            "total_gastado":  float(ent["Precio_Cobrado"].sum()) if not ent.empty and "Precio_Cobrado" in ent.columns else 0.0,
            "primera_compra": str(fechas[0]) if fechas else None,
            "ultima_compra":  str(fechas[-1]) if fechas else None,
        })

    clientes.sort(key=lambda c: c["total_gastado"], reverse=True)
    return clientes


ESTADOS = ["Entregado", "Entregado", "Entregado", "Pendiente", "Anulado", ""]


def _df(semilla: int, n: int = 400) -> pd.DataFrame:
    rnd = random.Random(semilla)
    cels = [f"9{rnd.randint(10000000, 99999999)}" for _ in range(60)] + [""]
    filas = []
    for i in range(n):
        filas.append({
            "ID_Compra": f"V{i // rnd.randint(1, 3)}",
            "Celular": rnd.choice(cels),
            "Comprador": rnd.choice(["Ana Perez", "Rosa Quispe", "Luz", None]),
            "Direccion": rnd.choice(["Av Lima 123", "", "  ", None, "Tarapoto Jr 1"]),
            "Distrito": rnd.choice(["Lima", "", None, "Ate"]),
            "Fecha": rnd.choice([pd.Timestamp(2026, rnd.randint(1, 12), rnd.randint(1, 28)), pd.NaT]),
            "Precio_Cobrado": float(rnd.choice([0, 25.5, 40, 120])),
            "Estado": rnd.choice(ESTADOS),
        })
    return pd.DataFrame(filas)


@pytest.mark.parametrize("semilla", range(25))
def test_igual_que_la_version_anterior(semilla):
    df = _df(semilla)
    assert _compute_clientes(df) == _referencia(df)


def test_cliente_solo_con_anuladas_y_sin_fechas():
    df = pd.DataFrame([
        {"ID_Compra": "V1", "Celular": "900000001", "Comprador": "Ana", "Direccion": "",
         "Distrito": "", "Fecha": pd.NaT, "Precio_Cobrado": 10.0, "Estado": "Anulado"},
    ])
    assert _compute_clientes(df) == _referencia(df)
    c = _compute_clientes(df)[0]
    assert (c["total_compras"], c["total_gastado"], c["primera_compra"]) == (0, 0.0, None)


def test_sin_columna_distrito_ni_celulares():
    df = _df(3).drop(columns=["Distrito"])
    assert _compute_clientes(df) == _referencia(df)
    assert _compute_clientes(df.assign(Celular="")) == []
    assert _compute_clientes(df.iloc[0:0]) == []
