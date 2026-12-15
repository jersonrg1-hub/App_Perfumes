"""
backend/api/dependencies.py — Repositorio, cache, auth y serialización para FastAPI.

Responsabilidades:
  1. SheetsRepository singleton  — una conexión a Google Sheets por proceso
  2. TTLCache                    — catálogo 30 min / ventas 5 min
  3. Credenciales con fallback   — GCP_SERVICE_ACCOUNT env var > credenciales.json local
  4. verify_api_key              — autenticación X-API-Key para endpoints sensibles
  5. df_to_json_list             — serialización segura DataFrame → JSON con snake_case

snake_case en respuestas:
  Las columnas de Google Sheets usan PascalCase (ID_Perfume, Precio_2ml...).
  Para Flutter/Dart, las respuestas usan snake_case (id_perfume, precio_2ml...).
  .lower() es suficiente: "ID_Perfume" → "id_perfume", "Precio_2ml" → "precio_2ml".
  Activar con snake=True en df_to_json_list().
"""
import hmac
import json
import logging
import math
import os
import re
import threading
import time
import unicodedata
from datetime import datetime
from functools import lru_cache
from pathlib import Path
from typing import Optional

import pandas as pd
from cachetools import TTLCache
from fastapi import HTTPException, Security
from fastapi.security import APIKeyHeader

from backend.core.config import ESTADO_COT_VENCIDA, hoy_peru
from backend.repositories.sheets_repository import SheetsRepository
from backend.services.cotizacion_service import filas_a_vencer

logger = logging.getLogger("perfuteca.api")


# ── Repositorio singleton ─────────────────────────────────────────────────────

@lru_cache(maxsize=1)
def _crear_repositorio() -> SheetsRepository:
    """
    Una sola instancia de SheetsRepository por proceso uvicorn.

    Orden de búsqueda de credenciales:
      1. GCP_SERVICE_ACCOUNT (env var) — Render / producción
      2. credenciales.json en raíz del proyecto — solo desarrollo local
    """
    creds_json = os.environ.get("GCP_SERVICE_ACCOUNT")

    if not creds_json:
        local = Path(__file__).resolve().parent.parent.parent / "credenciales.json"
        if local.exists():
            logger.warning(
                "GCP_SERVICE_ACCOUNT no configurado — "
                "usando credenciales.json local (solo desarrollo)"
            )
            creds_json = local.read_text(encoding="utf-8")
        else:
            raise RuntimeError(
                "Credenciales GCP no encontradas. "
                "Configura GCP_SERVICE_ACCOUNT en variables de entorno "
                "o coloca credenciales.json en la raíz del proyecto."
            )

    return SheetsRepository(json.loads(creds_json))


def get_repo() -> SheetsRepository:
    """Dependencia FastAPI: inyecta el repositorio singleton."""
    return _crear_repositorio()


# ── Cache TTL ─────────────────────────────────────────────────────────────────

_cache_catalogo:     TTLCache = TTLCache(maxsize=1, ttl=1800)  # 30 min
_cache_ventas:       TTLCache = TTLCache(maxsize=1, ttl=300)   # 5 min (300 s)
_cache_cotizaciones: TTLCache = TTLCache(maxsize=1, ttl=300)   # 5 min (300 s)
_cache_completos:    TTLCache = TTLCache(maxsize=1, ttl=1800)  # 30 min, igual que catalogo
# Un lock por caché: con uno global, un miss de ventas esperaba a que
# terminara la recarga de catálogo/cotizaciones (cada una ~1-2 s contra
# Sheets) — al abrir Ventas se pedían en paralelo y se servían en fila.
# Cada lock sigue serializando recarga/invalidación de SU caché, así que
# la frescura tras POST/PUT no cambia.
_lock_catalogo     = threading.Lock()
_lock_ventas       = threading.Lock()
_lock_cotizaciones = threading.Lock()
_lock_completos    = threading.Lock()
_K = "df"

# Serializa TODA escritura de Stock_ml (add_stock, update_stock_batch,
# restore_stock_batch) — las tres hacen read-then-write sobre la misma
# columna sin locking propio; un lock por sitio de llamada no alcanza.
stock_lock = threading.Lock()


def _leer_o_cargar(cache: TTLCache, lock: threading.Lock, cargar, nombre: str):
    """Valor del caché o, si expiró/está vacío, lo carga con cargar() y lo guarda.
    La carga ocurre bajo el lock de ESE caché: dos requests simultáneas con
    miss hacen un solo fetch a Sheets."""
    with lock:
        try:
            return cache[_K]
        except KeyError:
            valor = cargar()
            cache[_K] = valor
            logger.debug("Cache %s recargado desde Sheets", nombre)
            return valor


