# Agradecimiento post-entrega — Diseño

**Fecha:** 2026-12-11
**Rama:** `feature/agradecimiento-entrega`

## Objetivo

Cuando una venta se marca como entregada desde Pendientes, debe aparecer en una nueva pestaña **Agradecer**, desde donde se envía por WhatsApp Business un mensaje de agradecimiento prediseñado al cliente. El mensaje usa singular/plural según la cantidad de decants de la orden.

## Restricción clave

Las estadísticas e ingresos cuentan `Estado = "Entregado"`. **No se agrega un estado nuevo**: la venta sigue `Entregado` y el seguimiento del agradecimiento vive en una columna aparte.

## Backend (`pythonProject/`)

### Columna nueva

- `Ventas_Pendientes` gana la columna **`Agradecido`** (col 14, después de `alias`). La usuaria agrega el encabezado manualmente en Sheets una vez.
- `COLUMNAS_VENTAS` agrega `"Agradecido"`; nueva constante `COL_AGRADECIDO_NUM`.
- `register_complete_sale` escribe `""` en esa columna (filas nuevas quedan con el ancho correcto).

| Valor | Significado |
|---|---|
| `""` (vacío) | Ventas históricas o aún no entregadas — nunca aparecen en Agradecer |
| `Pendiente` | Entregada, falta agradecer |
| `Enviado` | Agradecimiento enviado |
| `Omitido` | Usuaria decidió no agradecer |

### Cambios en endpoints

1. **`PUT /api/v1/ventas/{id}/estado`** — cuando `nuevo_estado == "Entregado"`, la misma escritura batch también pone `Agradecido = "Pendiente"` en cada fila. Una sola llamada a Sheets, sin round-trip extra.
2. **`GET /api/v1/ventas/por-agradecer`** (nuevo) — filas con `Estado == "Entregado"` y `Agradecido == "Pendiente"`. Usa `get_ventas_cached`. Si la columna no existe en la hoja → `[]`.
3. **`PUT /api/v1/ventas/{id}/agradecimiento`** (nuevo) — body `{filas_sheet: list[int], valor: "Enviado" | "Omitido" | "Pendiente"}`. `Pendiente` sirve para el "Deshacer". Valor fuera de ese set → 422. Escritura batch + `invalidar_cache_ventas()`. No invalida stats (no las afecta).
   - Ruta declarada **antes** de cualquier ruta con path param que pueda capturarla (igual que `/pendientes`).

### Modelos Pydantic

- `AgradecimientoUpdate { filas_sheet: list[int], valor: str }`.
- `VentaResponse` agrega `agradecido: Optional[str] = None`.

### Tests (pytest)

- `PUT estado=Entregado` escribe Estado **y** Agradecido=Pendiente; `Anulado` no toca Agradecido.
- `GET /por-agradecer` filtra correctamente (vacío, Pendiente, Enviado, Omitido, Estado ≠ Entregado) y devuelve `[]` sin la columna.
- `PUT /agradecimiento` acepta los 3 valores, rechaza otros con 422.

## Flutter (`perfuteca_flutter/`)

### Datos

- `VentaResponse` agrega `agradecido` (regenerar freezed/json).
- `OrdenAgrupada` agrega getter `alias => items.first.alias` (para abrir el chat por alias si existe).
- `VentasRepository`: `getPorAgradecer()`, `marcarAgradecimiento(idVenta, filasSheet, valor)`.
- `porAgradecerProvider` (FutureProvider, mismo patrón que `pendientesProvider`).
- Al marcar Entregado con éxito, `estadoVentaProvider.actualizar` invalida también `porAgradecerProvider` → la venta aparece en Agradecer al instante.

### Mensaje — función pura

`String mensajeAgradecimiento({required String? comprador, required int cantidad})` en `lib/core/utils/` (testeable sin widgets).

