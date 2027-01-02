# CLAUDE.md — Perfuteca Flutter

Frontend Flutter para Perfuteca. Consume FastAPI en Render.

## Arquitectura

Feature-first: `lib/features/<feature>/screens/` + `lib/features/<feature>/providers/`

```
lib/
├── config/           # URL base API, configuración
├── core/
│   ├── constants/    # Constantes globales
│   ├── errors/       # Manejo errores
│   └── network/interceptors/  # HTTP interceptors (X-API-Key)
├── features/
│   ├── busqueda/
│   ├── catalogo/
│   ├── cotizaciones/
│   ├── estadisticas/  # 5 tabs: resumen, ventas, clientes, historico, analisis
│   ├── marcas/
│   ├── notas/
│   └── ventas/        # pendientes, historial, cotizaciones_hoy
├── models/            # Clases de datos compartidas
├── repositories/      # Capa HTTP → FastAPI
├── theme/
└── widgets/common/ + widgets/perfume/
```

## Features — pantallas

| Feature | Screens | Providers |
|---|---|---|
| busqueda | `busqueda_screen` | `busqueda_provider` |
| catalogo | `catalogo_screen`, `detalle_perfume_screen` | `catalogo_provider` |
| cotizaciones | `nueva_cotizacion_screen` | `nueva_cotizacion_provider` |
| estadisticas | `estadisticas_screen` + 5 tabs | `estadisticas_provider` |
| marcas | `marcas_screen` | `marcas_provider` |
| notas | `notas_screen` | `notas_provider` |
| ventas | `ventas_screen`, `pendientes_screen`, `historial_screen`, `cotizaciones_hoy_screen`, `agradecer_screen` | `ventas_provider` |
| etiquetas | `etiquetas_screen`, `editor_etiqueta_screen` | `etiquetas_provider` |

## State management

Riverpod — providers por feature, no global store.

## API

- Header `X-API-Key` requerido en todos endpoints salvo `/catalogo/`
- Base URL configurada en `lib/config/` o `lib/core/constants/`

## Build

```powershell
cd perfuteca_flutter
flutter build apk --release
# APK en: build/app/outputs/flutter-apk/app-release.apk
```

## Design system

**Personalidad:** perfumería de lujo — cálido, elegante, nunca frío ni plano.

**Regla absoluta:** nunca hardcodear colores, tamaños ni radios. Siempre usar:
- `AppColors.*` — paleta terracota + dorado
- `AppTextStyles.*` — Cormorant Garamond (títulos/nombres) + sistema sans (body)
- `AppSpacing.*` — xs(4) sm(8) md(12) lg(16) xl(24) xxl(32)

**Colores clave:**
- Primary: `AppColors.primary` `#C8956C` terracota
- Acento: `AppColors.gold` `#C9A96E`
- Fondo: `AppColors.background` `#FAF5F0`
- Texto: `textPrimary` → `textSecondary` → `textMuted` → `textFaint`

**Patrones:**
- Cards: elevation 2, `radiusLg`, borde `primaryLight`
- Botones: `FilledButton` con `primary`, `radiusMd`
- Chips: pill shape (`radiusXxl`), fondo `primaryPale`
- Sin dark mode (light only, Material 3)

## Widgets reutilizables

Siempre usar estos antes de crear nuevos:

| Widget | Uso |
|---|---|
| `AppLoadingWidget` | Skeleton/loading en cualquier pantalla |
| `AppErrorWidget` | Estado de error con mensaje |
| `EmptyStateWidget` | Lista/resultado vacío |
| `PerfumeCard` | Card de perfume en catálogo/listados |
| `PerfumeImage` | Imagen de perfume con fallback |

## Helpers compartidos — usar antes de reimplementar

