# Etiquetas Niimbot desde Perfuteca — Diseño

**Fecha:** 2027-01-01
**Rama:** `feature/etiquetas-niimbot` (raíz, solo Flutter)
**Alcance:** solo `perfuteca_flutter/`. Sin cambios de backend ni de la hoja. Requiere recompilar el APK.

## Problema

La usuaria imprime una etiqueta por frasco con una **Niimbot D11_H** (etiquetas 14×40 mm) desde la app oficial de Niimbot. Cada etiqueta es un PNG que diseñó en Canva; para imprimir tiene que buscarlo entre sus fotos. Es lento, sobre todo con pedidos de varios frascos.

## Objetivo

Desde un pedido en **Pendientes**, un toque imprime las etiquetas de todos sus frascos, directo por Bluetooth, sin buscar fotos ni abrir la app de Niimbot.

## Hechos comprobados (2027-01-01, en su S25)

- **App Niimbot** (`com.gengcon.android.jccloudprinter` v6.7.4): no declara `ACTION_SEND`. Su `ACTION_VIEW` (`ExcelHookActivity`) se abre y se cierra sin importar la imagen. **Compartir la imagen a la app de Niimbot no sirve.**
- **BLE directo funciona:** niim.blue (Chrome Android, basado en niimbluelib) detectó la D11_H e imprimió bien la etiqueta de prueba con:
  - print task **`D110M_V4`**, área **472×136 px** (40×12 mm, 300 dpi), dirección de impresión izquierda;
  - tipo de etiqueta "con espacios" (gap), densidad 3, umbral blanco/negro 140.
