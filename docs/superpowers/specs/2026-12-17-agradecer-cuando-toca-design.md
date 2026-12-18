# Agradecer solo cuando toca — Diseño

**Fecha:** 2026-12-17
**Rama:** `feature/agradecer-cuando-toca` (raíz) · `feature/fecha-entregado` → `feature/fecha-entregado-backend` (backend)
**Extiende:** [2026-12-11-agradecimiento-post-entrega-design.md](2026-12-11-agradecimiento-post-entrega-design.md)

## Problema

Hoy una venta entra a la pestaña **Agradecer** apenas se marca `Entregado`. La usuaria no agradece en ese momento:

- **Motorizado:** marca `Entregado` el día que entrega el paquete al motorizado (día siguiente a la venta; si la venta es sábado o domingo, el lunes). Agradece **el día siguiente a esa entrega** (domingos incluidos).
- **Shalom:** marca `Entregado` cuando deja el paquete en la agencia de origen. Solo agradece cuando el cliente **ya recogió** el pedido, y eso varía (Lima ~1 día, provincia 2–3, y el cliente puede tardar más en recoger).

Resultado: en Agradecer aparecen pedidos que aún no tocan y tiene que revisar uno por uno.

## Objetivo

Cada grupo de Agradecer muestra arriba solo lo que se puede agradecer **hoy**; lo demás queda en una sección plegada con el motivo.

## Decisiones tomadas

- Motorizado: se guarda la fecha real en que se marcó `Entregado`; regla "listo desde el día siguiente". Ventas sin esa fecha: se estima desde la fecha de venta.
- Shalom: se usa la pantalla **Shalom Pro** que ya existe en la app (WebView con la sesión de la usuaria, lee "Seguimiento de envíos"). Si una orden ya **no** aparece en Seguimiento, fue recogida. Revisión **manual con botón** (opción A); la revisión automática en segundo plano queda fuera de alcance.
- Se descartaron: APIs de terceros de rastreo Shalom (no oficiales, de pago, Shalom bloquea consultas automáticas desde 30-11-2026) y estimar por Lima/provincia.

## Backend (`pythonProject/`)

### Columna nueva

- `Ventas_Pendientes` gana **`Fecha_Entregado`** (col R, después de `Shalom_Clave`). La usuaria agrega el encabezado en R1 a mano antes de desplegar.
- `COLUMNAS_VENTAS` agrega `"Fecha_Entregado"`; nueva constante `COL_FECHA_ENTREGADO_NUM`.
- Filas nuevas (`register_complete_sale`) quedan con `""` en esa columna (el padding por `len(COLUMNAS_VENTAS)` ya lo cubre; verificarlo en test).
- `fetch_sales` castea `Fecha_Entregado` a `str` (igual que `Shalom_*`), para que Sheets no la convierta en número/fecha.

### `PUT /api/v1/ventas/{id}/estado`

Cuando `nuevo_estado == "Entregado"`, el mismo batch que ya escribe `Estado` y `Agradecido = "Pendiente"` escribe también `Fecha_Entregado = hoy_peru().isoformat()` (`yyyy-mm-dd`, hora de Lima). Se escribe como texto. El parche de caché (`parchear_cache_ventas`) incluye el mismo valor. `Anulado` no toca la columna.

Si la hoja aún no tiene la columna (encabezado no agregado), la escritura en col R igual ocurre; `GET` simplemente no la lee hasta que exista el encabezado. Sin error.

### Modelos

`VentaResponse` agrega `fecha_entregado: Optional[str] = None`.

### Tests (pytest)

- `PUT estado=Entregado` escribe `Estado`, `Agradecido=Pendiente` y `Fecha_Entregado=<hoy Lima>` en cada fila, en una sola llamada batch.
- `PUT estado=Anulado` no escribe `Fecha_Entregado`.
- `GET /por-agradecer` devuelve `fecha_entregado` (string o null si vacía/sin columna).

## Flutter (`perfuteca_flutter/`)

### Datos

- `VentaResponse` agrega `fechaEntregado` (regenerar freezed/json).
- `OrdenAgrupada` agrega getter `fechaEntregado => items.first.fechaEntregado`.

### Regla "¿listo hoy?" — funciones puras

Archivo nuevo `lib/core/utils/agradecer_cuando.dart` (sin I/O, testeable):

```dart
/// Día en que salió (o se estima que salió) el pedido por motorizado.
DateTime diaEnvioMotorizado({String? fechaEntregado, required String? fechaVenta});

/// Día desde el que se puede agradecer un pedido de motorizado.
DateTime diaAgradecerMotorizado({String? fechaEntregado, required String? fechaVenta});
```

- Con `fechaEntregado` válida → envío = esa fecha.
- Sin ella → envío estimado desde `fechaVenta`: lun–vie → día siguiente; sábado → lunes (+2); domingo → lunes (+1).
- Agradecer = envío + 1 día (cualquier día de la semana, domingo incluido).
- Sin ninguna fecha legible → se considera listo (no esconder lo que no se puede fechar).

| Venta | Envío | Agradecer |
|---|---|---|
| lunes | martes | miércoles |
| viernes | sábado | domingo |
| sábado | lunes | martes |
| domingo | lunes | martes |

Estado de cada orden por agradecer:

```dart
enum EsperaAgradecer { listo, desde /* fecha futura */, enCamino, sinRevisar, sinOrden }
```

