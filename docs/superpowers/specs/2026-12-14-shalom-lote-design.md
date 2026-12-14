# Comprobante Shalom: tanda de vouchers, orden repetida, avisos y clave sugerida

Fecha: 2026-12-14 · Aprobado por la usuaria en conversación.

Mejora el flujo existente (`envio_shalom_sheet.dart`, `shalom_provider.dart`,
`core/utils/comprobante_shalom.dart`, `PUT /ventas/{id}/shalom`). Cinco piezas
independientes; cada una se puede implementar y probar por separado.

## 1. Escanear varios vouchers (tanda)

**Problema:** al despachar varios paquetes juntos hay que escanear y guardar uno
por uno, reabriendo el sheet con "Escanear otro".

**Diseño (camino A, aprobado): cola secuencial reutilizando el sheet actual.**

- Solo en modo escaneo (sheet abierto sin `orden`). Desde la tarjeta de una venta
  sigue siendo un voucher.
- `escanearDocumentoShalom()` pasa a devolver `List<String>` con `pageLimit: 10`
  en modo escaneo (1 con venta fija). "Galería" usa `pickMultiImage` en modo
  escaneo; "Cámara" sigue siendo una foto.
- Si se obtienen N > 1 fotos: la primera se lee en el sheet actual y las demás
  quedan en una cola. El título muestra "Comprobante Shalom · 1 de N".
- Cada foto se lee al llegar su turno (lectura actual, sin cambios).
- Al guardar (con o sin enviar), `mostrarEnvioShalom` vuelve a abrir el sheet
  con el resto de la cola. El resultado de cada guardado (snackbar, "entregada ·
  Deshacer") se muestra igual que hoy.
- Botón "Saltar" (solo con cola): descarta la foto actual y abre la siguiente
  sin guardar. Cerrar el sheet (atrás / deslizar) termina la tanda.
- Ventas ya guardadas en la tanda se excluyen de las candidatas de los vouchers
  siguientes (set de `idCompra` que viaja con la cola). Con "marcar entregada"
  ya dejan de ser pendientes; la exclusión cubre el caso "solo guardar" / sin
  entregar y el retraso de recarga de Pendientes.
- En tanda, el snackbar final no ofrece "Escanear otro" hasta que la cola se
  vacía.

## 2. Aviso de Nro. de orden repetido (backend + Flutter)

**Problema:** guardar el mismo voucher en dos ventas. Como la usuaria marca
entregado al despachar, el duplicado suele estar en ventas entregadas, que
Flutter no tiene cargadas: la revisión la hace el backend sobre toda la hoja.

**Backend** (`pythonProject/`, rama `feat/backend-shalom-orden-repetida`):

- `ShalomEnvioUpdate` gana `permitir_repetida: bool = False`.
- En `guardar_envio_shalom`, antes de escribir: buscar en el caché de ventas
  filas con `Shalom_Orden == body.orden` cuyo ID de venta sea distinto de
  `id_venta`. Si hay y `permitir_repetida` es false → HTTP 409 con
  `detail = {"codigo": "orden_repetida", "id_venta": <otra>, "comprador": <nombre>}`.
- El 409 existente (filas que ya no son de la venta) no cambia; Flutter lo
  distingue por `detail.codigo`.
- Tests en `tests/` para: repetida en otra venta → 409; misma venta → OK;
  `permitir_repetida=true` → OK.

**Flutter:**

- `guardarEnvioShalom` acepta `permitirRepetida` y traduce el 409 con
  `codigo == "orden_repetida"` a una excepción propia (`OrdenShalomRepetida`
  con id y comprador).
- El sheet la captura y muestra un diálogo: "El Nro. {orden} ya está en la venta
  #{id} ({comprador}). ¿Guardar igual?" → Cancelar / Guardar igual (reintenta
  con `permitirRepetida: true`).

Llega al celular: el backend se despliega solo (Render); el diálogo necesita APK.
El APK nuevo contra un backend viejo funciona (el campo extra se ignora).

## 3. Orden dudosa en ámbar

- El campo Nro. de orden se pinta en ámbar (borde y relleno `warningSurface`)
  con texto "Revisa que coincida con el comprobante" cuando:
  - la orden vino del OCR y `ordenConfirmada == false`, o
  - tiene una longitud distinta de 9.
- El validador exige 9 dígitos ("El Nro. de orden son 9 números"). Función pura
  `validarOrdenShalom` junto a los demás validadores.

## 4. Destinatario leído junto a la venta

- En modo escaneo, debajo del selector de venta: "En el comprobante:
  {destinatario} · {agencia}" cuando la lectura trajo destinatario. La agencia
  es la primera línea no vacía de `zonaDestino` (cabecera del ticket), recortada.
  Si no hay destinatario, no se muestra nada.

## 5. Clave sugerida

Regla de la usuaria: claves 0240 o "mes y su doble" (dic → 1224, ene → 0102).
Shalom no permite repetir la clave dos días seguidos; todos los paquetes del
mismo día llevan la misma.

- Función pura `claveSugerida({required DateTime hoy, String? ultimaClave, DateTime? ultimaFecha})`:
  - `ultimaFecha` es hoy → `ultimaClave`.
  - `ultimaFecha` es ayer → la otra: si ayer fue 0240, la del mes de **hoy**;
    si no, 0240.
  - Sin dato, o hace 2+ días → 0240.
  - `claveDelMes(mes)` = `mes` con 2 dígitos + `mes*2` con 2 dígitos.
- Persistencia local con `shared_preferences` (ya en el proyecto): última clave
  y fecha (`yyyy-MM-dd`). Se actualiza tras guardar con éxito, con la clave que
  se guardó (aunque haya sido cambiada a mano).
- El campo clave se prellena con la sugerida solo si la venta no tiene clave
  guardada. El foco automático a la clave se omite si ya está prellenada.

## Pruebas

- `claveSugerida`: hoy, ayer 0240, ayer mes, hace 2 días, sin dato, cambio de
  mes (ayer 30-nov con 0240 → 1224 el 1-dic), enero (0102).
- `validarOrdenShalom`.
- Exclusión de ventas ya guardadas en `aplicarLectura`/`candidatasShalom`.
- Backend: los tres casos de orden repetida.

## Fuera de alcance

- Pantalla de lista para la tanda (camino B, descartado).
- Estado "por recoger", rastreo, respaldo de fotos.
