"""
backend/services/cotizacion_service.py — Lógica pura de descuento y total para cotizaciones.

Funciones puras sin I/O.
"""
import math
from datetime import date, timedelta

import pandas as pd

from backend.core.config import (
    DESCUENTO_COTIZACION_PCT, DIAS_VENCIMIENTO_COT, ESTADOS_COT_PENDIENTES, fmt_precio,
)


def precio_con_descuento(precio: float) -> float:
    """
    Aplica DESCUENTO_COTIZACION_PCT y redondea al décimo de sol más cercano.

    Usa redondeo half-away-from-zero (no el half-to-even de round() de
    Python) para que coincida con el redondeo de Dart en el frontend
    (`(p * 10).round() / 10.0`) — en el caso de empate exacto en .5,
    round() de Python redondea al par más cercano y Dart redondea hacia
    arriba, lo que hacía que el total confirmado en la app difiriera del
    guardado en Sheets.
    """
    valor = precio * (1 - DESCUENTO_COTIZACION_PCT) * 10
    return math.floor(valor + 0.5) / 10


def aplicar_descuentos(items: list[dict]) -> list[dict]:
    """
    Retorna una copia de items con 'precio' reemplazado por el precio con
    descuento cuando el item trae con_descuento=True.
    """
    resultado = []
    for item in items:
        item = dict(item)
        if item.get("con_descuento"):
            item["precio"] = precio_con_descuento(item["precio"])
        resultado.append(item)
    return resultado


def calcular_total_cotizacion(items: list[dict]) -> float:
    """Suma los precios (ya con descuento aplicado) de los items."""
    return round(sum(item["precio"] for item in items), 2)


def construir_items_txt(items: list[dict]) -> str:
    """
    Serializa items a texto para la columna Items de la hoja Cotizaciones.

    Embebe el ID_Perfume real de cada item como sufijo "[#ID]" para que al
    convertir la cotización en venta no haga falta reconstruir el ID
    adivinando el perfume por nombre — con catálogos grandes, nombres
    parecidos o duplicados entre marcas hacían que ese matching por texto
    eligiera el perfume equivocado y descontara stock del ítem incorrecto.
    """
    return " | ".join(
        f"{i.get('marca', '')} {i['perfume']} {i['ml']}ml S/{fmt_precio(i['precio'])} [#{i['id_perfume']}]".strip()
        for i in items
    )


def filas_a_vencer(df: pd.DataFrame, hoy: date, dias: int = DIAS_VENCIMIENTO_COT) -> list[int]:
    """
    fila_sheet de las cotizaciones aún sin respuesta (Enviado/Confirmado) con
    Fecha anterior a hoy - dias. Una de exactamente `dias` días no vence: la
    app todavía la muestra. Fechas que no se pudieron leer no vencen.
    """
    if df.empty or not {"Fecha", "Estado", "fila_sheet"} <= set(df.columns):
        return []
    limite = pd.Timestamp(hoy - timedelta(days=dias))
    fechas = pd.to_datetime(df["Fecha"], errors="coerce")
    estados = df["Estado"].astype(str).str.strip().str.lower()
    mask = estados.isin(ESTADOS_COT_PENDIENTES) & (fechas < limite)
    return [int(f) for f in df.loc[mask, "fila_sheet"]]