| Helper | Ubicación | Uso |
|---|---|---|
| `Perfume.stockEstado()` | `lib/models/perfume.dart` | esCritico/esBajo — usado en perfume_card y detalle_perfume_screen |
| `esCelularPeruValido()` | `lib/core/utils/validators.dart` | Validación celular — usado en nueva_cotizacion_provider y cotizacion_convertir_card |
| `AppErrorWidget` / `EmptyStateWidget` | `lib/widgets/common/` | No reimplementar por pantalla (ver Widgets reutilizables arriba) |
| `parsearCesta()` / `lineasCotizacion()` | `lib/models/cesta_parseada.dart` | Texto de items de cotización → `ItemCesta` (match por `[#ID]`, luego nombre) |
| `convertirCotizacionEnVenta()` / `BorradorVentaStore` | `lib/features/cotizaciones/providers/convertir_cotizacion_provider.dart` | Registro de venta desde cotización + borrador en disco — la card solo es UI |
| `mostrarEditarDatosVenta()` / `edicionVentaProvider` | `lib/features/ventas/widgets/editar_datos_venta_sheet.dart` + `ventas_provider.dart` | Corregir solo nombre y dirección de una orden (botón lápiz en Pendientes) |
| `parsearComprobanteShalom()` / `candidatasShalom()` / `aplicarLectura()` / `mensajeShalom()` | `lib/core/utils/comprobante_shalom.dart` | Texto OCR del comprobante → orden + código (siempre 4 letras/números, `validarCodigoShalom`); busca la venta pendiente por nombre + agencia (= dirección guardada), no por teléfono; `aplicarLectura` decide cómo quedan campos y venta tras cada foto. Orden = 9 dígitos (pegada a "CÓDIGO" se corta; gana la de la declaración si difieren); "CÓDIGO" sin C también vale. Lo que falte se completa con `unirPorFilas()` (texto rearmado por posición de las líneas en la foto) vía `completarCon()`; si la foto mide <1600 px de ancho (siempre con el escáner), `leerComprobanteShalom` lee también una copia ampliada a 2000 px y `combinarPasadas()` junta ambas: igual en las dos = confirmado, distinto = ámbar en el sheet. Código: alfabeto fijo de 13 caracteres `alfabetoCodigoShalom` (`379CDHJKMNPTW`, medido en 113 vouchers reales); `normalizarCodigoShalom` corrige I/1/\|→T, Z/2//→7, Y→9 (la O es ambigua: aviso con `avisoCodigoShalom`). Orden: el 9.º dígito va pegado a la C de "CÓDIGO"; si el OCR se lo come queda `ordenParcial` (8 dígitos) y el sheet pide el último. `ordenFueraDeRango()` compara con la orden más alta ya guardada (`UltimaOrdenShalomStore`, SharedPreferences; las órdenes suben 16k–270k/día) y pone ámbar si una cifra del medio salió mal. Una 3.ª pasada sobre la línea recortada se probó y empeora (repite el mismo error y lo "confirma"): no agregarla. Medir cambios del parser con `tool/eval_shalom_test.dart` + `herramientas/ocr_lab` (ML Kit en el celular sobre una carpeta de fotos; ver cabecera de cada archivo). Tests con vouchers reales anonimizados (Tarapoto/Cañete/Tumbes) en `test/comprobante_shalom_test.dart`: nunca poner ahí nombres/DNI/teléfonos reales (repo público) |
| `cambiarEstadoConDeshacer()` | `lib/features/ventas/widgets/cambio_estado_snackbar.dart` | Marcar Entregado/Anulado con snackbar "Deshacer" (API al cerrarse). Lo usan la tarjeta de Pendientes y el sheet Shalom ("Marcar como entregada al guardar"). Al pasar la app a segundo plano (`paused`, en `app.dart`) `confirmarTodas()` envía ya lo que espera y se cierra el snackbar; un `confirmar` repetido reusa la llamada en vuelo y `deshacer` con el API en vuelo no hace nada |
| `mostrarEnvioShalom()` / `envioShalomProvider` | `lib/features/ventas/widgets/envio_shalom_sheet.dart` + `providers/shalom_provider.dart` | Escanear comprobante (escáner de documentos ML Kit `escanearDocumentoShalom()` o cámara/galería; OCR ML Kit latino, en el celular), guardar orden/código/clave (`PUT /ventas/{id}/shalom`), foto por venta en la carpeta de la app y "Compartir" foto + mensaje |
| `traerDeShalomPro()` / `propuestasShalomPro()` / `jsLeerShalomPro` | `lib/features/ventas/screens/shalom_pro_screen.dart` + `lib/core/utils/shalom_pro.dart` | "Traer de Shalom Pro" en Pendientes: abre pro.shalom.pe/seguimientoenvios en `InAppWebView` (la usuaria inicia sesión a mano; nada de login automático ni trucos contra reCAPTCHA), el JS lee `.shipment-row` o, si no está, las tarjetas `.shipment-card` (las dos vistas van siempre en la página, una oculta; + "Ver detalle" para celular y destino, tope 60 s: en el celular despliega la tarjeta (secciones "Destinatario"/"Destino"), en escritorio abre el panel `.drawer__content`) y devuelve `{sesion, filas, envios}` → `lecturaDeShalomPro` (`mensajeLecturaVacia` distingue sesión cerrada / página cambiada / sin envíos; nunca arma orden o código con texto suelto) → `EnvioShalomPro` con orden/código exactos; `propuestasShalomPro` descarta órdenes ya guardadas (Pendientes + `ordenesShalomYaGuardadasProvider`: `OrdenesShalomGuardadasStore` del celular + últimas 300 filas de ventas, entregadas incluidas) y propone venta por nombre+agencia; lo elegido ("Seguir con N envíos") abre `TandaShalomProScreen` (`screens/tanda_shalom_pro_screen.dart` + `tandaShalomProProvider` en `providers/tanda_shalom_pro_provider.dart`): una clave del día para todas (se bloquea al guardar la primera), fotos de vouchers juntas (galería múltiple o escáner) que `emparejarFotos` (`core/utils/tanda_shalom_pro.dart`) ubica por orden exacta → a 1 dígito / 8 primeros → código, solo entre los envíos de la tanda; sin un único envío pregunta "¿De quién es este voucher?"; "Guardar todos" fila por fila (error por fila con Reintentar / "Guardar igual" si la orden está repetida), `entregarVariasConDeshacer` (un snackbar para todas) y luego "Enviar" por clienta (panel Compartir, foto + `mensajeShalom(agencia: agenciaDeShalomPro(destino))`: agencia de Shalom Pro primero, luego distrito, departamento). Al salir con envíos sin enviar avisa cuántos faltan. Un envío sin guardar se puede quitar de la tanda (X); la foto se cambia aun ya guardada (`cambiarFoto`: reemplaza la de la carpeta y queda por reenviar); emparejar a un dígito/8 primeros exige que el código leído no contradiga; una orden confirmada (el OCR puede repetir el mismo error en las dos pasadas) que no está en la tanda solo se ubica a un dígito con el mismo código. Lee sola al llegar a Seguimiento (y otra vez tras iniciar sesión si la página la pedía). El JS recibe `saltar` (`ordenesYaGuardadas` + órdenes ya en `detallesShalomProProvider`, caché en memoria de celular/destino que `conDetalleDe` vuelve a poner) y no abre "Ver detalle" de esas; avisa el avance por el handler `progresoShalomPro` ("Leyendo detalle n de total"); la página, atrás, recargar y el camión no responden mientras lee. El contador "faltan N" de Pendientes va en el botón de Shalom Pro. Selectores verificados con la página real guardada y en vivo en el celular (dic 2026; para revisar la página en vivo: compilar con `--dart-define=INSPECCIONAR_WEB=true` y conectar por `adb forward` a `webview_devtools_remote_<pid>`); si Shalom la cambia, la lectura da 0 filas y se avisa usar el escaneo. Seguridad/robustez del WebView: solo abre páginas principales https de `*.shalom.pe`/`*.shalom.com.pe` (`navegacionPermitidaShalomPro`), el JS solo se inyecta en `pro.shalom.pe` (`esPaginaShalomPro`), sin acceso a archivos/ubicación/permisos, error de carga propio con "Reintentar", WebView nuevo si su proceso se cae (`onRenderProcessGone`), menú "Cerrar sesión de Shalom Pro" (borra cookies y datos web). Pendientes + órdenes guardadas se precargan en paralelo al abrir la pantalla; cada lectura lleva id (`lectura`) y una nueva o `jsCortarLecturaShalomPro` corta la anterior. Tests con datos inventados en `test/shalom_pro_test.dart` y `test/tanda_shalom_pro*_test.dart` |
| `esperaAgradecer()` / `revisarRecogidos()` / `revisionShalomProvider` | `lib/core/utils/agradecer_cuando.dart` + `providers/agradecer_shalom_provider.dart` | Agradecer solo cuando toca: Motorizado desde el día siguiente a `fechaEntregado` (col R; sin ella se estima por fecha de venta: lun–vie +1, sáb/dom → lunes); Shalom cuando su orden ya no está en Seguimiento de Shalom Pro (`revisarEnShalomPro()` = `ShalomProScreen(revisarOrdenes:)`, JS con `sinDetalle` + `total` de los contadores; lectura dudosa o incompleta no marca nada, Seguimiento vacío pide confirmar). Recogidas (con el día en que se vieron recogidas) / en camino en SharedPreferences, podadas a las vigentes; "Revisar N pedidos" solo manda las aún no recogidas (`ordenesPorRevisar`). Antigüedad y vencidas (15+ días) cuentan desde que el cliente tiene el pedido (`antiguedadAgradecer`: entrega al motorizado / día de recogida / Shalom sin día de recogida → `Fecha_Entregado` / venta si no hay otro dato). Vencidas = solo entre las que ya tocan hoy (nunca omitir en lote un Shalom aún no recogido). `agradecerOrdenesProvider.espera` por idCompra; `agradecerVistaProvider` (`VistaAgradecer`) arma todo lo del grupo activo — grupo por defecto, "Para hoy" (más cerca de vencer primero, vencidas al final) / "Más adelante", vencidas del grupo, `porRevisar`, conteo por grupo — y la pantalla solo dibuja. El badge (`agradecerHoyConteoProvider`) cuenta solo las de hoy. "Enviar agradecimiento" solo marca Enviado si `abrirWhatsAppBusiness` devolvió true. Fechas cortas: `fechaCorta` / `cuandoConHora` en `core/utils/fecha_corta.dart`. `relojProvider` fija "hoy" en tests |
| `catalogoFiltradoProvider` | `lib/features/catalogo/providers/catalogo_filtro_provider.dart` | Filtro por marca + orden del catálogo, memoizado |
| `resolverFuente()` / `renderEtiqueta()` / `ImpresionController` / `NiimbotImpresora` | `lib/features/etiquetas/` | Etiquetas 40×12 mm para la Niimbot D11_H por BLE (`niim_blue_flutter`; tarea D110M_V4, densidad 3, umbral 140, 472×136 px, `rotarParaD11H` = dirección "left"; probado en la impresora real 2027-01-01). Fuente: imagen propia (celular) > Canva (`assets/etiquetas/canva/<id>.png`, mapeo en `herramientas/etiquetas/mapeo.csv`) > generada (logo `assets/etiquetas/logos/<slugMarca>.png` + Montserrat ExtraBold + franja `perfuteca.png`; marca arriba por defecto en `marcas.json`: Prada, Burberry, Gucci). Ajustes por perfume/marca en `AjustesEtiquetasStore` (SharedPreferences). Botón en `OrdenAgrupadaCard` (una por frasco = fila de venta), ficha del perfume y Marcas. La impresora acepta una sola conexión: la app de Niimbot debe estar cerrada; al salir de `EtiquetasScreen` la conexión sigue 2 min (`soltar()`: otro pedido enseguida no reconecta) y luego se suelta. Lote = `List<PedidoEtiquetas>` (`lote_etiquetas.dart`; ficha del perfume = pedido sin `idCompra`): `tramosLote` da un tramo por pedido con filas marcadas; con varios pedidos (botón "Etiquetas de N pedidos" del grupo activo en Pendientes, `_BotonEtiquetasGrupo`, con 2+ pedidos) la lógica del lote vive en `LoteEtiquetasController` (`lote_controller.dart`, `loteEtiquetasProvider` autoDispose.family por la lista de pedidos; la pantalla solo dibuja): imprime tramo por tramo; entre pedidos, con "Seguir solo entre pedidos" (⋮, `continuoEtiquetasProvider`, SharedPreferences `etiquetas_continuo`, prendido por defecto) cuenta `kSegundosContinuo` (5 s) con "Pausar" y sigue solo; apagado o en pausa: "Imprimir siguiente pedido" / "Terminar aquí" (apagarlo durante la cuenta la detiene). Mientras imprime prepara por adelantado el pedido siguiente (caché por perfume, se vacía al guardar un ajuste y al reintentar/empezar de nuevo; bits vía `prepararBitsProvider`, sobrescribible en tests); si falla preparar el siguiente antes de imprimirlo, vuelve a la pausa del anterior. Pantalla encendida mientras prepara/imprime/cuenta (`pantallaEncendidaProvider`, `wakelock_plus`; en tests, sobrescribir). Impresas por frasco: cada etiqueta que sale bien guarda en el momento (salir a mitad no las pierde) `claveFrasco` = `idCompra#filaSheet` en `etiquetasImpresasProvider` (SharedPreferences `etiquetas_impresas`; una clave vieja sin `#` vale por el pedido entero; podado en `PendientesScreen` contra `pendientesProvider` por `idCompraDeClave`); `pedidoImpreso` (todos sus frascos) da en la tarjeta "Etiquetas impresas" + "Reimprimir" y el "faltan" del botón del grupo; en el lote de varios solo arrancan marcados los frascos que faltan (`incluidasIniciales`). Filas numeradas por pedido en el orden en que salen con su estado (`estadoEtiqueta`); reintentar vuelve a preparar las etiquetas (toma lo editado); "La N sí salió" sigue sin repetirla; salir mientras imprime pide confirmar (termina la etiqueta en curso y no sigue). Avisos (`aviso_etiquetas.dart`): al volver de cada pedido `avisoAlTerminar` elige pedido listo (pausa) / lote listo (2+ etiquetas) / fallo, con tono de notificación (`flutter_ringtone_player`) + vibración distinta por tipo (`patronAviso`, paquete `vibration`); se apagan en ⋮ "Avisos con sonido" (`avisosEtiquetasActivosProvider`, SharedPreferences `etiquetas_avisos`). En tests, sobrescribir `avisoEtiquetasProvider`. Para etiquetas Canva nuevas: exportarlas, sumar filas a `mapeo.csv` y correr `herramientas/etiquetas/preparar_assets.py <carpeta> <catalogo.json>` (catálogo público: `GET /api/v1/catalogo/?limit=500`) |

Pantallas grandes (`nueva_cotizacion_screen`, `historico_tab`, `resumen_tab`, `agradecer_screen`, `pendientes_screen`, `tanda_shalom_pro_screen`, `envio_shalom_sheet`) están divididas con `part`/`part of` en subcarpetas homónimas (`nueva_cotizacion/`, `historico/`, `resumen/`, `agradecer/`, `pendientes/`, `tanda_shalom_pro/`, `envio_shalom/`): los widgets privados viven ahí. `ventas_provider.dart` igual: sus partes `ventas_provider/{historial,pendientes,agradecer}_provider.dart`; importar siempre `ventas_provider.dart`.

## Reglas
- No lógica de negocio en screens — va en providers o repositories
- Screens solo UI + llamadas a provider
- Modelos en `lib/models/`, no duplicar en features
- `setState`/lógica post-`await` siempre detrás de `if (!mounted) return` — bugs de crash por widget desmontado ya ocurrieron en cards dentro de ListView que se reordena