- **Librería Flutter:** [`niim_blue_flutter`](https://pub.dev/packages/niim_blue_flutter) 1.0.1 (MIT, port de niimbluelib) trae `d11H` (id 528, 300 dpi, printhead 142 px, dirección izquierda) y lo asocia a la tarea `d110mV4`. Es pequeña (pocos commits, uploader no verificado): se usa detrás de una interfaz propia para poder cambiarla o copiarla al repo (vendor) sin tocar el resto.

## Diseño de las etiquetas (observado en sus 99 Canva)

PNG 472×142, blanco y negro:

- **Izquierda:** logo de la marca.
- **Centro:** nombre en **Montserrat negrita (ExtraBold), MAYÚSCULAS, centrado**, 1 a 3 líneas. Los cortes de línea los decide ella por sentido ("DONNA BORN / IN ROMA / CORAL FANTASY").
- **Tamaños:** o todas las líneas iguales (Burberry Her EDP), o la principal grande y la secundaria chica (MISS DIOR / *BLOOMING BOUQUET*, SOLO ELLA / *EDP*).
- **Derecha:** "Perfuteca" vertical en Amsterdam Two → se usa como imagen recortada (no hace falta la fuente).
- **Marca arriba:** Prada, Burberry y Gucci ponen la marca como primera línea ("PRADA / PARADOXE INTENSE").

## Decisiones tomadas

- **Tus Canva, y la app arma solo las nuevas:** los perfumes que ya tienen etiqueta Canva imprimen ese PNG tal cual; los demás se generan con la plantilla.
- **Almacenamiento dentro de la app (opción A):** PNGs Canva, logos y la imagen de "Perfuteca" van como assets del APK. Los ajustes hechos en el celular se guardan en local (un solo dispositivo, sin sincronizar).
- **Punto de entrada principal:** botón en la tarjeta del pedido en Pendientes (opción A). También hay un botón en la ficha del perfume.
- **Una etiqueta por frasco:** cada fila de venta (`VentaResponse`) del pedido es un frasco y lleva una etiqueta.
- Fuera de alcance: etiquetas de regalo de diciembre (dos nombres lado a lado), respaldo en la nube, cambios de backend.

## Componentes

### 1. Assets

```
perfuteca_flutter/assets/etiquetas/
├── canva/<idPerfume>.png      # 99 PNG 472×142, nombre = id_perfume normalizado
├── logos/<marca_slug>.png     # ~37 logos recortados, fondo blanco
├── perfuteca.png              # franja "Perfuteca" (x 386–472 de una etiqueta Canva)
└── marcas.json                # {"prada": {"marcaArriba": true}, ...} valores iniciales
perfuteca_flutter/assets/fonts/Montserrat-ExtraBold.ttf
```

- `marca_slug` = marca en minúsculas, sin tildes, con espacios y símbolos como `_` (`dolce_gabbana`, `yves_saint_laurent`).
- La correspondencia Canva → `id_perfume` se arma una vez contra el catálogo real (`GET /api/v1/perfumes`, solo lectura). Los casos dudosos los confirma la usuaria. De varias versiones del mismo perfume se usa la más reciente con "Perfuteca".
- Un script de preparación (`herramientas/etiquetas/preparar_assets.py`) recorta los logos y la franja y copia los PNG renombrados. Queda en el repo para repetirlo si ella exporta más etiquetas.

### 2. Modelo y ajustes locales (`features/etiquetas/`)

- `EtiquetaAjuste` (por perfume): `List<LineaEtiqueta> lineas` (`texto`, `chica: bool`) y `String? imagenPropiaPath`.
- `MarcaAjuste` (por marca): `bool? marcaArriba` y `String? logoPropioPath`.
- Repositorio local: JSON en `shared_preferences`; las imágenes propias se copian a `getApplicationDocumentsDirectory()/etiquetas/`.

### 3. Resolución de la etiqueta de un perfume

`EtiquetaResolver.resolver(Perfume) → FuenteEtiqueta`, en este orden:

1. `imagenPropiaPath` del ajuste (PNG cargado en el celular).
2. Asset Canva `canva/<idNormalizado>.png`, si existe.
3. Generada: logo (propio > asset > texto con el nombre de la marca) + líneas (ajuste > automáticas) + "Perfuteca".

Los PNG (casos 1 y 2) se escalan a 472×136 ("llenar", −4 % en alto, igual que en la prueba).

### 4. Generador (`EtiquetaRenderer`)

Dibuja con `dart:ui` `Canvas` → imagen 472×136, fondo blanco y tinta negra.

- **Zonas:** logo x 4–137, nombre x 142–382, "Perfuteca" x 386–472. El logo se escala para entrar en su zona centrado, manteniendo la proporción.
- **Líneas automáticas** (sin ajuste): nombre en mayúsculas. Se prueba 1 línea y cada corte posible en 2 líneas, y se queda la opción con la letra más grande. Con marca arriba: línea 1 = marca, resto = nombre.
- **Tamaño:** las líneas normales comparten un tamaño (el mayor que deja entrar la línea más ancha y el alto total). Las líneas `chica` usan 0,6× ese tamaño. Con marca arriba, la línea de marca puede llegar a 1,25× sin pasarse del ancho. Interlineado 0,18× del tamaño.
- Montserrat ExtraBold desde assets (no `google_fonts`, para que funcione sin internet).
- La misma imagen sirve para la vista previa y para imprimir.

### 5. Impresión (`ImpresoraEtiquetas`)

Interfaz propia:

```dart
abstract class ImpresoraEtiquetas {
  Future<void> conectar();                       // usa el último dispositivo guardado o busca
  Future<void> imprimir(List<ui.Image> etiquetas, {void Function(int hecho, int total)? progreso});
  Future<void> desconectar();
}
```

- La implementación `NiimbotImpresora` usa `niim_blue_flutter`: `PrintPage(472, 136)`, densidad 3, `labelType` con espacios (1), tarea detectada (`d110mV4`); si no se detecta, se fuerza `d110mV4`. Se convierte a blanco y negro con umbral 140.
- Guarda el id del dispositivo en `shared_preferences`. La primera vez busca equipos que empiecen con "D11" y los muestra para elegir.
- Permisos Android: `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT` (API 31+) y ubicación para API ≤ 30.
- Imprime en secuencia. Si una falla se detiene y reporta el índice; se puede reintentar desde esa, sin reimprimir las anteriores.
- **Errores con mensaje claro:** Bluetooth apagado, impresora no encontrada o tomada por otra app ("Cierra la app de Niimbot"), sin papel o tapa abierta (estado de la impresora), tiempo agotado.
- **Respaldo:** "Guardar imágenes" escribe los PNG en la galería, álbum `Etiquetas Perfuteca`.

### 6. Pantallas

- **`EtiquetasScreen`** (recibe una lista de `(Perfume, cantidad)`):
  - Lista de vistas previas, una por frasco, cada una con un check para incluirla (por defecto todas incluidas) y un botón "Editar" (todas) que abre el editor.
  - Abajo: selector de copias (solo si hay una etiqueta), **Imprimir (n)** y un menú con "Guardar imágenes".
  - Durante la impresión: "Imprimiendo 2 de 5…"; si falla, el mensaje y "Reintentar desde la 3".
- **Pendientes → `OrdenCard`:** botón `🏷️ Etiquetas (n)`, donde n = frascos del pedido con perfume en el catálogo. Abre `EtiquetasScreen` con `orden.itemsConNormId`. Los ítems sin perfume en el catálogo se listan como "sin etiqueta" y no se imprimen.
- **Ficha del perfume (`DetallePerfumeScreen`):** botón "Etiqueta" → `EtiquetasScreen` con ese perfume y 1 copia.
- **`EditorEtiquetaScreen`:**
  - Vista previa en vivo.
  - Un campo de texto por línea (agregar o quitar líneas, máximo 3) con un interruptor "chica".
  - "Usar imagen propia" (image_picker) y "Volver a la original" (borra el ajuste).
  - Si el perfume tiene Canva, se muestra la Canva y la opción "Reemplazar por etiqueta generada".
- **Marcas:** en la vista de una marca, una fila "Etiqueta" con la miniatura del logo, "Cambiar logo" y el interruptor "Marca arriba".

## Pruebas

- **Unitarias:**
  - `EtiquetaResolver`: prioridad propia > Canva > generada.
  - Normalización de ids y slugs de marca.
  - Cortes de línea automáticos y tamaños (línea larga → 2 líneas; `chica` = 0,6×; marca arriba).
  - Repositorio de ajustes (guardar y leer).
- **Widget:** `OrdenCard` muestra `Etiquetas (n)` con el n correcto; `EtiquetasScreen` excluye las etiquetas desmarcadas del conteo a imprimir.
- **Golden:** el renderer con 3 casos (Habik, Prada Paradoxe Intense con marca arriba, Donna Born de 3 líneas).
- **`ImpresoraEtiquetas` falsa** en las pruebas de pantalla (progreso, fallo en la 3 → reintentar desde la 3).
- **Manual:** pedido real de 2–3 frascos impreso en la D11_H.

## Riesgos

- `niim_blue_flutter` puede tener errores o romperse con un firmware nuevo. Mitigación: la interfaz propia, el respaldo "Guardar imágenes" y la opción de copiar el código al repo (es MIT).
- Perfumes del catálogo sin etiqueta Canva y con una marca sin logo: se imprimen con la marca en texto hasta que ella cargue el logo.
