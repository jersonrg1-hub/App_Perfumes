"""
backend/api/models.py — Modelos Pydantic para la API REST.

Separación clara:
  REQUEST models  → validan lo que Flutter/cliente envía al servidor
  RESPONSE models → tipan lo que el servidor devuelve a Flutter

Convención de nombres en responses:
  snake_case en todos los campos — estándar Dart/Flutter.
  Los TypedDicts de schemas.py fueron reemplazados por estos modelos Pydantic.

Modelo de paginación:
  Todos los endpoints de lista devuelven Paginated[T] con metadata.
  Flutter puede implementar infinite scroll con has_more + offset.
"""
import re
from datetime import date
from typing import Annotated, Generic, Optional, TypeVar
from pydantic import BaseModel, Field, field_validator, model_validator

T = TypeVar("T")

# Fila 1 es el header de la hoja — escribir ahí pisaría "Estado"/"Agradecido".
FilaSheet = Annotated[int, Field(ge=2)]


# ── Paginación genérica ───────────────────────────────────────────────────────

class Paginated(BaseModel, Generic[T]):
    """
    Respuesta paginada estándar para todos los endpoints de lista.

    Flutter usa:
      - items     → lista de objetos a renderizar
      - total     → total de registros (para "X perfumes encontrados")
      - has_more  → si hay más páginas (para infinite scroll)
      - offset    → posición actual (para la siguiente llamada: offset += limit)
    """
    items: list[T]
    total: int
    limit: int
    offset: int
    has_more: bool


# ── Catálogo — Responses ──────────────────────────────────────────────────────

class CompletoPrecio(BaseModel):
    """Un tamaño de frasco completo disponible para un perfume, con su precio."""
    ml: int
    precio: float


class PerfumeResponse(BaseModel):
    """
    Perfume serializado para Flutter.
    Todos los campos en snake_case — Dart json_serializable los mapea directamente.
    image_url: URL relativa servida por FastAPI StaticFiles (/imagenes/...).
               None si no hay imagen disponible para ese perfume.
    """
    id_perfume: str
    marca: str
    nombre: str
    precio_2ml: Optional[float] = None
    precio_5ml: Optional[float] = None
    precio_10ml: Optional[float] = None
    stock_ml: Optional[float] = None
    notas: Optional[str] = None
    perfil_olfativo: Optional[str] = None
    image_url: Optional[str] = None
    ocasion: Optional[str] = None
    estacion: Optional[str] = None
    hora: Optional[str] = None
    palabra_clave: Optional[str] = None
    completos: list[CompletoPrecio] = []


# ── Ventas — Responses ────────────────────────────────────────────────────────

class VentaResponse(BaseModel):
    """
    Venta individual para Flutter.
    fila_sheet es un detalle interno de Google Sheets — Flutter lo guarda
    y lo envía en PUT /{id}/estado para actualizar el estado.
    En una futura migración a PostgreSQL este campo desaparece.
    """
    id_compra: str
    fecha: Optional[str] = None
    comprador: str
    celular: str
    id_perfume: str
    ml_vendido: Optional[int] = None
    precio_cobrado: Optional[float] = None
    metodo_pago: Optional[str] = None
    tipo_envio: Optional[str] = None
    direccion: Optional[str] = None
    distrito: Optional[str] = None
    estado: Optional[str] = None
    fila_sheet: Optional[int] = None
    alias: Optional[str] = None
    agradecido: Optional[str] = None
    shalom_orden: Optional[str] = None
    shalom_codigo: Optional[str] = None
    shalom_clave: Optional[str] = None
    fecha_entregado: Optional[str] = None  # yyyy-mm-dd o "" (antes de la columna)
    compras_cliente: Optional[int] = None  # solo en GET /por-agradecer

    @field_validator(
        "id_compra", "celular", "id_perfume", "comprador",
        "shalom_orden", "shalom_codigo", "shalom_clave", "fecha_entregado",
        mode="before",
    )
    @classmethod
    def _coerce_str(cls, v):
        """Sheets puede devolver columnas numéricas (ej. ID_Perfume=39) como int, no str."""
        return str(v) if v is not None else v


