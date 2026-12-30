# CLAUDE.md — Perfuteca Backend

FastAPI + Google Sheets (`gspread`). Frontend Flutter en `../perfuteca_flutter/`.

## Arquitectura

```
pythonProject/
├── backend/
│   ├── core/config.py              # Constantes, TZ Peru (zoneinfo), es_decant, fmt_precio
│   ├── repositories/
│   │   └── sheets_repository.py   # SheetsRepository — toda la lógica gspread
│   ├── services/
│   │   ├── venta_service.py        # filtrar_catalogo
│   │   ├── cotizacion_service.py   # descuentos, total, items_txt de cotizaciones
│   │   └── costos_service.py       # MERMA_PCT
│   └── api/
│       ├── main.py                 # FastAPI app, CORS, GZip, logging, lifespan
│       ├── dependencies.py         # Singleton repo, cachés, auth X-API-Key, cargar_o_503, df_to_json
│       ├── models.py               # Pydantic: VentaRequest, CotizacionRequest, etc.
│       └── routes/
│           ├── catalogo.py         # GET /api/v1/catalogo/* PÚBLICO; POST /invalidar y PUT /{id}/stock X-API-Key
│           ├── ventas.py           # GET/POST/PUT /api/v1/ventas/* — X-API-Key
│           ├── cotizaciones.py     # GET/POST/PUT /api/v1/cotizaciones/* — X-API-Key
│           └── estadisticas.py     # GET /api/v1/estadisticas/* — X-API-Key
├── imagenes/                        # Fotos de perfumes por marca
├── render.yaml                      # Config deploy Render
├── DEPLOY_RENDER.md                 # Pasos de deploy con troubleshooting
└── requirements.txt
```

## Regla fundamental

`backend/` Python puro — todo importable desde FastAPI. La lógica gspread vive solo en `SheetsRepository`; el caching solo en `dependencies.py`.

## Google Sheets

Spreadsheet: **"PERFUMES PYTHON"**

| Hoja | Propósito |
|---|---|
| `Catalogo` | `Marca`, `Nombre`, `ID_Perfume`, `Precio_2ml`, `Precio_5ml`, `Precio_10ml`, `Stock_ml` |
| `Ventas_Pendientes` | `ID_Compra`, `Fecha`, `Comprador`, `Celular`, `ID_Perfume`, `Ml_Vendido`, `Precio_Cobrado`, `Metodo_Pago`, `Tipo_Envio`, `Direccion`, `Distrito`, `Estado`, `alias`, `Agradecido`, `Shalom_Orden`, `Shalom_Codigo`, `Shalom_Clave` (O-Q, texto; una venta nueva las deja vacías), `Fecha_Entregado` (R, texto `yyyy-mm-dd` Lima, se escribe al marcar Entregado; `fetch_sales` la normaliza, vacía = "") |
| `Cotizaciones` | `ID_Cotizacion`, `Fecha`, `Celular`, `Items`, `Total`, `Estado`, `alias` |
| `Precios_Completos` | `ID_Perfume`, `Ml`, `Precio` (frascos completos; filas sin `ID_Perfume` se descartan) |

Decants = ml en `ML_OPCIONES` (2/5/10, ver `es_decant`): descuentan `Stock_ml`. Completos (cualquier otro ml) no tocan stock.

## Auth API

Endpoints protegidos requieren header `X-API-Key: <valor>`.
Catálogo es público para lectura (GET, sin key); escritura (`POST /invalidar`,
`PUT /{id}/stock`) requiere key igual que ventas/cotizaciones/estadísticas.

## Variables de entorno

- `GCP_SERVICE_ACCOUNT` — JSON completo de credenciales Google
- `API_KEY` — clave para endpoints protegidos
- `CORS_ORIGINS` — default `*`

## Deploy Render

```
Start Command: uvicorn backend.api.main:app --host 0.0.0.0 --port $PORT --workers 1
```

## Constantes clave (`backend/core/config.py`)

