# Etiquetas en lote: por frasco, continuo, por adelantado — diseño

Fecha: 2027-01-01. Sigue a `2027-01-02-etiquetas-varios-pedidos-design.md` (PR #68) y
`2027-01-02-etiquetas-avisos-design.md` (PR #69).

## Problema

Imprimiendo etiquetas de varios pedidos desde Pendientes:

1. Un pedido impreso a medias (frascos desmarcados, o error a mitad) queda como "✓ ya impresas" o no queda
   nada: la marca es por pedido entero y se pone solo al terminar el pedido.
2. Hay que tocar "Imprimir siguiente pedido" en cada pausa.
3. Cada pedido espera "Preparando etiquetas…" antes de empezar a imprimir.
4. Cada etiqueta tarda más de lo necesario entre una y otra.
5. En lotes largos la pantalla se apaga; la app pasa a segundo plano y el BLE puede cortarse.
6. `etiquetas_screen.dart` (629 líneas) guarda todo el estado del lote en el `State` del widget: difícil de
   probar sin montar la pantalla.

## Decisiones de la usuaria

- Recordar **por frasco** (no solo "pedido completo").
- Modo continuo: **5 s** de cuenta regresiva con "Pausar"; **prendido por defecto**; se apaga en ⋮.
- Velocidad: solo la alternativa segura (bajar el intervalo de consulta de estado), no multipágina.
- Al salir de la pantalla a mitad de impresión: **igual que hoy** (confirma; si sale, termina la etiqueta en
  curso y para).
- Fuera de alcance: etiqueta separadora con el nombre del cliente, copias en lote.

## Diseño

### A. Impresas por frasco

- Clave de frasco: `'$idCompra#$filaSheet'` (`VentaResponse.filaSheet`). Función `claveFrasco(idCompra, fila)`
  e `idCompraDeClave(clave)` (parte antes de `#`; una clave sin `#` es un `idCompra` entero).
- `perfumesParaEtiquetas` devuelve también `claves: List<String>` paralela a `perfumes` (solo ítems con
  perfume en catálogo).
- `PedidoEtiquetas` suma `claves: List<String>` (por defecto `const []` → sin claves: etiqueta suelta desde la
  ficha del perfume; no se guarda nada). `deOrden` las llena.
- `EtiquetasImpresasNotifier` (misma clave de SharedPreferences `etiquetas_impresas`, `Set<String>`):
  - `marcar(Iterable<String> claves)` agrega varias de una vez (una sola escritura).
  - `podar(vigentes)` conserva las claves cuyo `idCompraDeClave` esté en `vigentes`.
  - Compatibilidad: un valor viejo `'A'` (sin `#`) significa "todos los frascos de A".
- Funciones puras en `lote_etiquetas.dart`:
  - `frascoImpreso(Set<String> impresos, PedidoEtiquetas pedido, int fila)`: están impresos el `idCompra` del
    pedido (valor viejo) o la clave de esa fila.
  - `pedidoImpreso(Set<String> impresos, PedidoEtiquetas pedido)`: tiene frascos y todos impresos.
- `incluidasIniciales(pedidos, impresos)`: con un solo pedido, todas marcadas (igual que hoy); con varios,
  marcadas solo las filas cuyo frasco no está impreso.
- Cuándo se marca: **cada etiqueta que sale bien**, a medida que se imprime (el controlador sigue el avance y
  marca las claves desde `desde` hasta `hechas`), así salir de la pantalla a mitad no pierde las que ya
  salieron. "La N sí salió" marca además la N antes de seguir. Las copias (solo con una etiqueta) no cambian la clave.
- UI: encabezado de pedido "✓ ya impresas" solo si `pedidoImpreso` (con frascos pendientes no lleva texto: la casilla
  ya muestra qué falta). `_BotonEtiquetasGrupo` cuenta `faltan` con `pedidoImpreso`. `orden_card.dart`
  usa `pedidoImpreso` para el chip "Etiquetas impresas" / "Reimprimir".

### B. Modo continuo

- `continuoEtiquetasProvider`: `AsyncNotifier<bool>`, SharedPreferences `etiquetas_continuo`, por defecto
  `true` (mismo patrón que `avisosEtiquetasActivosProvider`, en `aviso_etiquetas.dart` o archivo propio).
- Al terminar un tramo con otros pendientes:
  - continuo prendido → estado `cuentaRegresiva = 5`; un `Timer.periodic(1 s)` baja a 0 y entonces llama a
    `siguientePedido()`. Barra: "Listo el pedido de Ana (2). Siguiente: Luis (1) en 5 s" + botón **Pausar**
    + "Terminar aquí".
  - "Pausar" (o continuo apagado) → pausa de hoy: "Imprimir siguiente pedido" / "Terminar aquí".
- Menú ⋮: `CheckedPopupMenuItem` "Seguir solo entre pedidos".
- Apagar "Seguir solo entre pedidos" durante la cuenta la detiene (igual que "Pausar").
- Si falla la preparación del pedido siguiente antes de imprimirlo, se vuelve a la pausa del pedido anterior
  (con aviso de fallo y el snackbar); "Imprimir siguiente pedido" lo reintenta.
- El aviso `pedidoListo` suena al terminar el tramo (antes de la cuenta), como hoy.
- El timer se cancela en pausar, terminar aquí, cambiar el lote y `dispose`.

### C. Preparar por adelantado

- El controlador guarda un caché `Map<Perfume, Future<List<int>>>` de bits monocromo.
- Al empezar a imprimir el tramo k, lanza (sin esperar) la preparación del tramo k+1.
- `_imprimir` del tramo usa el caché: si ya estaba, no hay "Preparando…".
- El caché se vacía cuando cambia `ajustesEtiquetasVersionProvider` (editar una etiqueta) y en
  "Reintentar" / "Empezar de nuevo" (hoy se re-prepara para tomar lo editado: se mantiene).
- Un error al preparar por adelantado no se muestra hasta que toque ese tramo (ahí sale el snackbar de hoy).

### D. Pantalla encendida

- Dependencia `wakelock_plus`. Interfaz `PantallaEncendida { Future<void> mantener(bool si); }` con
  `pantallaEncendidaProvider` (sobrescribible en tests).
- Encendida mientras: preparando, conectando, imprimiendo o en cuenta regresiva. Se libera en terminada,
  error, pausa, inactiva y al descartar el controlador. Errores del plugin se ignoran.

### E. Impresión más rápida (segura)

- `NiimbotImpresora._opciones.statusPollIntervalMs`: 300 → 200. Con 100 aparecía "Future already completed".
- Requiere prueba manual con la D11_H (lote de 5+ etiquetas). Si reaparece el error, volver a 300.

### F. Reorganizar el código

- Nuevo `lib/features/etiquetas/lote_controller.dart`:
  - `EstadoLote` (inmutable): `incluidas`, `copias`, `tramo`, `pausa` (`enum PausaLote { ninguna, cuenta,
    detenida }`), `segundos` (cuenta regresiva), `preparando`, `tocado`.
  - `LoteEtiquetasController extends StateNotifier<EstadoLote>`; recibe `pedidos`, `Ref`, y una función
    `PrepararBits = Future<List<int>> Function(Perfume)`.
  - Métodos: `alternarFila`, `alternarPedido`, `cambiarCopias`, `imprimirTodo`, `siguientePedido`, `pausar`,
    `reintentar`, `siSalio`, `empezarDeNuevo`, `terminarAqui`, `alCargarImpresos`.
  - Maneja `impresionControllerProvider` (sin cambios), avisos, marcado (A), continuo (B), caché (C) y
    pantalla (D).
  - Derivados calculados una vez por estado: `tramos`, `total` (número de etiquetas), `perfumesDe(tramo)`.
- `loteEtiquetasProvider`: `StateNotifierProvider.autoDispose.family<…, List<PedidoEtiquetas>>` (la pantalla
  pasa siempre la misma lista). autoDispose al salir → se corta como hoy.
- `prepararBitsProvider`: `Provider<PrepararBits>` que hoy usa `etiquetaImagenProvider` + `aMonocromo`
  (manteniendo vivo el provider autoDispose con `ref.listen`, como `usarProvider`).
- `etiquetas_screen.dart` queda de presentación: lee `EstadoLote` + `EstadoImpresion` y llama métodos. El
  snackbar de "No se pudo preparar la etiqueta de X" sale de un campo `errorPreparar` del estado que la
  pantalla escucha con `ref.listen`.

## Pruebas

- `test/lote_controller_test.dart` (nuevo, con `ProviderContainer`, impresora falsa, `PrepararBits` falso y
  `fakeAsync` para el timer): cuenta regresiva sigue sola a los 5 s; "Pausar" la detiene; continuo apagado
  → pausa de hoy; el tramo siguiente se prepara mientras imprime el actual; error en la 2 de 3 marca solo la
  1; "sí salió" marca la que falló; wakelock prendido al imprimir y apagado al terminar/pausar.
- `test/etiquetas_impresas_provider_test.dart`: `marcar` varias; `podar` con claves `A#5`; valor viejo `A`.
- `test/lote_etiquetas_test.dart`: claves de `deOrden`; `incluidasIniciales` por frasco; `pedidoImpreso` con
  clave vieja y con claves parciales.
- `test/etiquetas_screen_test.dart`: los 26 tests siguen pasando (se ajustan los que usan
  `'etiquetas_impresas': ['A']` solo si cambia el texto; el valor viejo sigue valiendo). Nuevos: menú
  "Seguir solo entre pedidos", barra con cuenta regresiva.
- `test/orden_card_etiquetas_test.dart`: chip con claves por frasco.

## Cómo llega a la app

Solo Flutter: merge del PR a `master` y recompilar el APK (`.\build_apk.ps1` + `adb install -r …`). Backend
sin cambios.