class ClientePrevioResponse(BaseModel):
    """
    Datos del último pedido de un cliente, para autocompletar el checkout en Flutter.
    Flutter llama a GET /ventas/cliente/{celular} y pre-rellena el formulario.
    """
    comprador: str
    direccion: str
    distrito: str = ''
    tipo_envio: str
    metodo_pago: str
    total_compras: int
    alias: Optional[str] = None


# ── Cotizaciones — Responses ──────────────────────────────────────────────────

class CotizacionResponse(BaseModel):
    """Cotización individual para Flutter."""
    id_cotizacion: str
    fecha: Optional[str] = None
    celular: str
    items: Optional[str] = None
    total: Optional[float] = None
    estado: Optional[str] = None
    fila_sheet: Optional[int] = None
    alias: Optional[str] = None


# ── Config de la app ──────────────────────────────────────────────────────────

class AppConfig(BaseModel):
    """
    Configuración de la app para Flutter.
    Flutter llama a GET /api/v1/config al arrancar para poblar dropdowns
    sin hardcodear opciones en el cliente.
    """
    ml_opciones: list[int]
    metodos_pago: list[str]
    tipos_envio: list[str]
    stock_critico_ml: int
    stock_bajo_ml: int
    version: str


# ── Catálogo — Requests ───────────────────────────────────────────────────────

class AjusteStockRequest(BaseModel):
    """Body de PUT /catalogo/{id_perfume}/stock. Positivo agrega, negativo quita."""
    ml_delta: float = Field(..., description="ml a sumar (+) o restar (-) del stock actual")

    @field_validator("ml_delta")
    @classmethod
    def _no_cero(cls, v):
        if v == 0:
            raise ValueError("ml_delta no puede ser 0")
        return v


class AjusteStockResponse(BaseModel):
    id_perfume: str
    stock_ml_nuevo: float


# ── Ventas — Requests ─────────────────────────────────────────────────────────

class ItemCestaAPI(BaseModel):
    """Item de cesta de compra. item.model_dump() se pasa directo a register_complete_sale()."""
    perfume: str
    marca: str
    id_perfume: str
    ml: int = Field(
        ..., gt=0, le=300,
        description="Tamaño en ml: 2/5/10 (decant) o tamaño libre de completo (ej. 50, 100)",
    )
    precio: float = Field(..., ge=0)
    metodo: str = Field(..., description="Yape | Plin | Transferencia | Tarjeta")
    con_descuento: bool = Field(
        False, description="Si aplica, el back recalcula 'precio' con el descuento de cotización"
    )


class VentaRequest(BaseModel):
    """Body de POST /ventas/. body.model_dump(exclude={'items'}) va directo a register_complete_sale()."""
    comprador: str = Field(..., min_length=1)
    celular: str = Field(
        ..., min_length=9, max_length=9, pattern=r"^\d{9}$",
        description="9 dígitos sin código de país (ej: 987654321)",
    )
    direccion: str = Field(..., min_length=1)
    distrito: Optional[str] = None
    tipo_envio: str = Field(..., description="Shalom | Motorizado")
    fecha: str = Field(..., pattern=r"^\d{4}-\d{2}-\d{2}$", description="Fecha ISO: YYYY-MM-DD")
    items: list[ItemCestaAPI] = Field(..., min_length=1)
    alias: Optional[str] = None

    @field_validator("fecha")
    @classmethod
    def _fecha_iso(cls, v: str) -> str:
        # Se mantiene str (va tal cual a la fila de Sheets), pero solo si es
        # una fecha real YYYY-MM-DD — basura acá rompía el parseo de Fecha
        # en stats/histórico sin aviso.
        # pattern ya exige la forma; esto rechaza fechas imposibles (2026-13-01).
        date.fromisoformat(v)
        return v

    id_cotizacion: Optional[str] = Field(
        None, description="Si la venta proviene de convertir una cotización, "
        "su ID — el back rechaza duplicados si esa cotización ya está 'Aceptada'"
    )


class VentaRegistrada(BaseModel):
    """Response de POST /ventas/."""
    id_compra: str
    warning: Optional[str] = None


class EstadoVentaUpdate(BaseModel):
    """Body para PUT /ventas/{id}/estado."""
    nuevo_estado: str = Field(..., description="Pendiente | Entregado | Anulado")
    filas_sheet: list[FilaSheet] = Field(
        ..., min_length=1, description="Filas fila_sheet de todos los items de la orden"
    )