```python
METODOS_PAGO         = ["Yape", "Plin", "Transferencia", "Tarjeta"]
TIPOS_ENVIO          = ["Shalom", "Motorizado"]
ML_OPCIONES          = [2, 5, 10]
ML_BASE_DISPENSACION = {2: 2.2, 5: 5.1}    # ml reales dispensados pre-merma
STOCK_CRITICO        = 10   # ml — badge rojo
STOCK_BAJO           = 20   # ml — badge amarillo
TZ_PERU = ZoneInfo("America/Lima")
```

## Estado de campos

- `Estado` ventas: `"Pendiente"` | `"Entregado"` | `"Anulado"` (anulados se filtran al cargar)
- `Agradecido` ventas: `""` (histórico) | `"Pendiente"` (al marcar Entregado) | `"Enviado"` | `"Omitido"` — no afecta Estado ni stats
- `Estado` cotizaciones: `"Enviado"` | `"Confirmado"` | `"Anulado"` | `"Aceptada"` | `"Vencida"` (automático: Enviado/Confirmado con más de `DIAS_VENCIMIENTO_COT`=14 días, misma ventana que muestra Flutter; no se puede convertir en venta)
- IDs compra: `V001`, `V002`...  — IDs cotización: `C001`, `C002`...

## Endpoints completos

| Método | Ruta | Auth | Descripción |
|---|---|---|---|
| GET | `/health` | NO | Health check con versión y timestamp |
| GET | `/api/v1/config` | NO | Opciones app: ml_opciones, metodos_pago, tipos_envio, stock |
| GET | `/api/v1/catalogo/` | NO | Catálogo paginado con image_url |
| GET | `/api/v1/catalogo/marcas` | NO | Lista de marcas únicas |
| GET | `/api/v1/catalogo/buscar` | NO | Buscar por texto/marca |
| GET | `/api/v1/catalogo/{id}` | NO | Detalle de un perfume |
| PUT | `/api/v1/catalogo/{id}/stock` | X-API-Key | Ajustar Stock_ml (ml_delta +agrega/-quita, clamp a 0) |
| GET | `/api/v1/ventas/` | X-API-Key | Lista ventas paginada (limit/offset/estado/fecha YYYY-MM-DD) |
| GET | `/api/v1/ventas/pendientes` | X-API-Key | Solo ventas con Estado=Pendiente |
| GET | `/api/v1/ventas/por-agradecer` | X-API-Key | Entregadas con Agradecido=Pendiente; `compras_cliente` = compras del cliente hasta ese pedido (celular por últimos 9 dígitos, sin celular = 1) |
| GET | `/api/v1/ventas/cliente/{celular}` | X-API-Key | Historial + datos cliente para autocompletar |
| POST | `/api/v1/ventas/` | X-API-Key | Registrar venta (invalida cache ventas + catálogo + stats) |
| PUT | `/api/v1/ventas/{id}/estado` | X-API-Key | Cambiar estado (usa fila_sheet del GET); Entregado → Agradecido=Pendiente + Fecha_Entregado=hoy (Lima); si todas las filas ya tienen ese estado no escribe nada (un reintento no reabre Agradecer) |
| PUT | `/api/v1/ventas/{id}/agradecimiento` | X-API-Key | Agradecido = Enviado/Omitido/Pendiente |
| PUT | `/api/v1/ventas/{id}/shalom` | X-API-Key | Guardar Nro. de orden, código y clave del envío Shalom en todas las filas de la orden (texto con apóstrofo) |
| PUT | `/api/v1/ventas/{id}/datos` | X-API-Key | Corregir solo `comprador` y/o `direccion` (Title Case) en todas las filas de la orden |
| GET | `/api/v1/cotizaciones/` | X-API-Key | Lista cotizaciones paginada |
| GET | `/api/v1/cotizaciones/cliente/{celular}` | X-API-Key | Cotizaciones de un cliente |
| POST | `/api/v1/cotizaciones/` | X-API-Key | Guardar cotización (invalida cache cotizaciones) |
| PUT | `/api/v1/cotizaciones/{id}` | X-API-Key | Cambiar estado cotización (Aceptada/Anulado son finales: 409 salvo mismo estado) |
| GET | `/api/v1/estadisticas/resumen` | X-API-Key | Métricas pre-agregadas (hoy, mes, semana, top perfumes) |
| GET | `/api/v1/estadisticas/clientes` | X-API-Key | Clientes agrupados con métricas, paginado |
| GET | `/api/v1/estadisticas/historico` | X-API-Key | Histórico completo por mes (top, tamaños, envíos, distritos) |
| POST | `/api/v1/catalogo/invalidar` | X-API-Key | Fuerza recarga de catálogo + completos desde Sheets |