def _vaciar(cache: TTLCache, lock: threading.Lock, nombre: str) -> None:
    with lock:
        cache.clear()
    logger.debug("Cache %s invalidado", nombre)


def get_catalogo_cached(repo: SheetsRepository) -> pd.DataFrame:
    """Catálogo desde cache (TTL 30 min) o recarga desde Sheets si expiró."""
    return _leer_o_cargar(_cache_catalogo, _lock_catalogo, repo.fetch_catalog, "catalogo")


def get_ventas_cached(repo: SheetsRepository) -> pd.DataFrame:
    """Ventas desde cache (TTL 5 min) o recarga desde Sheets si expiró."""
    return _leer_o_cargar(_cache_ventas, _lock_ventas, repo.fetch_sales, "ventas")


# Último día (Lima) en que se vencieron cotizaciones con éxito. Solo se lee y
# escribe dentro de la carga del caché de cotizaciones (bajo _lock_cotizaciones).
_dia_vencimiento_cot = None


def _vencer_cotizaciones(repo: SheetsRepository, df: pd.DataFrame) -> pd.DataFrame:
    """
    A lo sumo una vez por día: Enviado/Confirmado con más de 14 días → 'Vencida',
    en la hoja (1 batch_update) y en el df recién cargado. Best-effort: si la
    escritura falla, la lectura sigue sin cambios y se reintenta en la
    próxima recarga del caché.
    """
    global _dia_vencimiento_cot
    hoy = hoy_peru()
    if _dia_vencimiento_cot == hoy:
        return df
    filas = filas_a_vencer(df, hoy)
    if filas:
        try:
            repo.update_quotes_status_batch(filas, ESTADO_COT_VENCIDA)
        except Exception as e:
            logger.warning("No se pudieron vencer %d cotizaciones: %s", len(filas), e)
            return df
        df.loc[df["fila_sheet"].isin(filas), "Estado"] = ESTADO_COT_VENCIDA
        logger.info("%d cotizaciones marcadas como %s", len(filas), ESTADO_COT_VENCIDA)
    _dia_vencimiento_cot = hoy
    return df


def get_cotizaciones_cached(repo: SheetsRepository) -> pd.DataFrame:
    """Cotizaciones desde cache (TTL 5 min) o recarga desde Sheets si expiró.
    La primera recarga de cada día vence las cotizaciones sin respuesta."""
    return _leer_o_cargar(
        _cache_cotizaciones, _lock_cotizaciones,
        lambda: _vencer_cotizaciones(repo, repo.fetch_quotes()), "cotizaciones",
    )


def get_completos_cached(repo: SheetsRepository) -> dict[str, list[dict]]:
    """
    Precios de completos agrupados por id_perfume, desde cache (TTL 30 min).
    Retorna {"5": [{"ml": 50, "precio": 340.0}, ...], ...} — perfumes sin
    completos simplemente no aparecen como clave.
    """
    def _cargar() -> dict[str, list[dict]]:
        df = repo.fetch_precios_completos()
        agrupado: dict[str, list[dict]] = {}
        for id_perf, ml, precio in zip(df["ID_Perfume"], df["Ml"], df["Precio"]):
            agrupado.setdefault(str(id_perf), []).append(
                {"ml": int(ml), "precio": float(precio)}
            )
        return agrupado

    return _leer_o_cargar(_cache_completos, _lock_completos, _cargar, "completos")


def invalidar_cache_catalogo() -> None:
    """Llamar tras cualquier operación que modifique stock del catálogo."""
    _vaciar(_cache_catalogo, _lock_catalogo, "catalogo")


def invalidar_cache_completos() -> None:
    """Llamar junto con invalidar_cache_catalogo tras editar Precios_Completos."""
    _vaciar(_cache_completos, _lock_completos, "completos")


def invalidar_cache_ventas() -> None:
    """Llamar tras registrar o actualizar una venta."""
    global _gen_ventas
    with _lock_ventas:
        _gen_ventas += 1
    _vaciar(_cache_ventas, _lock_ventas, "ventas")


# Cambia con cada invalidación o parche del caché de ventas. El refresco en
# segundo plano lee Sheets fuera del lock y solo guarda si no cambió: si la
# app escribió mientras tanto, el df leído podría no incluir esa escritura.
_gen_ventas = 0