class AgradecimientoUpdate(BaseModel):
    """Body para PUT /ventas/{id}/agradecimiento."""
    valor: str = Field(..., description="Enviado | Omitido | Pendiente (deshacer)")
    filas_sheet: list[FilaSheet] = Field(
        ..., min_length=1, description="Filas fila_sheet de todos los items de la orden"
    )


class EdicionVentaUpdate(BaseModel):
    """Body para PUT /ventas/{id}/datos. Solo nombre y dirección son
    corregibles; al menos uno de los dos. Se guardan en Title Case, igual
    que al registrar la venta."""
    comprador: Optional[str] = None
    direccion: Optional[str] = None
    filas_sheet: list[FilaSheet] = Field(
        ..., min_length=1, description="Filas fila_sheet de todos los items de la orden"
    )

    @field_validator("comprador", "direccion")
    @classmethod
    def _no_vacio(cls, v):
        if v is None:
            return v
        v = v.strip()
        if not v:
            raise ValueError("no puede estar vacío")
        return v.title()

    @model_validator(mode="after")
    def _algo_que_cambiar(self):
        if self.comprador is None and self.direccion is None:
            raise ValueError("Debe enviar comprador o direccion")
        return self


class ShalomEnvioUpdate(BaseModel):
    """Body para PUT /ventas/{id}/shalom. Orden y código salen del
    comprobante (lectura en Flutter); la clave la escribe la usuaria."""
    orden: str = Field(..., description="Nro. de orden, solo dígitos")
    codigo: str = Field(..., description="Código del comprobante: 4 letras y/o números")
    clave: str = Field(..., description="Clave secreta para recoger el envío")
    filas_sheet: list[FilaSheet] = Field(
        ..., min_length=1, description="Filas fila_sheet de todos los items de la orden"
    )
    # None = app anterior a este aviso: no se revisa (no sabría pedir
    # "guardar igual" y vería un 409 que no entiende).
    permitir_repetida: Optional[bool] = Field(
        None, description="Guardar aunque el Nro. de orden ya esté en otra venta"
    )

    @field_validator("orden", "codigo", "clave")
    @classmethod
    def _no_vacio(cls, v: str) -> str:
        v = v.strip().upper()
        if not v:
            raise ValueError("no puede estar vacío")
        return v

    @field_validator("orden")
    @classmethod
    def _solo_digitos(cls, v: str) -> str:
        if not v.isdigit():
            raise ValueError("el Nro. de orden solo lleva números")
        return v

    @field_validator("codigo")
    @classmethod
    def _codigo_4_caracteres(cls, v: str) -> str:
        # El código del comprobante son siempre 4 letras y/o números.
        if not re.fullmatch(r"[A-Z0-9]{4}", v):
            raise ValueError("el código son 4 letras o números")
        return v

    @field_validator("clave")
    @classmethod
    def _clave_4_digitos(cls, v: str) -> str:
        # La clave de Shalom son siempre 4 números (mismo control que en Flutter).
        if not re.fullmatch(r"[0-9]{4}", v):
            raise ValueError("la clave son 4 números")
        return v


# ── Cotizaciones — Requests ───────────────────────────────────────────────────

class CotizacionRequest(BaseModel):
    """total se calcula en el backend a partir de items + con_descuento; no se recibe del cliente.
    Requiere celular o alias (al menos uno) — no ambos son obligatorios."""
    celular: Optional[str] = Field(None, min_length=9, max_length=9, pattern=r"^\d{9}$")
    items: list[ItemCestaAPI] = Field(..., min_length=1)
    alias: Optional[str] = None

    @model_validator(mode="after")
    def _requiere_celular_o_alias(self):
        if not self.celular and not (self.alias and self.alias.strip()):
            raise ValueError("Debe proporcionar celular o alias")
        return self


class CotizacionRegistrada(BaseModel):
    id_cotizacion: str


class EstadoCotizacionUpdate(BaseModel):
    """Body para PUT /cotizaciones/{id}."""
    nuevo_estado: str = Field(..., description="Enviado | Confirmado | Anulado | Aceptada")
