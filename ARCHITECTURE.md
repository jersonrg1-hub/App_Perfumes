# ARCHITECTURE.md — Perfuteca Backend

Estructura de carpetas y comportamiento de caché/escala del backend. Referenciado desde CLAUDE.md: leer solo si se toca estructura de archivos o performance. Reglas de código, endpoints y hojas de Sheets: [pythonProject/CLAUDE.md](pythonProject/CLAUDE.md).

## Árbol de carpetas

```
pythonProject/
├── backend/
│   ├── core/config.py              # Constantes, TZ Peru (zoneinfo), es_decant, fmt_precio
│   ├── repositories/
│   │   └── sheets_repository.py   # SheetsRepository — toda la lógica gspread (lecturas, appends, stock)
│   ├── services/
│   │   ├── venta_service.py        # filtrar_catalogo
│   │   ├── cotizacion_service.py   # descuentos, total e items_txt de cotizaciones
│   │   └── costos_service.py       # MERMA_PCT
│   └── api/
│       ├── main.py                 # FastAPI app, CORS, GZip, logging middleware, lifespan
│       ├── dependencies.py         # Singleton repo, todos los cachés, auth X-API-Key,
│       │                           # cargar_o_503 / error_interno, df_to_json, índice de imágenes
│       ├── models.py               # Pydantic: VentaRequest, CotizacionRequest, etc.
│       └── routes/
│           ├── catalogo.py         # /api/v1/catalogo — GET público; escritura con X-API-Key
│           ├── ventas.py           # /api/v1/ventas — X-API-Key
│           ├── cotizaciones.py     # /api/v1/cotizaciones — X-API-Key
│           └── estadisticas.py     # /api/v1/estadisticas (resumen, clientes, historico) — X-API-Key
├── tests/                           # pytest — SheetsRepository y cachés mockeados, sin red
├── imagenes/                        # Fotos de perfumes por marca, servidas en /imagenes
├── render.yaml                      # Config deploy Render (Python 3.12.4)
├── DEPLOY_RENDER.md                 # Pasos de deploy con troubleshooting
└── requirements.txt
```

Capas de una request: rutas (HTTP, validación Pydantic) → services (lógica pura) → `SheetsRepository` (red). El caché vive solo en `dependencies.py`, nunca en el repositorio.

## Caché

Todo en memoria del proceso, en `dependencies.py`:

| Caché | TTL | Se refresca |
|---|---|---|
| Catálogo + precios de completos | 30 min | Al registrar/anular venta, ajustar stock o `POST /catalogo/invalidar` |
| Ventas | 5 min | POST invalida; PUT estado/agradecimiento parchea el df en memoria sin releer la hoja |
| Cotizaciones | 5 min | Al POST/PUT; PUT y conversión a venta leen la hoja fresca para tener `fila_sheet` exacto |
| Stats: resumen, clientes, histórico | 5 min | Juntos, con `invalidar_derivados_ventas()` en cada cambio de ventas que afecte métricas |

- Los cachés de stats (`CacheDerivado`) calculan fuera del lock con un contador de generación: un resultado calculado antes de una invalidación no se guarda.
- Caché por proceso (no Redis). Con `--workers 1` queda compartido; con más workers cada proceso cachea aparte y suben las llamadas a Sheets.
- Render free tier duerme tras 15 min inactivo: el primer request después paga el arranque. El lifespan precalienta el catálogo.

## Escala

Probado con ~1.300 filas de ventas (dic 2026). Cada lectura es 1 `get_all_records()` por hoja (batch, no loop). Anular una venta de varias filas usa `get_sale_rows_batch` (1 sola llamada `batch_get`). Las agregaciones de stats recorren todo el df de ventas en pandas: siguen siendo de milisegundos a esta escala, y el caché evita recalcular en cada request.