def refrescar_cache_ventas(repo: SheetsRepository) -> bool:
    """
    Relee la hoja de ventas y reemplaza el caché (reinicia su TTL) sin hacer
    esperar a las requests: la lectura a Sheets va fuera del lock.
    True si se guardó; False si una escritura de la app lo invalidó/parchó
    durante la lectura (gana lo de la app; la próxima request recarga).
    """
    with _lock_ventas:
        gen = _gen_ventas
    df = repo.fetch_sales()
    with _lock_ventas:
        if gen != _gen_ventas:
            return False
        _cache_ventas[_K] = df
    logger.debug("Cache ventas refrescado en segundo plano")
    return True


def invalidar_cache_cotizaciones() -> None:
    """Llamar tras guardar o actualizar una cotización."""
    _vaciar(_cache_cotizaciones, _lock_cotizaciones, "cotizaciones")


def parchear_cache_catalogo_stock(id_perfume: str, stock_nuevo: float) -> None:
    """Escribe en el catálogo cacheado el Stock_ml que ya quedó en Sheets, en
    vez de invalidarlo: el GET que Flutter hace tras reponer stock sale de
    memoria en lugar de releer la hoja (~1-2 s).

    Copy-on-write, igual que parchear_cache_ventas. Si el caché no está
    cargado no hace nada; si el perfume o la columna no están, invalida.
    """
    with _lock_catalogo:
        try:
            df = _cache_catalogo[_K]
        except KeyError:
            return
        if df.empty or not {"ID_Perfume", "Stock_ml"}.issubset(df.columns):
            _cache_catalogo.clear()
            return
        mask = df["ID_Perfume"].astype(str) == str(id_perfume)
        if not mask.any():
            _cache_catalogo.clear()
            return
        nuevo = df.copy()
        nuevo.loc[mask, "Stock_ml"] = stock_nuevo
        _cache_catalogo[_K] = nuevo
    logger.debug("Cache catalogo parchado (stock %s)", id_perfume)


def parchear_cache_ventas(
    filas_sheet: list[int],
    cambios: Optional[dict[str, object]] = None,
    *,
    eliminar: bool = False,
) -> None:
    """Aplica al caché de ventas el mismo cambio ya escrito en Sheets, en vez
    de invalidarlo: la siguiente lectura (pendientes, agradecer, historial,
    stats) sale de memoria en lugar de releer la hoja entera (~1-3 s).

    Copy-on-write — un df ya entregado a otra request no cambia. `eliminar`
    quita las filas (anuladas: fetch_sales las excluye). Si el caché no está
    cargado no hace nada; si falta alguna columna, invalida (fallback seguro).
    """
    global _gen_ventas
    with _lock_ventas:
        _gen_ventas += 1
        try:
            df = _cache_ventas[_K]
        except KeyError:
            return
        if df.empty or "fila_sheet" not in df.columns:
            _cache_ventas.clear()
            return
        mask = df["fila_sheet"].isin([int(f) for f in filas_sheet])
        if eliminar:
            nuevo = df[~mask].reset_index(drop=True)
        else:
            cambios = cambios or {}
            if any(col not in df.columns for col in cambios):
                _cache_ventas.clear()
                return
            nuevo = df.copy()
            for col, valor in cambios.items():
                nuevo.loc[mask, col] = valor
        _cache_ventas[_K] = nuevo
    logger.debug("Cache ventas parchado (%d filas)", int(mask.sum()))


class CacheDerivado:
    """
    Resultado calculado a partir de las ventas (stats), con TTL e
    invalidación segura ante cálculos concurrentes.

    `obtener(calcular)` calcula FUERA del lock — una agregación lenta no
    bloquea a quien solo invalida — y guarda el resultado solo si nadie
    invalidó mientras tanto (contador de generación). Sin eso, un cálculo
    hecho con ventas viejas podía quedar servido como fresco hasta el TTL.
    """

    def __init__(self, ttl: float):
        self._ttl = ttl
        self._lock = threading.Lock()
        self._valor = None
        self._ts = 0.0
        self._gen = 0

    def obtener(self, calcular):
        with self._lock:
            if self._valor is not None and (time.monotonic() - self._ts) < self._ttl:
                return self._valor
        return self.refrescar(calcular)

    def refrescar(self, calcular):
        """Calcula y guarda aunque el valor siga vigente (precalentado en
        segundo plano), con la misma regla de generación que obtener()."""
        with self._lock:
            gen = self._gen
        valor = calcular()
        with self._lock:
            if gen == self._gen:
                self._valor = valor
                self._ts = time.monotonic()
        return valor

    def invalidar(self) -> None:
        with self._lock:
            self._valor = None
            self._ts = 0.0
            self._gen += 1

    @property
    def valor(self):
        """Valor guardado (None si vacío/invalidado) — para tests y diagnóstico."""
        with self._lock:
            return self._valor


