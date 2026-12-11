"""
backend/core/config.py — Constantes y configuración global de la aplicación.

Este módulo NO tiene dependencias de Streamlit y puede ser usado directamente
por FastAPI. Contiene solo valores de configuración y funciones helpers puras.

Fuente de verdad: todo lo que estaba en el config.py raíz ahora vive aquí.
El config.py raíz es un shim de compatibilidad que re-exporta desde aquí.
"""
import pandas as pd
from datetime import datetime
from zoneinfo import ZoneInfo

# ── Google Sheets ─────────────────────────────────────────────────────────────

SCOPES = [
    "https://www.googleapis.com/auth/spreadsheets",
    "https://www.googleapis.com/auth/drive",
]

SHEET_NAME = "PERFUMES PYTHON"
WORKSHEET_CATALOGO = "Catalogo"
WORKSHEET_VENTAS = "Ventas_Pendientes"
WORKSHEET_COTIZACIONES = "Cotizaciones"
WORKSHEET_PRECIOS_COMPLETOS = "Precios_Completos"

# ── Precios y tamaños ─────────────────────────────────────────────────────────

PRECIOS_COLUMNAS: dict[str, str] = {
    "2 ml":  "Precio_2ml",
    "5 ml":  "Precio_5ml",
    "10 ml": "Precio_10ml",
}

ML_OPCIONES: list[int] = [int(k.replace(" ml", "")) for k in PRECIOS_COLUMNAS]


def es_decant(ml_valor) -> bool:
    """
    True si ml_valor es un tamaño de decant (2/5/10). Cualquier otro valor
    (incluyendo tamaños de completo o valores no numéricos) es False —
    nunca lanza, para que un dato corrupto en Sheets no tumbe un endpoint
    que ya completó su operación principal.
    """
    try:
        return int(float(ml_valor)) in ML_OPCIONES
    except (TypeError, ValueError):
        return False

# ── Listas de opciones ────────────────────────────────────────────────────────

METODOS_PAGO: list[str] = ["Yape", "Plin", "Transferencia", "Tarjeta"]

TIPOS_ENVIO: list[str] = ["Shalom", "Motorizado"]

# ── Descuentos ────────────────────────────────────────────────────────────────

DESCUENTO_COTIZACION_PCT: float = 0.10  # 10% descuento por item en cotizaciones

# ── Columnas de hojas de cálculo ──────────────────────────────────────────────

COLUMNAS_REQUERIDAS: list[str] = ["Marca", "Nombre"] + list(PRECIOS_COLUMNAS.values())

COLUMNAS_VENTAS: list[str] = [
    "ID_Compra", "Fecha", "Comprador", "Celular",
    "ID_Perfume", "Ml_Vendido", "Precio_Cobrado",
    "Metodo_Pago", "Tipo_Envio", "Direccion", "Distrito", "Estado",
    "alias", "Agradecido",
]

# Posición 1-indexed de la columna "Estado" en COLUMNAS_VENTAS (para batch_update)
COL_ESTADO_NUM: int = COLUMNAS_VENTAS.index("Estado") + 1

# Posición 1-indexed de "Agradecido" (col N): "" | Pendiente | Enviado | Omitido.
# Se pone en "Pendiente" al marcar Entregado; Estado nunca cambia por esto.
COL_AGRADECIDO_NUM: int = COLUMNAS_VENTAS.index("Agradecido") + 1

COLUMNAS_COTIZACIONES: list[str] = [
    "ID_Cotizacion", "Fecha", "Celular", "Items", "Total", "Estado", "alias",
]

# Posición 1-indexed de la columna "Estado" en COLUMNAS_COTIZACIONES
COL_ESTADO_COT: int = COLUMNAS_COTIZACIONES.index("Estado") + 1

# ── Stock ─────────────────────────────────────────────────────────────────────

STOCK_CRITICO: int = 10   # ml — muestra badge rojo
STOCK_BAJO: int = 20      # ml — muestra badge amarillo

# ml realmente dispensados antes de aplicar merma (2ml requiere 2.2ml de frasco)
ML_BASE_DISPENSACION: dict[int, float] = {2: 2.2, 5: 5.1}

# ── Zona horaria ──────────────────────────────────────────────────────────────

TZ_PERU = ZoneInfo("America/Lima")


def hoy_peru():
    """Retorna la fecha actual en zona horaria de Lima."""
    return datetime.now(TZ_PERU).date()


# ── Formatters puros ──────────────────────────────────────────────────────────

def fmt_fecha(fecha) -> str:
    """Formatea una fecha como 'DD/MM/YYYY'. Acepta str, Timestamp o date."""
    try:
        if isinstance(fecha, str):
            fecha = pd.to_datetime(fecha, errors="coerce")
        return fecha.strftime("%d/%m/%Y")
    except Exception:
        return str(fecha)


def fmt_precio(valor) -> str:
    """Formatea un valor numérico como precio con 2 decimales."""
    try:
        return f"{float(valor):.2f}"
    except Exception:
        return str(valor)
