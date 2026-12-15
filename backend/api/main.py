"""
backend/api/main.py — Aplicación FastAPI (único cliente: app Flutter).

Capas de la request:
  Middleware (logging + timing)
    → Route Handler  (HTTP, validación)
      → Service      (lógica de negocio, pura Python)
        → Repository (Google Sheets)

Endpoints de sistema definidos aquí:
  GET /api/v1/config   — opciones de la app (ml, métodos de pago, envíos, umbrales de stock)
  GET /health          — estado con versión y timestamp (diagnóstico de cold starts)
  /imagenes/*          — fotos de perfumes como archivos estáticos

Ejecución local:
  uvicorn backend.api.main:app --reload

Deploy Render:
  uvicorn backend.api.main:app --host 0.0.0.0 --port $PORT --workers 1
"""
import logging
import os
import threading
import time
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles

from backend.api.routes import catalogo, ventas, cotizaciones, estadisticas
from backend.core.config import ML_OPCIONES, METODOS_PAGO, TIPOS_ENVIO, STOCK_CRITICO, STOCK_BAJO

# ── Logging ───────────────────────────────────────────────────────────────────
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
logger = logging.getLogger("perfuteca.api")

VERSION = "0.3.0"


# ── Lifespan ──────────────────────────────────────────────────────────────────
@asynccontextmanager
async def lifespan(app: FastAPI):
    """
    Startup:
    1. Construye el índice de imágenes (lectura de sistema de archivos, una sola vez)
    2. Inicializa SheetsRepository — falla rápido si GCP_SERVICE_ACCOUNT falta
    3. Precalienta cache de catálogo — evita que el primer usuario tras un
       cold start / redeploy pague el fetch a Sheets
    4. Advierte si API_KEY no está configurada
    """
    from backend.api.dependencies import get_repo, get_catalogo_cached, construir_image_index

    # Índice de imágenes
    imagenes_dir = Path("imagenes")
    construir_image_index(imagenes_dir)

    # Repositorio Google Sheets
    try:
        repo = get_repo()
        logger.info("[OK] Repositorio Google Sheets listo")
        try:
            get_catalogo_cached(repo)
            logger.info("[OK] Cache de catalogo precalentado")
        except Exception as e:
            # Best-effort: si Sheets no responde en el arranque, el primer
            # GET real reintenta — no debe tumbar el proceso.
            logger.warning("[WARN] No se pudo precalentar cache de catalogo: %s", e)
    except RuntimeError as e:
        logger.error("[ERROR] Configuracion incompleta: %s", e)

    # Estadísticas siempre calientes (ver precalentar_estadisticas)
    detener = threading.Event()
    threading.Thread(
        target=_bucle_precalentado, args=(detener,),
        name="precalentar-estadisticas", daemon=True,
    ).start()

    # Autenticación
    if not os.environ.get("API_KEY"):
        logger.warning("[WARN] API_KEY no configurada — endpoints sensibles sin autenticacion")
    else:
        logger.info("[OK] Autenticacion X-API-Key activa")

    yield
    detener.set()
    logger.info("API detenida")


# Menor que el TTL de ventas/stats (300 s): el refresco llega antes de que
# venza y ninguna request paga la lectura a Sheets (~4 s medidos en Render).
_INTERVALO_PRECALENTADO_S = 240


def _bucle_precalentado(detener: threading.Event) -> None:
    """Hilo daemon: precalienta al arrancar y luego cada 4 min. Best-effort —
    un fallo de Sheets solo se loguea y se reintenta en la próxima vuelta
    (las requests siguen cargando por su cuenta como antes)."""
    from backend.api.dependencies import get_repo
    from backend.api.routes.estadisticas import precalentar_estadisticas

    while not detener.is_set():
        try:
            t0 = time.perf_counter()
            precalentar_estadisticas(get_repo())
            logger.info("[OK] Estadisticas precalentadas en %.2fs", time.perf_counter() - t0)
        except Exception as e:
            logger.warning("[WARN] Precalentado de estadisticas fallo: %s: %s",
                           type(e).__name__, e)
        detener.wait(_INTERVALO_PRECALENTADO_S)