_STATS_TTL = 300.0  # 5 min
cache_resumen   = CacheDerivado(_STATS_TTL)
cache_clientes  = CacheDerivado(_STATS_TTL)
cache_historico = CacheDerivado(_STATS_TTL)


def invalidar_derivados_ventas() -> None:
    """Llamar tras cualquier cambio en ventas que afecte métricas
    (registrar, cambiar Estado). Agradecido no afecta stats."""
    cache_resumen.invalidar()
    cache_clientes.invalidar()
    cache_historico.invalidar()
    logger.debug("Caches de estadisticas invalidados")


def cargar_o_503(cargar, repo: SheetsRepository, recurso: str):
    """
    Ejecuta cargar(repo) (get_*_cached) y traduce cualquier fallo de Sheets
    a 503. El detalle técnico va al log, no al cliente.
    """
    try:
        return cargar(repo)
    except Exception as e:
        logger.error("Error al cargar %s: %s: %s", recurso, type(e).__name__, e)
        raise HTTPException(
            status_code=503,
            detail=f"No se pudo cargar {recurso}. Intenta nuevamente.",
        )


def error_interno(mensaje: str, e: Exception) -> HTTPException:
    """500 con mensaje para el usuario; el detalle técnico solo va al log."""
    logger.error("%s: %s: %s", mensaje, type(e).__name__, e)
    return HTTPException(status_code=500, detail=mensaje)


def paginate(data: list, limit: int, offset: int) -> dict:
    """Helper de paginación estándar para todos los endpoints de lista."""
    total = len(data)
    return {
        "items":    data[offset: offset + limit],
        "total":    total,
        "limit":    limit,
        "offset":   offset,
        "has_more": (offset + limit) < total,
    }


def paginate_df(df, serializer, limit: int, offset: int) -> dict:
    """Helper de paginación para DataFrames — serializa la página antes de devolver."""
    total = len(df)
    pagina = df.iloc[offset: offset + limit]
    return {
        "items":    serializer(pagina),
        "total":    total,
        "limit":    limit,
        "offset":   offset,
        "has_more": (offset + limit) < total,
    }


# ── Índice de imágenes ────────────────────────────────────────────────────────
# Se construye una vez al arrancar leyendo el sistema de archivos.
# Mapea: "chanel/coco_noir" → "/imagenes/chanel/coco_noir.jpg"

_image_index: dict[str, str] = {}
# Stems de cada marca en orden alfabético — get_image_url los recorría
# filtrando y ordenando TODO el índice por cada perfume de cada request.
_stems_por_marca: dict[str, list[str]] = {}

_RE_PUNTUACION = re.compile(r"[.,'°]")
_RE_ESPACIOS = re.compile(r"\s+")


def construir_image_index(base_dir: Path) -> None:
    """
    Recorre imagenes/ y construye un índice normalizado.
    Clave: "{marca_normalizada}/{nombre_normalizado}"
    Valor: URL relativa servida por FastAPI StaticFiles

    Normalización: minúsculas, espacios → _, caracteres especiales eliminados.
    """
    _image_index.clear()
    _stems_por_marca.clear()
    get_image_url.cache_clear()

    if not base_dir.exists():
        logger.warning("Directorio imagenes/ no encontrado — image_url siempre null")
        return

    extensiones = {".jpg", ".jpeg", ".png", ".webp"}
    for brand_dir in sorted(base_dir.iterdir()):
        if not brand_dir.is_dir():
            continue
        for img_file in sorted(brand_dir.iterdir()):
            if img_file.suffix.lower() in extensiones:
                clave = f"{brand_dir.name}/{img_file.stem}"
                _image_index[clave] = f"/imagenes/{brand_dir.name}/{img_file.name}"

    for clave in sorted(_image_index):
        marca, stem = clave.split("/", 1)
        _stems_por_marca.setdefault(marca, []).append(stem)

    logger.info("Image index construido: %d imagenes indexadas", len(_image_index))


def _normalizar(texto: str) -> str:
    """Normaliza nombre/marca para buscar en el índice de imágenes."""
    # Quitar tildes: café→cafe, Tendré→Tendre, N°5→N5
    s = unicodedata.normalize("NFD", texto)
    s = "".join(c for c in s if unicodedata.category(c) != "Mn")
    s = s.lower()
    s = s.replace("&", " ")              # "Dolce & Gabanna" → "dolce  gabanna"
    s = _RE_PUNTUACION.sub("", s)        # quitar puntuación y símbolo °
    s = s.replace("-", " ")
    s = _RE_ESPACIOS.sub("_", s.strip())  # espacios múltiples → un solo _
    return s.strip("_")