- `{nombre}` = primer token de `comprador` (trim, split por espacio). Si vacío/null → saludo sin nombre: `¡Hola! 🌸`.
- `cantidad == 1` → singular; `cantidad >= 2` → plural con `{N}`.
- `cantidad` = `orden.items.length`. Todos los ítems se llaman "decant" (incluso frascos completos — decisión aceptada, YAGNI).

**1 decant:**
```
¡Hola {nombre}! 🌸

Muchísimas gracias por tu confianza y por elegirnos. Esperamos que tu decant te acompañe en tus mejores momentos y te haga sentir especial cada vez que lo uses ✨

Para nosotros es un gusto enorme que formes parte de la familia Perfuteca. Si tienes cualquier duda o quieres contarnos qué te pareció, aquí estamos siempre para ti 💛

¡Un abrazo grande!
```

**2+ decants:**
```
¡Hola {nombre}! 🌸

Muchísimas gracias por tu confianza y por elegirnos. Esperamos que tus {N} decants te acompañen en tus mejores momentos y te hagan sentir especial cada vez que los uses ✨

Para nosotros es un gusto enorme que formes parte de la familia Perfuteca. Si tienes cualquier duda o quieres contarnos qué te parecieron, aquí estamos siempre para ti 💛

¡Un abrazo grande!
```

### UI

- `ventas_screen`: 4ª pestaña **Agradecer** con badge de conteo (mismo patrón que `_PendientesBadge`). Subtítulo `'Agradecer'`.
- `agradecer_screen.dart` nueva: lista de `OrdenAgrupada` desde `porAgradecerProvider` (reusa `agruparOrdenes`), más recientes primero. Pull-to-refresh. Estados con `AppErrorWidget` / `EmptyStateWidget` (`'¡Todos agradecidos!'`).
- Tarjeta: comprador, `#idCompra`, chip `N decant(s)`, fecha, total.
  - **"Enviar agradecimiento"** (FilledButton, `AppColors.whatsappDark`): abre `abrirWhatsAppBusiness(celular:, alias:, mensaje:)` **y** marca `Enviado` inmediatamente (oculta optimista igual que Pendientes). SnackBar con acción **Deshacer** → `valor: Pendiente`.
  - **"Omitir"** (TextButton discreto): marca `Omitido`, SnackBar con Deshacer.
  - Si el PUT falla → restaurar tarjeta + SnackBar de error (mismo patrón que `_cambiarEstado` en Pendientes, incluyendo capturar `ProviderScope.containerOf` antes del hide y `if (!mounted) return`).
- Solo design system existente: `AppColors`, `AppSpacing`, `AppTextStyles`.

### Tests (flutter test)

- `mensajeAgradecimiento`: 1 vs 2 vs 5 ítems, nombre compuesto → primer nombre, nombre null/vacío.

## Fuera de alcance

- Distinguir "perfume" vs "decant" en el texto.
- Confirmar si el mensaje realmente se envió en WhatsApp (imposible desde la app).
- Agradecer ventas históricas (columna vacía).

## Pasos manuales de la usuaria

1. Agregar encabezado `Agradecido` en la celda N1 de `Ventas_Pendientes` antes de desplegar.
2. Desplegar backend en Render.
3. Instalar APK nuevo.

## Extensión (aprobada 2026-12-11)

- **Cliente recurrente:** `GET /por-agradecer` agrega `compras_cliente` (ID_Compra distintos por `Celular`, sin anuladas). Flutter: `OrdenAgrupada.esClienteRecurrente` (>1) → `mensajeAgradecimiento(recurrente: true)` reemplaza "Muchísimas gracias por tu confianza y por elegirnos." por "¡Qué alegría tenerte de vuelta! Muchísimas gracias por seguir confiando en nosotros." La tarjeta muestra "Cliente que vuelve".
- **Perfumes en la tarjeta:** lista `Nombre (Marca) · N ml` por ítem (mismo resolver que Pendientes: `perfumeDeItem` + `nombreFallbackItem`).