# ── App ───────────────────────────────────────────────────────────────────────
app = FastAPI(
    title="Perfuteca API",
    description=(
        "API REST para gestión de perfumería. "
        "Backend para Flutter — reutiliza services/ y repositories/."
    ),
    version=VERSION,
    docs_url="/docs",
    redoc_url="/redoc",
    lifespan=lifespan,
)


# ── Static files: imágenes de perfumes ───────────────────────────────────────
# Flutter puede mostrar imágenes con: Image.network("$baseUrl/imagenes/chanel/coco_noir.jpg")
# Solo se monta si el directorio existe (en local siempre; en Render también, está en el repo).
if Path("imagenes").exists():
    app.mount("/imagenes", StaticFiles(directory="imagenes"), name="imagenes")
    logger.info("Static files montados en /imagenes")


# ── Middleware: logging ───────────────────────────────────────────────────────
@app.middleware("http")
async def log_requests(request: Request, call_next):
    """Registra método, ruta, status y tiempo de cada request."""
    start = time.perf_counter()
    response = await call_next(request)
    ms = (time.perf_counter() - start) * 1000
    logger.info(
        "%s %s -> %d (%.0fms)",
        request.method, request.url.path, response.status_code, ms,
    )
    return response


# ── Handler de errores no capturados ─────────────────────────────────────────
@app.exception_handler(Exception)
async def global_exception_handler(request: Request, exc: Exception):
    logger.error(
        "Error no capturado: %s %s — %s",
        request.method, request.url.path, exc,
        exc_info=True,
    )
    return JSONResponse(
        status_code=500,
        content={"detail": "Error interno del servidor. Intente nuevamente."},
    )


# ── CORS ──────────────────────────────────────────────────────────────────────
_origins = [o.strip() for o in os.environ.get("CORS_ORIGINS", "*").split(",")]
app.add_middleware(
    CORSMiddleware,
    allow_origins=_origins,
    # Auth va en header X-API-Key, no en cookies: sin credenciales, y "*"
    # en origins es válido según la spec CORS.
    allow_credentials=False,
    allow_methods=["GET", "POST", "PUT", "DELETE"],
    allow_headers=["*"],
)
app.add_middleware(GZipMiddleware, minimum_size=500)


# ── Routers ───────────────────────────────────────────────────────────────────
app.include_router(catalogo.router,      prefix="/api/v1/catalogo",      tags=["Catalogo"])
app.include_router(ventas.router,        prefix="/api/v1/ventas",        tags=["Ventas"])
app.include_router(cotizaciones.router,  prefix="/api/v1/cotizaciones",  tags=["Cotizaciones"])
app.include_router(estadisticas.router,  prefix="/api/v1/estadisticas",  tags=["Estadísticas"])


# ── Endpoints del sistema ─────────────────────────────────────────────────────

@app.get("/health", tags=["Sistema"])
def health():
    """
    Health check para Render y Flutter.

    Flutter puede llamar este endpoint al arrancar para:
    - Verificar conectividad con el backend
    - Detectar cold starts (si tarda >5 seg, el servicio estaba dormido)
    - Mostrar versión de la API en la pantalla de configuración
    """
    return {
        "status": "ok",
        "version": VERSION,
        "timestamp": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
    }


@app.get("/api/v1/config", tags=["Sistema"])
def get_config():
    """
    Configuración de la app para Flutter.

    Flutter llama este endpoint al arrancar para poblar dropdowns
    sin hardcodear opciones en el cliente.
    Si el backend actualiza las opciones, Flutter las recibe automáticamente.

    Ejemplo de uso en Flutter:
      final config = await api.getConfig();
      // Dropdown de métodos de pago:
      DropdownButton(items: config.metodosPago.map(...).toList())
    """
    return {
        "ml_opciones": ML_OPCIONES,
        "metodos_pago": METODOS_PAGO,
        "tipos_envio": TIPOS_ENVIO,
        "stock_critico_ml": STOCK_CRITICO,
        "stock_bajo_ml": STOCK_BAJO,
        "version": VERSION,
    }
