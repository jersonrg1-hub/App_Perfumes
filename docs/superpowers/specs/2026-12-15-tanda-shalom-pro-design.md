# Tanda Shalom Pro — diseño

Fecha: 2026-12-15 · Alcance: solo Flutter (`perfuteca_flutter/`). Sin cambios de backend.

## Problema

Flujo real de la usuaria: inscribe los envíos en Shalom Pro, los lleva a la agencia, en casa
fotografía los vouchers de papel con el modo escáner de la cámara (quedan en la galería) y recién
abre la app para mandar a cada clienta foto + mensaje con orden, código y clave.

Hoy "Traer de Shalom Pro" abre el sheet de comprobante **una vez por envío**: con 5 envíos son 5
sheets, 5 veces elegir foto, revisar la clave y tocar "Guardar y enviar". La clave es la misma para
todos ese día. Además el mensaje usa como agencia la dirección guardada en la venta, que puede no
coincidir con la agencia real de Shalom.

## Decisiones de la usuaria (2026-12-15)

- "Ver detalle" de Shalom Pro **no** trae la clave. Inscribe y manda el mismo día: la clave
  sugerida actual (`claveSugerida`, por fecha de hoy) sirve; no se cambia.
- Siempre manda la **foto del voucher** con el mensaje → se mantiene el panel Compartir (no
  "directo al chat" por `wa.me`, que no adjunta foto).
- Misma clave para todas las clientas del día → un solo campo de clave por tanda.
- Opción A elegida: pantalla nueva "Tanda Shalom Pro" con todo en un lugar.
- Agencia del mensaje desde Shalom Pro, con el nombre de la agencia primero.

## Flujo

1. Pendientes → "Traer de Shalom Pro" → lectura (igual que hoy) → lista `_ElegirEnvios` (igual
   que hoy, botón pasa a decir "Seguir con N envíos").
2. En vez de `mostrarEnvioShalom(tanda: …)` se abre `TandaShalomProScreen` con los envíos
   elegidos y su venta propuesta.
3. En la pantalla:
   - **Clave del día**: un campo (4 números, `validarClaveShalom`), precargado con
     `ClaveShalomStore.sugerida()`.
   - **"Agregar fotos de vouchers"**: galería con selección múltiple (hasta `maxVouchersTanda`),
     o el escáner de la app (`escanearDocumentoShalom(maxPaginas: n)`). Cada foto se lee con
     `leerComprobanteShalom` y se empareja con un envío (ver "Emparejar fotos").
   - **Una fila por envío**: nombre (Shalom Pro), venta propuesta `#id comprador` (tocar →
     elegir otra entre las candidatas, como en el sheet), `Orden · Cód.`, miniatura de la foto
     (tocar → cambiar/quitar: cámara, galería o escáner, una foto) o "Sin foto".
   - Casilla **"Marcar entregadas al guardar"** (por defecto sí, como hoy).
4. **"Guardar todos"** (activo si la clave es válida y toda fila tiene venta): guarda cada fila en
   orden con `envioShalomProvider.guardar(...)` (Sheets + foto en la carpeta de la app + stores de
   clave/orden). Fila por fila: ✓ guardada o ✗ con el error y "Reintentar". Una que falla no
   detiene a las demás. Orden repetida (`OrdenShalomRepetidaException`): diálogo como hoy, solo
   para esa fila.
5. Tras guardar, las marcadas para entregar se programan con `cambioEstadoDiferidoProvider` y se
   muestra **un** snackbar "N entregadas · Deshacer" (deshacer las devuelve todas; al cerrarse sin
   deshacer se confirman todas).
6. Cada fila guardada muestra **"Enviar"** → `compartirEnvioShalom(mensaje, rutaFoto)`. Al volver
   de Compartir la fila queda "Enviado ✓" (botón pasa a "Reenviar"). Sin foto: avisa en la fila
   ("sin foto: va solo el mensaje") pero deja enviar.
7. Salir con filas sin guardar o sin enviar → diálogo "Faltan N por enviar: ¿salir igual?".
   Los datos guardados quedan guardados; los envíos no guardados vuelven a salir la próxima vez
   que traiga de Shalom Pro (ya pasa hoy: solo se descartan órdenes guardadas).

El sheet de comprobante suelto (escanear un voucher, tarjeta de Pendientes, Historial) no cambia.
La tanda de Shalom Pro dentro del sheet (`TandaShalom.dePro`, `_resumenTanda`) deja de usarse
desde `traerDeShalomPro`; se elimina si queda sin uso.

## Emparejar fotos

