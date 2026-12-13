"""
backend/services/venta_service.py — Lógica pura de negocio para ventas.

Funciones puras sin I/O: reciben datos, retornan resultados.
"""
import pandas as pd


def filtrar_catalogo(
    df: pd.DataFrame,
    texto: str = "",
    marca: str | None = None,
) -> pd.DataFrame:
    """
    Filtra el catálogo por texto libre (nombre o marca) y/o marca exacta.
    Usa las columnas pre-computadas *_lower si están disponibles (más rápido).
    """
    result = df
    if marca:
        result = result[result["Marca"] == marca]
    if texto.strip():
        t = texto.strip().lower()
        if "Nombre_lower" in result.columns:
            mask = (
                result["Nombre_lower"].str.contains(t, regex=False, na=False)
                | result["Marca_lower"].str.contains(t, regex=False, na=False)
            )
        else:
            mask = (
                result["Nombre"].str.contains(t, case=False, na=False, regex=False)
                | result["Marca"].str.contains(t, case=False, na=False, regex=False)
            )
        result = result[mask]
    return result

