"""
backend/core/config.py — Constantes y configuración global de la aplicación.

Solo valores de configuración y helpers puros, sin I/O.
"""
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

COLUMNAS_VENTAS: list[str] = [
    "ID_Compra", "Fecha", "Comprador", "Celular",
    "ID_Perfume", "Ml_Vendido", "Precio_Cobrado",
    "Metodo_Pago", "Tipo_Envio", "Direccion", "Distrito", "Estado",
    "alias", "Agradecido",
    "Shalom_Orden", "Shalom_Codigo", "Shalom_Clave",
    "Fecha_Entregado",
]

# Posición 1-indexed de la columna "Estado" en COLUMNAS_VENTAS (para batch_update)
COL_ESTADO_NUM: int = COLUMNAS_VENTAS.index("Estado") + 1

# Posición 1-indexed de "Agradecido" (col N): "" | Pendiente | Enviado | Omitido.
# Se pone en "Pendiente" al marcar Entregado; Estado nunca cambia por esto.
COL_AGRADECIDO_NUM: int = COLUMNAS_VENTAS.index("Agradecido") + 1

# Columnas editables de una venta ya registrada (PUT /ventas/{id}/datos).
COL_COMPRADOR_NUM: int = COLUMNAS_VENTAS.index("Comprador") + 1
COL_DIRECCION_NUM: int = COLUMNAS_VENTAS.index("Direccion") + 1

# Datos del envío Shalom (cols O-Q, PUT /ventas/{id}/shalom): Nro. de orden y
# código salen del comprobante; la clave la pone la usuaria. Siempre texto.
COL_SHALOM_ORDEN_NUM: int = COLUMNAS_VENTAS.index("Shalom_Orden") + 1
COL_SHALOM_CODIGO_NUM: int = COLUMNAS_VENTAS.index("Shalom_Codigo") + 1
COL_SHALOM_CLAVE_NUM: int = COLUMNAS_VENTAS.index("Shalom_Clave") + 1

# Día (Lima, yyyy-mm-dd, texto) en que se marcó Entregado (col R): la app
# decide desde qué día se puede agradecer un envío por motorizado.
COL_FECHA_ENTREGADO_NUM: int = COLUMNAS_VENTAS.index("Fecha_Entregado") + 1

COLUMNAS_COTIZACIONES: list[str] = [
    "ID_Cotizacion", "Fecha", "Celular", "Items", "Total", "Estado", "alias",
]

# Posición 1-indexed de la columna "Estado" en COLUMNAS_COTIZACIONES
COL_ESTADO_COT: int = COLUMNAS_COTIZACIONES.index("Estado") + 1

# Cotizaciones sin respuesta (Enviado/Confirmado) con más de N días pasan a
# 'Vencida'. Coincide con la ventana de la app (Flutter muestra hoy-14 en
# adelante): una cotización vence justo cuando deja de verse en la app.
DIAS_VENCIMIENTO_COT: int = 14
ESTADO_COT_VENCIDA: str = "Vencida"
ESTADOS_COT_PENDIENTES: tuple[str, ...] = ("enviado", "confirmado")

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

def fmt_precio(valor) -> str:
    """Formatea un valor numérico como precio con 2 decimales."""
    try:
        return f"{float(valor):.2f}"
    except Exception:
        return str(valor)