@lru_cache(maxsize=2048)
def get_image_url(marca: str, nombre: str) -> Optional[str]:
    """
    Retorna la URL de la imagen del perfume si existe en imagenes/.
    Usa matching progresivo para cubrir nombres con sufijos o palabras extra.
    Memoizada: el índice solo cambia en construir_image_index (que limpia
    esta caché), así que el mismo perfume no se re-normaliza por request.

    Pasos:
      1. Coincidencia exacta normalizada
      2. Prefijo: el nombre empieza con el stem o viceversa (ej: "gabrielle_edp" ~ "gabrielle")
      3. Todas las palabras del stem están en las palabras del nombre
         (ej: "coral_fantasy" ~ "donna_born_in_roma_coral_fantasy")
      4. El stem es sufijo del nombre (ej: "imperatrice" ~ "linperatrice")
    """
    if not _image_index:
        return None

    marca_norm = _normalizar(marca)
    nombre_norm = _normalizar(nombre)

    # Paso 1: coincidencia exacta
    exacta = _image_index.get(f"{marca_norm}/{nombre_norm}")
    if exacta:
        return exacta

    stems = _stems_por_marca.get(marca_norm)
    if not stems:
        return None

    def _url(stem: str) -> str:
        return _image_index[f"{marca_norm}/{stem}"]

    # Paso 2: prefijo
    for stem in stems:
        if nombre_norm.startswith(stem) or stem.startswith(nombre_norm):
            return _url(stem)

    # Paso 3: todas las palabras del stem presentes en el nombre
    nombre_words = set(nombre_norm.split("_"))
    for stem in stems:
        stem_words = set(stem.split("_"))
        if stem_words and stem_words.issubset(nombre_words):
            return _url(stem)

    # Paso 4: stem es sufijo del nombre (ej: l'inperatrice → imperatrice)
    for stem in stems:
        if nombre_norm.endswith(stem):
            return _url(stem)

    return None


# ── Autenticación X-API-Key ───────────────────────────────────────────────────

_api_key_header = APIKeyHeader(name="X-API-Key", auto_error=False)


def verify_api_key(api_key: str = Security(_api_key_header)) -> None:
    """
    Protege endpoints sensibles con X-API-Key.

    - API_KEY configurada → exige el header exacto; 401 si falta o es incorrecta
    - API_KEY no configurada → permite el request con warning (solo desarrollo)

    Uso: router = APIRouter(dependencies=[Depends(verify_api_key)])
    """
    expected = os.environ.get("API_KEY", "")
    if not expected:
        logger.warning(
            "API_KEY no configurada — endpoint sin autenticacion (solo desarrollo)"
        )
        return
    if not api_key or not hmac.compare_digest(api_key, expected):
        raise HTTPException(
            status_code=401,
            detail="X-API-Key invalida o ausente",
            headers={"WWW-Authenticate": "ApiKey"},
        )


# ── Serialización de DataFrames ───────────────────────────────────────────────

def _serializar_valor(v):
    """Convierte un valor pandas a tipo nativo JSON-serializable."""
    if v is None or v is pd.NaT:
        return None
    if isinstance(v, pd.Timestamp):
        return v.isoformat()
    if isinstance(v, datetime):
        return v.isoformat()
    if isinstance(v, float) and math.isnan(v):
        return None
    if isinstance(v, frozenset):
        return sorted(v)
    return v


def df_to_json_list(
    df: pd.DataFrame,
    cols: Optional[list] = None,
    snake: bool = False,
) -> list[dict]:
    """
    DataFrame → lista de dicts JSON-serializable.

    cols:  columnas a incluir (None = todas). Las inexistentes se ignoran.
    snake: True → convierte claves a snake_case para Flutter.
           "ID_Perfume" → "id_perfume",  "Precio_2ml" → "precio_2ml"
           Implementación: str.lower() es suficiente para las columnas de este proyecto.
    """
    if cols is not None:
        df = df[[c for c in cols if c in df.columns]]
    # Claves de salida calculadas una vez por columna, no por celda; una sola
    # pasada sobre los registros (antes: una para valores y otra para claves).
    claves = [(c, c.lower() if snake else c) for c in df.columns]
    return [
        {salida: _serializar_valor(row[col]) for col, salida in claves}
        for row in df.to_dict("records")
    ]