Función pura `emparejarFotos(lecturas, envios) → (asignadas: Map<orden, ruta>, sinUbicar: List<ruta>)`.
Para cada foto se busca el envío cuya orden coincida, comparando solo contra los envíos de la tanda:

1. Orden leída == orden del envío → coincide.
2. Si no: orden leída a **1 dígito** de distancia (misma longitud) de exactamente un envío, o
   `ordenParcial` (8 dígitos) que es prefijo de exactamente un envío → coincide.
3. Si no: código leído == código del envío de exactamente un envío → coincide.
4. Si no hay coincidencia única → "sin ubicar".

Dos fotos para el mismo envío → ambas "sin ubicar" (no adivina). Para las sin ubicar se abre un
selector: miniatura grande + lista de envíos aún sin foto ("¿De quién es este voucher?", con
"Descartar"). Una foto ya asignada que se vuelve a agregar reemplaza la anterior de esa fila.

La foto en modo tanda no cambia orden ni código: esos vienen exactos de Shalom Pro.

## Agencia en el mensaje

Shalom Pro trae `destino` como `nombre agencia / departamento / provincia / distrito` (a veces
menos partes: `Jr Leoncio Prado / San Martin / Tarapoto`, o una sola).

Función pura `agenciaDeShalomPro(destino) → String?`:

- Partes separadas por `/`, recortadas, vacías fuera.
- 4+ partes: `agencia — distrito, departamento` (`Av Univ. Retablo / Lima / Lima / Comas` →
  `Av Univ. Retablo — Comas, Lima`).
- 3 partes: `agencia — última, segunda` (`Jr Leoncio Prado / San Martin / Tarapoto` →
  `Jr Leoncio Prado — Tarapoto, San Martin`).
- 2 partes: `agencia — segunda`. 1 parte: tal cual. Vacío: null.
- Si el lugar repetiría el mismo nombre (distrito == departamento), sale una vez.

`mensajeShalom` recibe un parámetro opcional `agencia`; si viene, reemplaza a `orden.direccion`
en la línea `📍 Agencia: …`. La tanda lo pasa; el sheet suelto no (sigue igual).

## Piezas

| Pieza | Archivo | Qué |
|---|---|---|
| `agenciaDeShalomPro`, `emparejarFotos` | `lib/core/utils/tanda_shalom_pro.dart` (nuevo) | Puras, con tests |
| `mensajeShalom(agencia:)` | `lib/core/utils/comprobante_shalom.dart` | Parámetro opcional |
| `TandaShalomProNotifier` + estado (`FilaTandaPro`: envío, venta, foto, estado guardar/enviar, error) | `lib/features/ventas/providers/tanda_shalom_pro_provider.dart` (nuevo) | Lógica: leer fotos, emparejar, guardar todos, marcar enviada. Provider `autoDispose` |
| `TandaShalomProScreen` | `lib/features/ventas/screens/tanda_shalom_pro_screen.dart` (nuevo) | Solo UI; widgets privados con `part` si crece |
| `traerDeShalomPro` | `lib/features/ventas/screens/shalom_pro_screen.dart` | Abre la pantalla nueva |

Reutiliza: `leerComprobanteShalom`, `escanearDocumentoShalom`, `envioShalomProvider.guardar`,
`compartirEnvioShalom`, `ClaveShalomStore`, `candidatasShalom`/`ventaParaEnvioPro`,
`cambioEstadoDiferidoProvider`. Design system: `AppColors`/`AppTextStyles`/`AppSpacing`.

## Errores

- OCR de una foto falla → esa foto va a "sin ubicar".
- Sin pendientes cargadas → filas sin venta: hay que elegirla a mano antes de "Guardar todos".
- API falla al guardar una fila → ✗ en esa fila + "Reintentar"; las demás siguen.
- Compartir falla → aviso en la fila "mensaje copiado" (como hoy, el mensaje va al portapapeles).
- Todo `setState`/lógica post-`await` detrás de `mounted`.

## Pruebas

- `test/tanda_shalom_pro_test.dart`: `agenciaDeShalomPro` (4, 3, 2, 1 partes, vacío, repetidos,
  espacios) y `emparejarFotos` (exacta, 1 dígito, parcial, por código, ambigua, dos fotos un envío,
  OCR vacío). Datos inventados: nada real (repo público).
- `mensajeShalom` con y sin `agencia`.
- Prueba en vivo en el celular con una tanda real antes de dar por cerrado.

## Fuera de alcance

Directo al chat sin Compartir; leer la clave de Shalom Pro; cambiar la clave sugerida; cambios de
backend.