## Cache (todo en `dependencies.py`)

- Catálogo + completos: TTL 30 min — catálogo se invalida al registrar/anular venta; `PUT /{id}/stock` **parchea** `Stock_ml` en memoria (`parchear_cache_catalogo_stock`)
- Ventas: TTL 5 min — POST invalida; PUT estado/agradecimiento/datos/shalom **parchea** el df en memoria (`parchear_cache_ventas`) en vez de releer la hoja
- Cotizaciones: TTL 5 min — invalida al POST/PUT; la primera recarga de cada día (Lima) vence las cotizaciones viejas con `update_quotes_status_batch` (1 `batch_update`, best-effort: si falla, reintenta en la próxima recarga); PUT y la conversión a venta (`POST /ventas/` con `id_cotizacion`) ubican fila + Estado actual con `repo.find_quote()` (1 `batch_get` de columnas ID y Estado, fresco; 503 si no se puede leer)
- Getters/invalidadores comparten `_leer_o_cargar` / `_vaciar` (un lock por caché).
- `get_image_url` memoizado (`lru_cache`); `construir_image_index` limpia esa caché.
- Stats (`cache_resumen`, `cache_clientes`, `cache_historico`): `CacheDerivado`, TTL 5 min, se invalidan juntos con `invalidar_derivados_ventas()` en cada cambio de ventas que afecte métricas. Calculan fuera del lock con contador de generación: un resultado calculado antes de una invalidación no se guarda.
- Precalentado: hilo daemon de `main.py` (`_bucle_precalentado`, cada 240 s < TTL) llama `precalentar_estadisticas` → `refrescar_cache_ventas` (lee Sheets fuera del lock; no guarda si `_gen_ventas` cambió por invalidar/parchear durante la lectura) + `CacheDerivado.refrescar` de resumen/clientes/histórico. Con caché vencida /historico tardaba ~4 s en Render; caliente ~0.25 s. El df se pide dentro de cada cálculo, no antes (si no, una venta entre medio dejaría stats sin ella). No corre en pytest (sin `TestClient`/lifespan).
- Venta válida para métricas: `Estado` en `("Entregado", "Pendiente")` (`ESTADOS_VALIDOS` en `estadisticas.py`).
- Campos `ml` / `total_ml` de resumen e histórico cuentan **solo decants** (`_ml`); soles y pedidos sí incluyen completos. `total_ml` de cada perfume en los tops no cambia.

## Escrituras a Sheets

- Appends (venta, cotización) van por `_append_rows_verificado`: ante error ambiguo relee la columna de IDs y solo reintenta si el ID no quedó escrito. Nunca reintentar un append a ciegas.
- Stock: toda escritura de `Stock_ml` bajo `stock_lock`, con `fetch_catalog(enrich=False)` fresco (no el caché).
- Todo PUT de ventas (estado, agradecimiento, datos) verifica con `_filas_de_la_venta` (1 `batch_get` fresco) que cada `fila_sheet` tenga el `ID_Compra` de la venta: 409 si no, 503 si no se puede leer.
- `save_quote` calcula ID + append bajo `SheetsRepository._quote_lock` (las ventas ya van bajo `stock_lock`).
- Anular: si falla la reposición de stock, la respuesta trae `warning` (la anulación sí quedó).
- Errores 500/503 al cliente sin `str(e)` (`error_interno`, `cargar_o_503`); el detalle va al log. No cambiar los textos de los 409: Flutter busca "aceptada" en el de conversión de cotizaciones.

## Stack

FastAPI + uvicorn · gspread + google-auth · pandas · zoneinfo (`America/Lima`) · tenacity · cachetools · pytest