- Motorizado → `listo` si hoy ≥ día de agradecer; si no, `desde` (con la fecha).
- Shalom con orden guardada → `listo` si su orden está en el set de recogidas; `enCamino` si la última revisión la vio en Seguimiento; `sinRevisar` si nunca se revisó.
- Shalom sin orden guardada → `sinOrden` hasta que la usuaria toque "Ya lo recogió" (pasa a `listo`).
- Otros → siempre `listo` (sin cambio respecto a hoy).

### Shalom: revisión con Shalom Pro

**Lectura.** `ShalomProScreen` gana un modo `soloRevisar`:

- Texto del botón: "Revisar envíos". Pasa **todas** las órdenes en `saltar` → el JS no abre ningún "Ver detalle" (rápido).
- No arma propuestas ni abre la tanda: hace `pop` con el resultado de la lectura (`LecturaShalomPro`).
- El resto (navegación restringida a Shalom, sesión, errores, tope de tiempo) es el mismo código.

**Interpretación — función pura** en `agradecer_cuando.dart`:

```dart
ResultadoRevisionShalom revisarRecogidos({
  required LecturaShalomPro lectura,
  required List<OrdenAgrupada> porAgradecerShalom, // con orden guardada
});
```

- Lectura **inválida** (`sesionCerrada`, o `filas > 0` con 0 envíos válidos, o fallo/timeout) → no cambia nada; la UI muestra `mensajeLecturaVacia`.
- Lectura **válida con envíos** → `recogidas` = órdenes de `porAgradecerShalom` que no están entre las leídas; `enCamino` = las que sí.
- Lectura **vacía** (`filas == 0`, sesión OK) → resultado `requiereConfirmar`: la UI pregunta "No vi envíos en Seguimiento. ¿No tienes envíos en camino? Se marcarán N pedidos como recogidos." Solo con "Sí" se marcan todas como recogidas.

**Persistencia local** (`SharedPreferences`, una sola usuaria/dispositivo):

- `agradecer_shalom_recogidas`: set de órdenes Shalom confirmadas recogidas (por revisión o por "Ya lo recogió"; para ventas sin orden se guarda el `idCompra` con prefijo `id:`).
- `agradecer_shalom_en_camino`: set de órdenes vistas en la última revisión válida (reemplaza al anterior en cada revisión válida).
- Limpieza: al cargar, se quitan de ambos sets las entradas que ya no están en `por-agradecer` (enviadas u omitidas), para que no crezcan sin fin.
- Provider `shalomRecogidasProvider` (Notifier) que expone ambos sets y métodos `aplicarRevision`, `marcarRecogido`, `limpiar(vigentes)`.

### `agradecerOrdenesProvider`

Además de `ordenes`, `vencidas`, `porEnvio`, separa por grupo en **para hoy** y **más adelante** usando la regla anterior (con `DateTime.now()` inyectable para tests). `vencidas` (15+ días desde la venta) se calcula igual que hoy, sobre todas las órdenes del grupo (para hoy y más adelante).

El badge de la pestaña Agradecer cuenta solo **para hoy**.

### UI — `agradecer_screen.dart`

Por grupo (Motorizado / Shalom / Otros, selector actual):

1. Banner de vencidas (sin cambio).
2. Solo en Shalom: botón **"Revisar en Shalom Pro"** (OutlinedButton con ícono) arriba de la lista, con texto pequeño "Última revisión: hoy 16:30" si hubo una.
3. Tarjetas **para hoy** (tarjeta actual, sin cambios).
4. Sección plegable **"Más adelante (N)"**, cerrada por defecto. Cada tarjeta en versión compacta (comprador, #idCompra, perfumes) con un chip de motivo:
   - Motorizado: "Desde el mié 19" (o "Desde mañana").
   - Shalom: "En camino" / "Sin revisar" / "Sin N° de orden" — esta última con botón **"Ya lo recogió"**.
   - En compactas no hay botón de WhatsApp: no se agradece antes de tiempo. "Omitir" sí está disponible.
5. Vacío del grupo: si "para hoy" está vacío pero hay en "más adelante" → "Nada para agradecer hoy" en vez de "¡Todos agradecidos!".

Tras una revisión de Shalom: SnackBar con el resumen ("3 recogidos · 2 en camino").

Solo design system existente: `AppColors`, `AppSpacing`, `AppTextStyles`.

### Tests (flutter test)

- `diaAgradecerMotorizado`: venta lun/vie/sáb/dom sin `fechaEntregado`; con `fechaEntregado` (incluido un envío tardío); fechas ilegibles → listo.
- Estado por orden: motorizado antes/el día/después; Shalom recogida / en camino / sin revisar / sin orden / marcada a mano; Otros siempre listo.
- `revisarRecogidos`: lectura válida con envíos (separa bien), sesión cerrada (no cambia), página cambiada (`filas>0`, 0 envíos → no cambia), vacía (`requiereConfirmar`).
- Persistencia: limpieza quita órdenes que ya no están por agradecer.
- `agradecerOrdenesProvider`: reparte para hoy / más adelante por grupo; badge cuenta solo para hoy.

## Fuera de alcance

- Revisión Shalom automática en segundo plano (opción B) — evaluar después si A funciona bien.
- Leer "Historial de envíos" de Shalom Pro (confirmación positiva) — no hace falta con la regla "no está en Seguimiento".
- Guardar el estado "recogido" en la hoja.
- Distinguir Lima/provincia.

## Pasos manuales de la usuaria

1. Escribir el encabezado `Fecha_Entregado` en la celda **R1** de `Ventas_Pendientes`.
2. Merge del backend → Render despliega solo (~2 min).
3. Merge del PR de Flutter a `master`, recompilar (`.\build_apk.ps1`) e instalar el APK.
