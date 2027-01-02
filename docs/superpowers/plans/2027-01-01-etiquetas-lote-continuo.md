# Etiquetas en lote: por frasco, continuo, por adelantado — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Que imprimir etiquetas de varios pedidos recuerde cada frasco impreso, siga solo entre pedidos (cuenta de 5 s), prepare el siguiente pedido mientras imprime, mantenga la pantalla encendida, consulte la impresora más seguido, y que la lógica del lote salga de la pantalla a un controlador probado.

**Architecture:** Claves de frasco `idCompra#filaSheet` en `etiquetasImpresasProvider` (compatibles con las viejas `idCompra`). Nuevo `LoteEtiquetasController` (StateNotifier autoDispose.family por lista de pedidos) que orquesta el `ImpresionController` existente, marca frascos, avisa, lleva la cuenta regresiva, cachea bits preparados y prende/apaga la pantalla. `EtiquetasScreen` queda de presentación.

**Tech Stack:** Flutter, Riverpod 2.6 (`StateNotifier`, `AsyncNotifier`), `shared_preferences`, `wakelock_plus` (nuevo), `fake_async` (dev, nuevo), `niim_blue_flutter`.

Spec: `docs/superpowers/specs/2027-01-01-etiquetas-lote-continuo-design.md`.

Todos los comandos se corren desde `perfuteca_flutter/` (PowerShell). Rama: `feature/etiquetas-lote-continuo` (ya creada en la raíz). No commitear los 3 archivos `generated_plugin*` / `GeneratedPluginRegistrant.swift` que ya estaban modificados antes de empezar, salvo que `flutter pub add` los cambie por el plugin nuevo (Task 4).

---

## Mapa de archivos

| Archivo | Qué |
|---|---|
| `lib/features/etiquetas/etiquetas_orden.dart` | + `claveFrasco`, `idCompraDeClave`; `perfumesParaEtiquetas` devuelve `claves` |
| `lib/features/etiquetas/lote_etiquetas.dart` | `PedidoEtiquetas.claves`; `frascoImpreso`, `pedidoImpreso`; `incluidasIniciales` por frasco |
| `lib/features/etiquetas/providers/etiquetas_impresas_provider.dart` | `marcar(Iterable<String>)`, `podar` por `idCompraDeClave` |
| `lib/features/etiquetas/providers/continuo_etiquetas_provider.dart` | **nuevo**: preferencia "Seguir solo entre pedidos" + `kSegundosContinuo` |
| `lib/features/etiquetas/pantalla_encendida.dart` | **nuevo**: interfaz + `wakelock_plus` |
| `lib/features/etiquetas/providers/etiquetas_provider.dart` | + `PrepararBits`, `prepararBitsProvider` |
| `lib/features/etiquetas/lote_controller.dart` | **nuevo**: `EstadoLote`, `PausaLote`, `LoteEtiquetasController`, `loteEtiquetasProvider` |
| `lib/features/etiquetas/screens/etiquetas_screen.dart` | State de la pantalla reescrito sobre el controlador; widgets privados sin cambios |
| `lib/features/ventas/screens/pendientes_screen.dart` | `faltan` con `pedidoImpreso` |
| `lib/features/ventas/screens/pendientes/orden_card.dart` | chip "Etiquetas impresas" con `pedidoImpreso` |
| `lib/features/etiquetas/impresion/niimbot_impresora.dart` | `statusPollIntervalMs` 300 → 200 |
| `perfuteca_flutter/CLAUDE.md` | fila de etiquetas actualizada |
| Tests | `lote_etiquetas_test`, `etiquetas_impresas_provider_test`, `orden_card_etiquetas_test`, `continuo_etiquetas_provider_test` (nuevo), `preparar_bits_test` (nuevo), `lote_controller_test` (nuevo), `etiquetas_screen_test` |

---

### Task 1: Claves de frasco y "impreso" por frasco

**Files:**
- Modify: `lib/features/etiquetas/etiquetas_orden.dart` (archivo entero)
- Modify: `lib/features/etiquetas/lote_etiquetas.dart` (archivo entero)
- Test: `test/lote_etiquetas_test.dart`

- [ ] **Step 1: Write the failing tests** — agregar al final de `main()` en `test/lote_etiquetas_test.dart` (antes del `}` final):

```dart
  test('claveFrasco / idCompraDeClave (clave vieja sin # = pedido entero)', () {
    expect(claveFrasco('A', 5), 'A#5');
    expect(idCompraDeClave('A#5'), 'A');
    expect(idCompraDeClave('A'), 'A');
  });

  test('deOrden: una clave por frasco con perfume en catálogo (fila de la hoja)', () {
    final o = OrdenAgrupada(idCompra: 'A', items: const [
      VentaResponse(idCompra: 'A', idPerfume: '12', filaSheet: 5),
      VentaResponse(idCompra: 'A', idPerfume: '999', filaSheet: 6),
      VentaResponse(idCompra: 'A', idPerfume: '13', filaSheet: 7),
    ]);
    final p = PedidoEtiquetas.deOrden(o, {'12': _yara, '13': _habik});
    expect(p.perfumes, [_yara, _habik]);
    expect(p.claves, ['A#5', 'A#7']);
    expect(p.sinCatalogo, 1);
  });

  const a2 = PedidoEtiquetas(
      idCompra: 'A', cliente: 'Ana', perfumes: [_yara, _habik], claves: ['A#1', 'A#2']);
  const b2 = PedidoEtiquetas(idCompra: 'B', cliente: 'Luis', perfumes: [_yara], claves: ['B#3']);

  test('al abrir: con varios pedidos, solo los frascos que faltan van marcados', () {
    expect(incluidasIniciales([a2, b2], {'A#1'}), {(0, 1), (1, 0)});
  });

  test('pedidoImpreso: todas sus claves, o la clave vieja del pedido', () {
    expect(pedidoImpreso({'A#1'}, a2), isFalse);
    expect(pedidoImpreso({'A#1', 'A#2'}, a2), isTrue);
    expect(pedidoImpreso({'A'}, a2), isTrue);
    expect(pedidoImpreso({'A'}, const PedidoEtiquetas(perfumes: [_yara])), isFalse);
  });

  test('frascoImpreso por clave o por clave vieja', () {
    expect(frascoImpreso({'A#2'}, a2, 1), isTrue);
    expect(frascoImpreso({'A#2'}, a2, 0), isFalse);
    expect(frascoImpreso({'A'}, a2, 0), isTrue);
  });
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/lote_etiquetas_test.dart`
Expected: FAIL de compilación (`claveFrasco`, `claves`, `pedidoImpreso`, `frascoImpreso` no existen).

- [ ] **Step 3: Implement** — reemplazar `lib/features/etiquetas/etiquetas_orden.dart` entero:

```dart
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';

/// Clave de un frasco en "etiquetas impresas": su fila de venta en la hoja.
String claveFrasco(String idCompra, int filaSheet) => '$idCompra#$filaSheet';

/// `idCompra` de una clave de frasco. Una clave sin `#` (guardada antes de
/// recordar por frasco) ya es un `idCompra`: vale por el pedido entero.
String idCompraDeClave(String clave) {
  final i = clave.lastIndexOf('#');
  return i < 0 ? clave : clave.substring(0, i);
}

/// Un perfume por frasco (cada fila de venta es un frasco), con su clave
/// ([claveFrasco]). Los ítems cuyo perfume no está en el catálogo no tienen
/// etiqueta: se cuentan para avisar.
({List<Perfume> perfumes, List<String> claves, int sinCatalogo}) perfumesParaEtiquetas(
  OrdenAgrupada orden,
  Map<String, Perfume> perfumesMap,
) {
  final perfumes = <Perfume>[];
  final claves = <String>[];
  var sin = 0;
  for (final e in orden.itemsConNormId) {
    final p = perfumeDeItem(e, perfumesMap);
    if (p == null) {
      sin++;
    } else {
      perfumes.add(p);
      claves.add(claveFrasco(orden.idCompra, e.item.filaSheet));
    }
  }
  return (perfumes: perfumes, claves: claves, sinCatalogo: sin);
}
```

Reemplazar `lib/features/etiquetas/lote_etiquetas.dart` entero:

```dart
import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';

/// Un pedido del lote: un perfume por frasco. Sin [idCompra] = ficha del perfume.
class PedidoEtiquetas {
  const PedidoEtiquetas({
    this.idCompra,
    this.cliente,
    required this.perfumes,
    this.claves = const [],
    this.sinCatalogo = 0,
  });

  factory PedidoEtiquetas.deOrden(OrdenAgrupada o, Map<String, Perfume> perfumesMap) {
    final e = perfumesParaEtiquetas(o, perfumesMap);
    return PedidoEtiquetas(
        idCompra: o.idCompra,
        cliente: o.comprador,
        perfumes: e.perfumes,
        claves: e.claves,
        sinCatalogo: e.sinCatalogo);
  }

  final String? idCompra;
  final String? cliente;
  final List<Perfume> perfumes;

  /// Clave de cada frasco ([claveFrasco]), en paralelo a [perfumes]. Vacía =
  /// no se recuerda (etiqueta suelta desde la ficha del perfume).
  final List<String> claves;

  /// Frascos sin perfume en el catálogo (sin etiqueta).
  final int sinCatalogo;

  String get nombre {
    final c = cliente?.trim() ?? '';
    return c.isNotEmpty ? c : 'Pedido ${idCompra ?? ''}'.trim();
  }
}

/// Lo que sale seguido de un pedido: sus filas marcadas, en orden.
class TramoLote {
  const TramoLote(this.pedido, this.filas);
  final int pedido;
  final List<int> filas;
}

/// Un tramo por pedido con al menos una fila en [incluidas] ((pedido, fila)).
List<TramoLote> tramosLote(List<PedidoEtiquetas> pedidos, Set<(int, int)> incluidas) => [
      for (var p = 0; p < pedidos.length; p++)
        if (pedidos[p].perfumes.indexed.any((e) => incluidas.contains((p, e.$1))))
          TramoLote(p, [
            for (var f = 0; f < pedidos[p].perfumes.length; f++)
              if (incluidas.contains((p, f))) f,
          ]),
    ];

/// El frasco [fila] de [p] ya salió: su clave, o la clave vieja del pedido entero.
bool frascoImpreso(Set<String> impresos, PedidoEtiquetas p, int fila) =>
    (p.idCompra != null && impresos.contains(p.idCompra)) ||
    (fila < p.claves.length && impresos.contains(p.claves[fila]));

/// Todos los frascos de [p] ya salieron.
bool pedidoImpreso(Set<String> impresos, PedidoEtiquetas p) =>
    p.perfumes.isNotEmpty &&
    [for (var f = 0; f < p.perfumes.length; f++) f].every((f) => frascoImpreso(impresos, p, f));

/// Filas marcadas al abrir: todas; con varios pedidos, menos los frascos ya impresos.
Set<(int, int)> incluidasIniciales(List<PedidoEtiquetas> pedidos, Set<String> impresos) => {
      for (var p = 0; p < pedidos.length; p++)
        for (var f = 0; f < pedidos[p].perfumes.length; f++)
          if (pedidos.length == 1 || !frascoImpreso(impresos, pedidos[p], f)) (p, f),
    };

/// Pedidos con al menos una etiqueta, en el orden recibido.
List<PedidoEtiquetas> pedidosConEtiquetas(
        List<OrdenAgrupada> ordenes, Map<String, Perfume> perfumesMap) =>
    [
      for (final o in ordenes) PedidoEtiquetas.deOrden(o, perfumesMap),
    ].where((p) => p.perfumes.isNotEmpty).toList();
```

Agregar al import de `test/lote_etiquetas_test.dart`:

```dart
import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
```

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/lote_etiquetas_test.dart test/etiquetas_orden_test.dart`
Expected: PASS (todos, incluidos los 6 viejos).

- [ ] **Step 5: Commit**

```powershell
git add lib/features/etiquetas/etiquetas_orden.dart lib/features/etiquetas/lote_etiquetas.dart test/lote_etiquetas_test.dart
git commit -m "feat(flutter): claves de frasco para recordar etiquetas impresas

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: `etiquetasImpresasProvider` guarda claves de frasco

**Files:**
- Modify: `lib/features/etiquetas/providers/etiquetas_impresas_provider.dart` (archivo entero)
- Modify: `lib/features/etiquetas/screens/etiquetas_screen.dart:169-173` (`_terminoTramo`)
- Test: `test/etiquetas_impresas_provider_test.dart`, `test/etiquetas_screen_test.dart`

- [ ] **Step 1: Write the failing tests** — en `test/etiquetas_impresas_provider_test.dart`, cambiar `marcar('A')` por `marcar(['A'])` en el primer test y agregar al final de `main()`:

```dart
  test('marcar varias claves juntas, y dos seguidas sin esperar no se pisan', () async {
    final c = ProviderContainer();
    await c.read(etiquetasImpresasProvider.future);
    final n = c.read(etiquetasImpresasProvider.notifier);
    await n.marcar(['A#1', 'A#2']);
    final f1 = n.marcar(['B#3']);
    final f2 = n.marcar(['B#4']);
    await Future.wait([f1, f2]);
    expect(c.read(etiquetasImpresasProvider).value, {'A#1', 'A#2', 'B#3', 'B#4'});
  });

  test('podar mira el pedido de cada clave (y conserva claves viejas vigentes)', () async {
    SharedPreferences.setMockInitialValues({
      'etiquetas_impresas': ['A#1', 'B#2', 'C']
    });
    final c = ProviderContainer();
    await c.read(etiquetasImpresasProvider.notifier).podar({'B', 'C'});
    expect(c.read(etiquetasImpresasProvider).value, {'B#2', 'C'});
  });
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/etiquetas_impresas_provider_test.dart`
Expected: FAIL (`marcar` espera `String`; `podar` borra `B#2`).

- [ ] **Step 3: Implement** — reemplazar `lib/features/etiquetas/providers/etiquetas_impresas_provider.dart` entero:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Frascos con su etiqueta ya impresa ([claveFrasco]; una clave sin `#` es un
/// pedido entero, guardado antes de recordar por frasco). Solo en el celular.
class EtiquetasImpresasNotifier extends AsyncNotifier<Set<String>> {
  static const _k = 'etiquetas_impresas';

  @override
  Future<Set<String>> build() async =>
      ((await SharedPreferences.getInstance()).getStringList(_k) ?? const <String>[]).toSet();

  Future<void> marcar(Iterable<String> claves) async {
    await future;
    // El estado, no el future: otra marca pudo entrar mientras esperaba.
    final actual = state.requireValue;
    final nuevo = {...actual, ...claves};
    if (nuevo.length == actual.length) return;
    await _guardar(nuevo);
  }

  /// Quita las de pedidos que ya no están en Pendientes (entregados o anulados).
  Future<void> podar(Set<String> vigentes) async {
    await future;
    final actual = state.requireValue;
    final quedan = {
      for (final c in actual)
        if (vigentes.contains(idCompraDeClave(c))) c,
    };
    if (quedan.length == actual.length) return;
    await _guardar(quedan);
  }

  Future<void> _guardar(Set<String> ids) async {
    state = AsyncData(ids);
    await (await SharedPreferences.getInstance()).setStringList(_k, ids.toList()..sort());
  }
}

final etiquetasImpresasProvider =
    AsyncNotifierProvider<EtiquetasImpresasNotifier, Set<String>>(EtiquetasImpresasNotifier.new);
```

En `lib/features/etiquetas/screens/etiquetas_screen.dart`, reemplazar `_terminoTramo` (provisorio; la Task 7 lo reescribe):

```dart
  void _terminoTramo(List<TramoLote> tramos) {
    final t = tramos[_tramo];
    final claves = _pedidos[t.pedido].claves;
    if (claves.isNotEmpty) {
      ref.read(etiquetasImpresasProvider.notifier).marcar([for (final f in t.filas) claves[f]]);
    }
    if (_tramo + 1 < tramos.length) setState(() => _enPausa = true);
  }
```

En `test/etiquetas_screen_test.dart`, dar claves a los pedidos de prueba:

```dart
const _ana = PedidoEtiquetas(
    idCompra: 'A', cliente: 'Ana', perfumes: [yara, habik], claves: ['A#2', 'A#3']);
const _luis = PedidoEtiquetas(idCompra: 'B', cliente: 'Luis', perfumes: [yara], claves: ['B#4']);
```

y en los tests `'"Terminar aquí" no imprime el siguiente y marca solo el primero'` y `'un solo pedido: al terminar lo marca impreso, sin pausa'` cambiar `['A']` por `['A#2', 'A#3']`.

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/etiquetas_impresas_provider_test.dart test/etiquetas_screen_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```powershell
git add lib/features/etiquetas/providers/etiquetas_impresas_provider.dart lib/features/etiquetas/screens/etiquetas_screen.dart test/etiquetas_impresas_provider_test.dart test/etiquetas_screen_test.dart
git commit -m "feat(flutter): guardar etiquetas impresas por frasco

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Pendientes, tarjeta y encabezado usan `pedidoImpreso`

**Files:**
- Modify: `lib/features/ventas/screens/pendientes_screen.dart` (`_BotonEtiquetasGrupo.build`)
- Modify: `lib/features/ventas/screens/pendientes/orden_card.dart:416-420`
- Modify: `lib/features/etiquetas/screens/etiquetas_screen.dart:249` (`yaImpreso:`)
- Test: `test/orden_card_etiquetas_test.dart`

- [ ] **Step 1: Write the failing test** — en `test/orden_card_etiquetas_test.dart`, dar fila a los ítems de `_pump`:

```dart
  final orden = OrdenAgrupada(idCompra: 'C1', items: const [
    VentaResponse(idCompra: 'C1', idPerfume: '12.0', mlVendido: 5, filaSheet: 2),
    VentaResponse(idCompra: 'C1', idPerfume: '12', mlVendido: 10, filaSheet: 3),
    VentaResponse(idCompra: 'C1', idPerfume: '999', mlVendido: 5, filaSheet: 4),
  ]);
```

y agregar al final de `main()`:

```dart
  testWidgets('con un solo frasco impreso no se muestra "Etiquetas impresas"', (tester) async {
    SharedPreferences.setMockInitialValues({'etiquetas_impresas': ['C1#2']});
    await _pump(tester, {'12': _yara});
    await tester.pumpAndSettle();
    expect(find.text('Etiquetas impresas'), findsNothing);
    expect(find.text('Etiquetas (2)'), findsOneWidget);
  });

  testWidgets('con todos sus frascos impresos: chip y "Reimprimir"', (tester) async {
    SharedPreferences.setMockInitialValues({'etiquetas_impresas': ['C1#2', 'C1#3']});
    await _pump(tester, {'12': _yara});
    await tester.pumpAndSettle();
    expect(find.text('Etiquetas impresas'), findsOneWidget);
    expect(find.text('Reimprimir etiquetas (2)'), findsOneWidget);
  });
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/orden_card_etiquetas_test.dart`
Expected: FAIL en el test de "todos sus frascos" (el chip busca `'C1'`).

- [ ] **Step 3: Implement**

`orden_card.dart`, reemplazar el cálculo de `impresa`:

```dart
                  final impresa = pedidoImpreso(
                      ref.watch(etiquetasImpresasProvider).valueOrNull ?? const <String>{},
                      PedidoEtiquetas.deOrden(orden, widget.perfumesMap));
```

(`orden_card.dart` es `part of` `pendientes_screen.dart`, que ya importa `lote_etiquetas.dart`: no hace falta import nuevo.)

`pendientes_screen.dart`, en `_BotonEtiquetasGrupo.build`:

```dart
    final faltan = pedidos.where((p) => !pedidoImpreso(impresos, p)).length;
```

`etiquetas_screen.dart`, en el `_EncabezadoPedido(...)`:

```dart
          yaImpreso: pedidoImpreso(impresos, pedido),
```

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/orden_card_etiquetas_test.dart test/etiquetas_screen_test.dart`
Expected: PASS (el test viejo con `['C1']` sigue pasando: clave vieja = pedido entero).

- [ ] **Step 5: Commit**

```powershell
git add lib/features/ventas/screens/pendientes_screen.dart lib/features/ventas/screens/pendientes/orden_card.dart lib/features/etiquetas/screens/etiquetas_screen.dart test/orden_card_etiquetas_test.dart
git commit -m "feat(flutter): pedido impreso solo si salieron todos sus frascos

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Preferencia "Seguir solo entre pedidos" y pantalla encendida

**Files:**
- Modify: `pubspec.yaml` (vía `flutter pub add`)
- Create: `lib/features/etiquetas/providers/continuo_etiquetas_provider.dart`
- Create: `lib/features/etiquetas/pantalla_encendida.dart`
- Test: `test/continuo_etiquetas_provider_test.dart`

- [ ] **Step 1: Agregar dependencias**

Run:
```powershell
flutter pub add wakelock_plus
flutter pub add --dev fake_async
```
Expected: `Changed N dependencies!`. Si `wakelock_plus` no resuelve con las versiones actuales, usar la versión que pub sugiera (`flutter pub add wakelock_plus:<versión>`). Android no necesita permiso (usa `FLAG_KEEP_SCREEN_ON`).

- [ ] **Step 2: Write the failing test** — crear `test/continuo_etiquetas_provider_test.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/providers/continuo_etiquetas_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('prendido por defecto', () async {
    expect(await ProviderContainer().read(continuoEtiquetasProvider.future), isTrue);
  });

  test('cambiar lo guarda', () async {
    final c = ProviderContainer();
    await c.read(continuoEtiquetasProvider.future);
    await c.read(continuoEtiquetasProvider.notifier).cambiar(false);
    expect(c.read(continuoEtiquetasProvider).value, isFalse);
    expect(await ProviderContainer().read(continuoEtiquetasProvider.future), isFalse);
  });
}
```

- [ ] **Step 3: Run to verify it fails**

Run: `flutter test test/continuo_etiquetas_provider_test.dart`
Expected: FAIL (archivo no existe).

- [ ] **Step 4: Implement** — crear `lib/features/etiquetas/providers/continuo_etiquetas_provider.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Segundos entre un pedido y el siguiente en modo continuo.
const kSegundosContinuo = 5;

/// "Seguir solo entre pedidos" del menú de etiquetas; prendido por defecto.
class ContinuoEtiquetasNotifier extends AsyncNotifier<bool> {
  static const _k = 'etiquetas_continuo';

  @override
  Future<bool> build() async => (await SharedPreferences.getInstance()).getBool(_k) ?? true;

  Future<void> cambiar(bool continuo) async {
    state = AsyncData(continuo);
    await (await SharedPreferences.getInstance()).setBool(_k, continuo);
  }
}

final continuoEtiquetasProvider =
    AsyncNotifierProvider<ContinuoEtiquetasNotifier, bool>(ContinuoEtiquetasNotifier.new);
```

Crear `lib/features/etiquetas/pantalla_encendida.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Que la pantalla no se apague mientras sale un lote largo (apagada, la app
/// pasa a segundo plano y el Bluetooth puede cortarse).
abstract class PantallaEncendida {
  Future<void> mantener(bool encendida);
}

class PantallaWakelock implements PantallaEncendida {
  @override
  Future<void> mantener(bool encendida) async {
    try {
      await WakelockPlus.toggle(enable: encendida);
    } catch (_) {}
  }
}

final pantallaEncendidaProvider = Provider<PantallaEncendida>((ref) => PantallaWakelock());
```

- [ ] **Step 5: Run to verify it passes**

Run: `flutter test test/continuo_etiquetas_provider_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit** (incluir los archivos de plugins generados solo si `git diff` muestra líneas de `wakelock_plus` en ellos; si solo tienen los cambios viejos, dejarlos fuera)

```powershell
git add pubspec.yaml pubspec.lock lib/features/etiquetas/providers/continuo_etiquetas_provider.dart lib/features/etiquetas/pantalla_encendida.dart test/continuo_etiquetas_provider_test.dart
git commit -m "feat(flutter): preferencia de lote continuo y pantalla encendida

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: `prepararBitsProvider`

**Files:**
- Modify: `lib/features/etiquetas/providers/etiquetas_provider.dart` (agregar al final)
- Test: `test/preparar_bits_test.dart`

- [ ] **Step 1: Write the failing test** — crear `test/preparar_bits_test.dart`:

```dart
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/models/perfume.dart';

Future<ui.Image> _negra() {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(const ui.Rect.fromLTWH(0, 0, 472, 136),
      ui.Paint()..color = const ui.Color(0xFF000000));
  return rec.endRecording().toImage(472, 136);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('prepararBits da los bits monocromo de la etiqueta del perfume', () async {
    final img = await _negra();
    final c = ProviderContainer(overrides: [
      etiquetaImagenProvider.overrideWith((ref, p) async => img),
    ]);
    final bits = await c.read(prepararBitsProvider)(
        const Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara'));
    expect(bits.length, kAnchoEtiqueta * kAltoEtiqueta);
    expect(bits.every((b) => b == 1), isTrue);
  });
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/preparar_bits_test.dart`
Expected: FAIL (`prepararBitsProvider` no existe).

- [ ] **Step 3: Implement** — agregar al final de `lib/features/etiquetas/providers/etiquetas_provider.dart`:

```dart
/// Bits monocromo de la etiqueta de un perfume, con sus ajustes guardados.
typedef PrepararBits = Future<List<int>> Function(Perfume perfume);

/// Lo usa el lote; en tests se sobrescribe con uno falso.
final prepararBitsProvider = Provider<PrepararBits>((ref) => (perfume) async {
      // listen (no read): el provider autoDispose no se libera a mitad.
      final sub = ref.listen(etiquetaImagenProvider(perfume).future, (_, __) {});
      try {
        return aMonocromo(await sub.read());
      } finally {
        sub.close();
      }
    });
```

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/preparar_bits_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```powershell
git add lib/features/etiquetas/providers/etiquetas_provider.dart test/preparar_bits_test.dart
git commit -m "feat(flutter): provider para preparar los bits de una etiqueta

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: `LoteEtiquetasController`

**Files:**
- Create: `lib/features/etiquetas/lote_controller.dart`
- Test: `test/lote_controller_test.dart`

- [ ] **Step 1: Write the failing tests** — crear `test/lote_controller_test.dart`:

```dart
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/aviso_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/lote_controller.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/pantalla_encendida.dart';
import 'package:perfuteca/features/etiquetas/providers/continuo_etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Imp implements ImpresoraEtiquetas {
  _Imp({this.fallarEn});
  int? fallarEn;
  final impresas = <int>[];
  @override
  Future<void> conectar() async {}
  @override
  Future<void> imprimirUna(EtiquetaBits e) async {
    if (e.indice == fallarEn) {
      fallarEn = null;
      throw const ImpresoraException('Sin etiquetas');
    }
    impresas.add(e.indice);
  }

  @override
  Future<void> desconectar() async {}
  @override
  void soltar() {}
}

class _Pantalla implements PantallaEncendida {
  final cambios = <bool>[];
  @override
  Future<void> mantener(bool encendida) async => cambios.add(encendida);
}

class _Avisos implements AvisoEtiquetas {
  final tipos = <TipoAviso>[];
  @override
  Future<void> avisar(TipoAviso tipo) async => tipos.add(tipo);
}

const _yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');
const _habik = Perfume(idPerfume: '13', marca: 'Lattafa', nombre: 'Habik');
const _oud = Perfume(idPerfume: '14', marca: 'Lattafa', nombre: 'Oud');
const _ana = PedidoEtiquetas(
    idCompra: 'A', cliente: 'Ana', perfumes: [_yara, _habik], claves: ['A#2', 'A#3']);
const _luis = PedidoEtiquetas(idCompra: 'B', cliente: 'Luis', perfumes: [_oud], claves: ['B#4']);
const _dos = [_ana, _luis];
const _solo = [_ana];

class _Lote {
  _Lote(this.c, this.pedidos, this.preparados, this.pantalla, this.avisos);
  final ProviderContainer c;
  final List<PedidoEtiquetas> pedidos;
  final List<Perfume> preparados;
  final _Pantalla pantalla;
  final _Avisos avisos;
  LoteEtiquetasController get ctrl => c.read(loteEtiquetasProvider(pedidos).notifier);
  EstadoLote get estado => c.read(loteEtiquetasProvider(pedidos));
  Set<String> get impresos => c.read(etiquetasImpresasProvider).value ?? const {};
}

_Lote _crear(FakeAsync async, _Imp imp, List<PedidoEtiquetas> pedidos,
    {bool continuo = true, List<String> impresos = const []}) {
  SharedPreferences.setMockInitialValues({
    'etiquetas_continuo': continuo,
    'etiquetas_impresas': impresos,
    'etiquetas_avisos': true,
  });
  final preparados = <Perfume>[];
  final pantalla = _Pantalla();
  final avisos = _Avisos();
  final c = ProviderContainer(overrides: [
    prepararBitsProvider.overrideWithValue((p) async {
      preparados.add(p);
      return const [0];
    }),
    impresoraEtiquetasProvider.overrideWithValue(imp),
    impresionControllerProvider.overrideWith((ref) => ImpresionController(imp)),
    avisoEtiquetasProvider.overrideWithValue(avisos),
    pantallaEncendidaProvider.overrideWithValue(pantalla),
  ]);
  c.read(etiquetasImpresasProvider.future);
  c.read(continuoEtiquetasProvider.future);
  c.read(avisosEtiquetasActivosProvider.future);
  async.flushMicrotasks();
  c.listen(loteEtiquetasProvider(pedidos), (_, __) {}); // como la pantalla
  return _Lote(c, pedidos, preparados, pantalla, avisos);
}

void main() {
  test('continuo: al terminar un pedido cuenta 5 s y sigue solo', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(imp.impresas, [0, 1]);
      expect(l.estado.pausa, PausaLote.cuenta);
      expect(l.estado.segundos, kSegundosContinuo);
      expect(l.avisos.tipos, [TipoAviso.pedidoListo]);

      async.elapse(const Duration(seconds: 4));
      expect(l.estado.segundos, 1);
      expect(imp.impresas, [0, 1]);

      async.elapse(const Duration(seconds: 1));
      async.flushMicrotasks();
      expect(imp.impresas, [0, 1, 0]);
      expect(l.estado.tramo, 1);
      expect(l.estado.pausa, PausaLote.ninguna);
      l.c.dispose();
    });
  });

  test('Pausar detiene la cuenta; "siguiente" sigue a mano', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.ctrl.pausar();
      async.elapse(const Duration(seconds: 10));
      expect(imp.impresas, [0, 1]);
      expect(l.estado.pausa, PausaLote.detenida);

      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(imp.impresas, [0, 1, 0]);
      l.c.dispose();
    });
  });

  test('continuo apagado: pausa como antes', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.estado.pausa, PausaLote.detenida);
      async.elapse(const Duration(seconds: 10));
      expect(imp.impresas, [0, 1]);
      l.c.dispose();
    });
  });

  test('"Terminar aquí" en la cuenta no imprime el siguiente', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.ctrl.terminarAqui();
      async.elapse(const Duration(seconds: 10));
      expect(imp.impresas, [0, 1]);
      expect(l.estado.tramo, 0);
      expect(l.estado.pausa, PausaLote.ninguna);
      l.c.dispose();
    });
  });

  test('salir en la cuenta no imprime el siguiente', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.c.dispose();
      async.elapse(const Duration(seconds: 10));
      expect(imp.impresas, [0, 1]);
    });
  });

  test('prepara el pedido siguiente mientras imprime el actual', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.preparados, [_yara, _habik, _oud]);
      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(l.preparados, [_yara, _habik, _oud]); // Oud ya estaba lista
      l.c.dispose();
    });
  });

  test('reintentar vuelve a preparar (toma lo editado)', () {
    fakeAsync((async) {
      final imp = _Imp(fallarEn: 1);
      final l = _crear(async, imp, _solo);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.preparados.length, 2);
      l.ctrl.reintentar();
      async.flushMicrotasks();
      expect(l.preparados.length, 4);
      expect(imp.impresas, [0, 1]);
      l.c.dispose();
    });
  });

  test('olvidarPreparadas (se editó una etiqueta) hace preparar de nuevo', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.ctrl.olvidarPreparadas();
      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(l.preparados, [_yara, _habik, _oud, _oud]);
      l.c.dispose();
    });
  });

  test('marca cada frasco que sale, aunque después falle otro', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(fallarEn: 1), _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.impresos, {'A#2'});

      l.ctrl.siSalio(); // la 2 sí salió
      async.flushMicrotasks();
      expect(l.impresos, {'A#2', 'A#3'});

      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(l.impresos, {'A#2', 'A#3', 'B#4'});
      l.c.dispose();
    });
  });

  test('al abrir con varios pedidos, solo vienen marcados los frascos que faltan', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos, impresos: ['A#2']);
      expect(l.estado.incluidas, {(0, 1), (1, 0)});
      expect(l.estado.total, 2);
      l.c.dispose();
    });
  });

  test('error al preparar: mensaje y no imprime', () {
    fakeAsync((async) {
      SharedPreferences.setMockInitialValues({});
      final imp = _Imp();
      final c = ProviderContainer(overrides: [
        prepararBitsProvider.overrideWithValue(
            (p) async => p == _habik ? throw StateError('sin fuente') : const [0]),
        impresoraEtiquetasProvider.overrideWithValue(imp),
        impresionControllerProvider.overrideWith((ref) => ImpresionController(imp)),
        avisoEtiquetasProvider.overrideWithValue(_Avisos()),
        pantallaEncendidaProvider.overrideWithValue(_Pantalla()),
      ]);
      c.listen(loteEtiquetasProvider(_solo), (_, __) {});
      c.read(loteEtiquetasProvider(_solo).notifier).imprimirTodo();
      async.flushMicrotasks();
      final e = c.read(loteEtiquetasProvider(_solo));
      expect(e.errorPreparar, contains('No se pudo preparar la etiqueta de Habik'));
      expect(e.preparando, isFalse);
      expect(imp.impresas, isEmpty);
      c.dispose();
    });
  });

  test('pantalla encendida al imprimir y en la cuenta; se apaga al pausar y al terminar', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.pantalla.cambios.first, isTrue);
      expect(l.pantalla.cambios.last, isTrue); // en la cuenta
      l.ctrl.pausar();
      expect(l.pantalla.cambios.last, isFalse);
      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(l.pantalla.cambios.last, isFalse); // terminó todo
      l.c.dispose();
    });
  });

  test('con la selección bloqueada (en pausa) no se cambia el lote', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.ctrl.alternarFila(1, 0, false);
      expect(l.estado.incluidas, {(0, 0), (0, 1), (1, 0)});
      l.c.dispose();
    });
  });

  test('copias solo con una etiqueta; total las cuenta', () {
    fakeAsync((async) {
      const una = [PedidoEtiquetas(perfumes: [_yara])];
      final imp = _Imp();
      final l = _crear(async, imp, una);
      l.ctrl.cambiarCopias(2);
      expect(l.estado.copias, 3);
      expect(l.estado.total, 3);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(imp.impresas, [0, 1, 2]);
      expect(l.impresos, isEmpty); // sin claves: no se recuerda
      l.c.dispose();
    });
  });
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/lote_controller_test.dart`
Expected: FAIL de compilación (`lote_controller.dart` no existe).

- [ ] **Step 3: Implement** — crear `lib/features/etiquetas/lote_controller.dart`:

```dart
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/etiquetas/aviso_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/pantalla_encendida.dart';
import 'package:perfuteca/features/etiquetas/providers/continuo_etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/models/perfume.dart';

/// Entre pedidos: sin pausa, contando para seguir solo, o detenida a mano.
enum PausaLote { ninguna, cuenta, detenida }

class EstadoLote {
  const EstadoLote({
    this.incluidas = const {},
    this.tramos = const [],
    this.total = 0,
    this.copias = 1,
    this.tramo = 0,
    this.pausa = PausaLote.ninguna,
    this.segundos = 0,
    this.preparando = false,
    this.tocado = false,
    this.errorPreparar,
  });

  /// Filas marcadas: (pedido, fila).
  final Set<(int, int)> incluidas;

  /// Un tramo por pedido con filas marcadas (sale de [incluidas]).
  final List<TramoLote> tramos;

  /// Etiquetas que salen en total (con copias).
  final int total;

  /// Copias (solo con una sola etiqueta en el lote).
  final int copias;

  /// Tramo que se imprime o se imprimió último.
  final int tramo;
  final PausaLote pausa;

  /// Segundos que faltan en la cuenta ([PausaLote.cuenta]).
  final int segundos;

  /// Pasando las etiquetas a bits (antes de que la impresora conecte).
  final bool preparando;

  /// La usuaria ya cambió la selección (no rehacerla al cargar los impresos).
  final bool tocado;

  /// "No se pudo preparar la etiqueta de X: …"; solo en el estado que lo trae.
  final String? errorPreparar;

  EstadoLote copyWith({
    Set<(int, int)>? incluidas,
    List<TramoLote>? tramos,
    int? total,
    int? copias,
    int? tramo,
    PausaLote? pausa,
    int? segundos,
    bool? preparando,
    bool? tocado,
    String? errorPreparar,
  }) =>
      EstadoLote(
        incluidas: incluidas ?? this.incluidas,
        tramos: tramos ?? this.tramos,
        total: total ?? this.total,
        copias: copias ?? this.copias,
        tramo: tramo ?? this.tramo,
        pausa: pausa ?? this.pausa,
        segundos: segundos ?? this.segundos,
        preparando: preparando ?? this.preparando,
        tocado: tocado ?? this.tocado,
        errorPreparar: errorPreparar,
      );
}

class _FalloPreparar implements Exception {
  const _FalloPreparar(this.perfume, this.error);
  final Perfume perfume;
  final Object error;
}

/// Un lote de etiquetas, pedido por pedido: selección, preparación (con el
/// pedido siguiente por adelantado), impresión, marcas de frasco impreso,
/// avisos, cuenta regresiva entre pedidos y pantalla encendida.
class LoteEtiquetasController extends StateNotifier<EstadoLote> {
  LoteEtiquetasController(
    this._ref,
    this.pedidos, {
    required PrepararBits preparar,
    required PantallaEncendida pantalla,
  })  : _preparar = preparar,
        _pantalla = pantalla,
        unaSola = pedidos.fold(0, (s, p) => s + p.perfumes.length) == 1,
        super(const EstadoLote()) {
    final impresos = _ref.read(etiquetasImpresasProvider).valueOrNull;
    _seleccion(incluidasIniciales(pedidos, impresos ?? const {}));
    if (impresos == null && varios) {
      _ref.read(etiquetasImpresasProvider.future).then((s) {
        if (!mounted || state.tocado) return;
        _seleccion(incluidasIniciales(pedidos, s));
      }, onError: (_) {});
    }
  }

  final Ref _ref;
  final List<PedidoEtiquetas> pedidos;
  final PrepararBits _preparar;
  final PantallaEncendida _pantalla;

  /// Una sola etiqueta en todo el lote: se puede pedir copias.
  final bool unaSola;
  bool get varios => pedidos.length > 1;

  final _preparadas = <Perfume, Future<List<int>>>{};
  Timer? _cuenta;
  bool _pantallaActiva = false;

  ImpresionController get _impresion => _ref.read(impresionControllerProvider.notifier);
  EstadoImpresion get _estadoImpresion => _ref.read(impresionControllerProvider);

  /// Preparando, conectando o imprimiendo.
  bool get ocupado => state.preparando || _impresion.ocupado;

  /// No se puede cambiar la selección: ocupado, entre pedidos o tras un error.
  bool get bloqueado =>
      ocupado ||
      state.pausa != PausaLote.ninguna ||
      _estadoImpresion.fase == FaseImpresion.error;

  PedidoEtiquetas? get pedidoActual =>
      state.tramo < state.tramos.length ? pedidos[state.tramos[state.tramo].pedido] : null;

  int get _porFila => unaSola ? state.copias : 1;

  /// Lo que sale en el tramo [t], en orden (con copias).
  List<Perfume> perfumesDe(TramoLote t) => [
        for (final f in t.filas)
          for (var c = 0; c < _porFila; c++) pedidos[t.pedido].perfumes[f],
      ];

  /// Clave de frasco de cada etiqueta de [t] (vacía si el pedido no tiene).
  List<String> clavesDe(TramoLote t) {
    final claves = pedidos[t.pedido].claves;
    if (claves.isEmpty) return const [];
    return [
      for (final f in t.filas)
        for (var c = 0; c < _porFila; c++) claves[f],
    ];
  }

  @override
  set state(EstadoLote value) {
    super.state = value;
    _actualizarPantalla();
  }

  // ── Selección ──────────────────────────────────────────────────────────────

  void alternarFila(int pedido, int fila, bool incluir) {
    if (bloqueado) return;
    final s = {...state.incluidas};
    incluir ? s.add((pedido, fila)) : s.remove((pedido, fila));
    _cambiarLote(s);
  }

  /// Casilla del pedido: si estaban todas, las quita; si no, las pone.
  void alternarPedido(int pedido) {
    if (bloqueado) return;
    final n = pedidos[pedido].perfumes.length;
    final todas = [for (var f = 0; f < n; f++) f].every((f) => state.incluidas.contains((pedido, f)));
    final s = {...state.incluidas};
    for (var f = 0; f < n; f++) {
      todas ? s.remove((pedido, f)) : s.add((pedido, f));
    }
    _cambiarLote(s);
  }

  void cambiarCopias(int delta) {
    if (bloqueado || !unaSola) return;
    final c = state.copias + delta;
    if (c < 1) return;
    _cambiarLote(state.incluidas, copias: c);
  }

  void _cambiarLote(Set<(int, int)> incluidas, {int? copias}) {
    state = state.copyWith(tocado: true);
    _seleccion(incluidas, copias: copias);
    _alInicio();
  }

  void _seleccion(Set<(int, int)> incluidas, {int? copias}) {
    final c = copias ?? state.copias;
    final tramos = tramosLote(pedidos, incluidas);
    final porFila = unaSola ? c : 1;
    state = state.copyWith(
      incluidas: incluidas,
      copias: c,
      tramos: tramos,
      total: tramos.fold<int>(0, (s, t) => s + t.filas.length * porFila),
    );
  }

  /// Vuelve al primer pedido sin marcas de "impresa".
  void _alInicio() {
    _cancelarCuenta();
    state = state.copyWith(tramo: 0, pausa: PausaLote.ninguna);
    _impresion.reiniciar();
  }

  // ── Impresión ──────────────────────────────────────────────────────────────

  Future<void> imprimirTodo() async {
    if (ocupado) return;
    state = state.copyWith(tocado: true); // los impresos que lleguen tarde ya no cambian la selección
    _alInicio();
    await _imprimirTramo();
  }

  Future<void> siguientePedido() async {
    _cancelarCuenta();
    if (ocupado || state.tramo + 1 >= state.tramos.length) return;
    state = state.copyWith(tramo: state.tramo + 1, pausa: PausaLote.ninguna);
    _impresion.reiniciar();
    await _imprimirTramo();
  }

  /// Desde la que falló, preparando todo otra vez (toma lo editado).
  Future<void> reintentar() =>
      _imprimirTramo(desde: _estadoImpresion.fallaEn ?? 0, rehacer: true);

  /// La que falló sí salió: se marca y se sigue con la siguiente.
  Future<void> siSalio() async {
    final f = _estadoImpresion.fallaEn ?? 0;
    if (state.tramo < state.tramos.length) _marcar(state.tramos[state.tramo], f, f + 1);
    await _imprimirTramo(desde: f + 1);
  }

  /// El pedido actual desde la primera, preparando todo otra vez.
  Future<void> empezarDeNuevo() => _imprimirTramo(rehacer: true);

  void pausar() {
    if (state.pausa != PausaLote.cuenta) return;
    _cancelarCuenta();
    state = state.copyWith(pausa: PausaLote.detenida);
  }

  /// Deja los pedidos que faltan para después.
  void terminarAqui() {
    if (ocupado) return;
    _alInicio();
  }

  /// Se guardó un ajuste de etiqueta: lo preparado ya no sirve.
  void olvidarPreparadas() => _preparadas.clear();

  Future<void> _imprimirTramo({int desde = 0, bool rehacer = false}) async {
    if (ocupado || state.tramo >= state.tramos.length) return;
    if (rehacer) _preparadas.clear();
    final tramo = state.tramos[state.tramo];
    state = state.copyWith(preparando: true);
    final List<EtiquetaBits> bits;
    try {
      bits = await _bitsDe(perfumesDe(tramo));
    } on _FalloPreparar catch (e) {
      if (mounted) {
        state = state.copyWith(
            preparando: false,
            errorPreparar: 'No se pudo preparar la etiqueta de ${e.perfume.nombre}: ${e.error}');
      }
      return;
    }
    if (!mounted) return;
    final quedan = state.tramo + 1 < state.tramos.length;
    if (quedan) _adelantar(state.tramos[state.tramo + 1]);
    // imprimir() pasa a "conectando" antes de su primer await: la pantalla
    // no se apaga entre preparar e imprimir.
    final impresion = _impresion.imprimir(bits, desde: desde);
    state = state.copyWith(preparando: false);
    await impresion;
    if (!mounted) return;
    final e = _estadoImpresion;
    _marcar(tramo, desde, e.hechas);
    _avisar(avisoAlTerminar(fase: e.fase, quedanPedidos: quedan, etiquetasLote: state.total));
    if (e.fase == FaseImpresion.terminada && quedan) _trasTramo();
  }

  Future<List<EtiquetaBits>> _bitsDe(List<Perfume> lista) async {
    final out = <EtiquetaBits>[];
    for (var i = 0; i < lista.length; i++) {
      final List<int> bits;
      try {
        bits = await _preparada(lista[i]);
      } catch (e) {
        throw _FalloPreparar(lista[i], e);
      }
      out.add(EtiquetaBits(indice: i, bits: bits, ancho: kAnchoEtiqueta, alto: kAltoEtiqueta));
    }
    return out;
  }

  /// Bits de [p], del caché o preparándolos. Si fallan, se sacan del caché
  /// (el próximo intento prepara de nuevo) y el error no queda sin atender.
  Future<List<int>> _preparada(Perfume p) {
    final f = _preparadas[p] ??= _preparar(p);
    f.then((_) {}, onError: (Object _) {
      if (identical(_preparadas[p], f)) _preparadas.remove(p);
    });
    return f;
  }

  void _adelantar(TramoLote t) {
    for (final p in perfumesDe(t).toSet()) {
      _preparada(p);
    }
  }

  /// Guarda como impresos los frascos de las etiquetas [desde, hasta) de [t].
  void _marcar(TramoLote t, int desde, int hasta) {
    final claves = clavesDe(t);
    final nuevas = [for (var i = desde; i < hasta && i < claves.length; i++) claves[i]];
    if (nuevas.isEmpty) return;
    unawaited(_ref.read(etiquetasImpresasProvider.notifier).marcar(nuevas));
  }

  /// Sonido + vibración para no tener que mirar la pantalla (se apaga en ⋮).
  void _avisar(TipoAviso? tipo) {
    if (tipo == null) return;
    if (!(_ref.read(avisosEtiquetasActivosProvider).valueOrNull ?? true)) return;
    unawaited(_ref.read(avisoEtiquetasProvider).avisar(tipo));
  }

  // ── Entre pedidos ──────────────────────────────────────────────────────────

  void _trasTramo() {
    if (!(_ref.read(continuoEtiquetasProvider).valueOrNull ?? true)) {
      state = state.copyWith(pausa: PausaLote.detenida);
      return;
    }
    state = state.copyWith(pausa: PausaLote.cuenta, segundos: kSegundosContinuo);
    _cuenta = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (state.segundos > 1) {
        state = state.copyWith(segundos: state.segundos - 1);
      } else {
        _cancelarCuenta();
        unawaited(siguientePedido());
      }
    });
  }

  void _cancelarCuenta() {
    _cuenta?.cancel();
    _cuenta = null;
  }

  // ── Pantalla ───────────────────────────────────────────────────────────────

  /// Lo llama el provider cuando cambia la impresión.
  void alCambiarImpresion() => _actualizarPantalla();

  void _actualizarPantalla() {
    final activa = state.preparando || state.pausa == PausaLote.cuenta || _impresion.ocupado;
    if (activa == _pantallaActiva) return;
    _pantallaActiva = activa;
    unawaited(_pantalla.mantener(activa));
  }

  @override
  void dispose() {
    _cancelarCuenta();
    if (_pantallaActiva) unawaited(_pantalla.mantener(false));
    super.dispose();
  }
}

/// Un controlador por lista de pedidos (la pantalla pasa siempre la misma).
/// autoDispose: al salir de la pantalla se corta como antes.
final loteEtiquetasProvider = StateNotifierProvider.autoDispose
    .family<LoteEtiquetasController, EstadoLote, List<PedidoEtiquetas>>((ref, pedidos) {
  final c = LoteEtiquetasController(
    ref,
    pedidos,
    preparar: ref.read(prepararBitsProvider),
    pantalla: ref.read(pantallaEncendidaProvider),
  );
  // Mantiene viva la impresión y sigue sus cambios (pantalla encendida).
  ref.listen(impresionControllerProvider, (_, __) => c.alCambiarImpresion());
  ref.listen(ajustesEtiquetasVersionProvider, (_, __) => c.olvidarPreparadas());
  // Que las preferencias estén cargadas cuando se lean.
  ref.listen(continuoEtiquetasProvider, (_, __) {});
  ref.listen(avisosEtiquetasActivosProvider, (_, __) {});
  return c;
});
```

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/lote_controller_test.dart`
Expected: PASS (14 tests). Si un test de fakeAsync queda colgado por un timer de `shared_preferences`, agregar `async.flushMicrotasks()` tras la llamada que escribe preferencias; no agregar esperas reales.

- [ ] **Step 5: Commit**

```powershell
git add lib/features/etiquetas/lote_controller.dart test/lote_controller_test.dart
git commit -m "feat(flutter): controlador del lote de etiquetas (continuo, por adelantado, por frasco)

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: `EtiquetasScreen` sobre el controlador

**Files:**
- Modify: `lib/features/etiquetas/screens/etiquetas_screen.dart` (líneas 1–421: imports + `EtiquetasScreen` + `_EtiquetasScreenState`; los widgets privados desde `_EncabezadoPedido` hasta el final quedan iguales)
- Test: `test/etiquetas_screen_test.dart`

- [ ] **Step 1: Ajustar y agregar tests** en `test/etiquetas_screen_test.dart`:

Imports nuevos:

```dart
import 'package:perfuteca/features/etiquetas/pantalla_encendida.dart';
```

Clase nueva junto a `_Avisos`:

```dart
class _Pantalla implements PantallaEncendida {
  @override
  Future<void> mantener(bool encendida) async {}
}
```

En `_montar`: parámetro nuevo `bool continuo = false`, el mock y el override:

```dart
  SharedPreferences.setMockInitialValues({
    'etiquetas_impresas': impresos,
    'etiquetas_avisos': avisosActivos,
    'etiquetas_continuo': continuo,
  });
```

```dart
      pantallaEncendidaProvider.overrideWithValue(_Pantalla()),
```

Helper nuevo (el bucle de `_tocarYEsperar` sin el toque):

```dart
/// Deja correr el trabajo async real (monocromo, impresora).
Future<void> _esperar(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}
```

Cambiar el test `'con error en un lote de varios pedidos, "Terminar aquí" deja el resto'`: la última línea pasa a

```dart
    expect(prefs.getStringList('etiquetas_impresas'), ['A#2']); // la 1.ª sí salió
```

Tests nuevos al final de `main()`:

```dart
  testWidgets('continuo: cuenta 5 s y sigue solo con el siguiente pedido', (t) async {
    t.view.physicalSize = const Size(2400, 4800);
    addTearDown(t.view.reset);
    final imp = _Imp();
    await _montar(t, imp, pedidos: [_ana, _luis], continuo: true);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(find.text('Listo el pedido de Ana (2). Siguiente: Luis (1) en 5 s'), findsOneWidget);
    expect(find.text('Pausar'), findsOneWidget);

    await t.pump(const Duration(seconds: 5));
    await _esperar(t);
    expect(imp.impresas, [0, 1, 0]);
    expect(find.text('Listo: 2 pedidos'), findsOneWidget);
  });

  testWidgets('continuo: "Pausar" deja "Imprimir siguiente pedido"', (t) async {
    final imp = _Imp();
    await _montar(t, imp, pedidos: [_ana, _luis], continuo: true);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    await t.tap(find.text('Pausar'));
    await t.pump();
    await t.pump(const Duration(seconds: 10));
    expect(imp.impresas, [0, 1]);
    expect(find.text('Imprimir siguiente pedido'), findsOneWidget);
  });

  testWidgets('menú "Seguir solo entre pedidos" lo apaga y lo guarda', (t) async {
    await _montar(t, _Imp(), continuo: true);
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Seguir solo entre pedidos'));
    await t.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('etiquetas_continuo'), isFalse);
  });
```

- [ ] **Step 2: Run to verify the new ones fail**

Run: `flutter test test/etiquetas_screen_test.dart`
Expected: FAIL en los 3 nuevos y en el de `['A#2']`; los demás PASS.

- [ ] **Step 3: Implement** — en `lib/features/etiquetas/screens/etiquetas_screen.dart`, reemplazar desde la línea 1 hasta el `}` que cierra `_EtiquetasScreenState` (justo antes de `/// Cliente del pedido, con una casilla para todas sus etiquetas.`) por:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:perfuteca/features/etiquetas/aviso_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/lote_controller.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/providers/continuo_etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/screens/editor_etiqueta_screen.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Vista previa e impresión de un lote: una etiqueta por frasco, pedido por
/// pedido (con varios pedidos, pausa o cuenta regresiva entre uno y otro).
/// La lógica vive en [LoteEtiquetasController]; aquí solo se dibuja.
class EtiquetasScreen extends ConsumerStatefulWidget {
  const EtiquetasScreen({super.key, required this.pedidos});
  final List<PedidoEtiquetas> pedidos;

  @override
  ConsumerState<EtiquetasScreen> createState() => _EtiquetasScreenState();
}

class _EtiquetasScreenState extends ConsumerState<EtiquetasScreen> {
  late final ImpresoraEtiquetas _impresora;

  List<PedidoEtiquetas> get _pedidos => widget.pedidos;

  @override
  void initState() {
    super.initState();
    // Guardada aquí: en dispose no se usa ref.
    _impresora = ref.read(impresoraEtiquetasProvider);
  }

  @override
  void dispose() {
    // La impresora acepta una sola conexión: se suelta en un rato (si se
    // imprime otro pedido enseguida, no reconecta desde cero).
    _impresora.soltar();
    super.dispose();
  }

  Future<bool> _confirmarSalir() async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Se está imprimiendo'),
          content: const Text(
              'Si sales, termina la etiqueta que está saliendo y no se imprimen las demás.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Seguir aquí')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Salir')),
          ],
        ),
      ) ??
      false;

  Future<void> _guardarImagenes() async {
    final messenger = ScaffoldMessenger.of(context);
    final ctrl = ref.read(loteEtiquetasProvider(_pedidos).notifier);
    try {
      final lista = [for (final t in ref.read(loteEtiquetasProvider(_pedidos)).tramos) ...ctrl.perfumesDe(t)];
      for (var i = 0; i < lista.length; i++) {
        final png = await usarProvider(ref, etiquetaImagenProvider(lista[i]).future, aPng);
        await Gal.putImageBytes(png,
            album: 'Etiquetas Perfuteca', name: 'etiqueta_${slugMarca(lista[i].nombre)}_$i');
      }
      messenger.showSnackBar(
          SnackBar(content: Text('${lista.length} imágenes en "Etiquetas Perfuteca"')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudieron guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final proveedor = loteEtiquetasProvider(_pedidos);
    ref.listen(proveedor.select((s) => s.errorPreparar), (_, msg) {
      if (msg != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    });
    final lote = ref.watch(proveedor);
    final ctrl = ref.read(proveedor.notifier);
    final estado = ref.watch(impresionControllerProvider);
    final impresos = ref.watch(etiquetasImpresasProvider).valueOrNull ?? const <String>{};
    final avisos = ref.watch(avisosEtiquetasActivosProvider).valueOrNull ?? true;
    final continuo = ref.watch(continuoEtiquetasProvider).valueOrNull ?? true;
    final ocupado = ctrl.ocupado;
    final bloqueado = ctrl.bloqueado;
    final imprimiendo =
        estado.fase == FaseImpresion.conectando || estado.fase == FaseImpresion.imprimiendo;
    final falla = estado.fallaEn ?? 0;
    final tramos = lote.tramos;
    final n = lote.total;
    final actual = ctrl.pedidoActual;
    final varios = ctrl.varios;
    final unaSola = ctrl.unaSola;
    final sinCatalogo = _pedidos.fold(0, (s, p) => s + p.sinCatalogo);

    EstadoEtiqueta estadoFila(int ti, int pos) => ti < lote.tramo
        ? EstadoEtiqueta.impresa
        : ti > lote.tramo
            ? EstadoEtiqueta.pendiente
            : estadoEtiqueta(estado, pos);

    final filas = <Widget>[];
    var g = 0; // índice global de fila (claves de los tests)
    for (var p = 0; p < _pedidos.length; p++) {
      final pedido = _pedidos[p];
      final ti = tramos.indexWhere((t) => t.pedido == p);
      if (varios) {
        final marcadas = [
          for (var f = 0; f < pedido.perfumes.length; f++)
            if (lote.incluidas.contains((p, f))) f
        ].length;
        filas.add(_EncabezadoPedido(
          key: ValueKey('pedido_$p'),
          nombre: pedido.nombre,
          cantidad: pedido.perfumes.length,
          valor: marcadas == 0
              ? false
              : marcadas == pedido.perfumes.length
                  ? true
                  : null,
          yaImpreso: pedidoImpreso(impresos, pedido),
          onCambiar: bloqueado ? null : () => ctrl.alternarPedido(p),
        ));
      }
      for (var f = 0; f < pedido.perfumes.length; f++) {
        final pos = ti < 0 ? -1 : tramos[ti].filas.indexOf(f);
        filas.add(_FilaEtiqueta(
          indice: g++,
          perfume: pedido.perfumes[f],
          incluida: lote.incluidas.contains((p, f)),
          // Una sola etiqueta (con copias): el avance ya va en el texto.
          numero: unaSola || pos < 0 ? null : pos + 1,
          estado: unaSola || pos < 0 ? EstadoEtiqueta.pendiente : estadoFila(ti, pos),
          onIncluir: bloqueado ? null : (v) => ctrl.alternarFila(p, f, v),
          // Editar a mitad de un lote no cambiaría lo que ya se está enviando.
          editable: !ocupado,
        ));
      }
    }

    return PopScope(
      canPop: !imprimiendo,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmarSalir() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          title: const Text('Etiquetas'),
          actions: [
            PopupMenuButton<String>(
              onSelected: (v) => switch (v) {
                'a' => ref.read(avisosEtiquetasActivosProvider.notifier).cambiar(!avisos),
                'c' => ref.read(continuoEtiquetasProvider.notifier).cambiar(!continuo),
                _ => _guardarImagenes(),
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'g', child: Text('Guardar imágenes')),
                CheckedPopupMenuItem(
                    value: 'a', checked: avisos, child: const Text('Avisos con sonido')),
                CheckedPopupMenuItem(
                    value: 'c',
                    checked: continuo,
                    child: const Text('Seguir solo entre pedidos')),
              ],
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            if (sinCatalogo > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Text(
                  '$sinCatalogo frasco(s) sin perfume en el catálogo: sin etiqueta.',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.warning),
                ),
              ),
            ...filas,
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: lote.pausa != PausaLote.ninguna
                  ? _barraPausa(lote, ctrl)
                  : [
                      if (lote.preparando)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Text('Preparando etiquetas…',
                              style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
                              textAlign: TextAlign.center),
                        )
                      else
                        _EstadoImpresion(
                          estado: estado,
                          prefijo: varios && actual != null ? '${actual.nombre}: ' : '',
                          listo: varios ? 'Listo: ${tramos.length} pedidos' : null,
                        ),
                      if (unaSola)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                                onPressed: !bloqueado && lote.copias > 1
                                    ? () => ctrl.cambiarCopias(-1)
                                    : null,
                                icon: const Icon(Icons.remove_circle_outline)),
                            Text('${lote.copias} copia${lote.copias == 1 ? '' : 's'}',
                                style: AppTextStyles.body),
                            IconButton(
                                onPressed: bloqueado ? null : () => ctrl.cambiarCopias(1),
                                icon: const Icon(Icons.add_circle_outline)),
                          ],
                        ),
                      SizedBox(
                        width: double.infinity,
                        child: estado.fase == FaseImpresion.error
                            ? FilledButton.icon(
                                onPressed: lote.preparando ? null : ctrl.reintentar,
                                icon: const Icon(Icons.refresh_rounded),
                                label: Text('Reintentar desde la ${falla + 1}'),
                              )
                            : FilledButton.icon(
                                onPressed: ocupado || n == 0 ? null : ctrl.imprimirTodo,
                                icon: const Icon(Icons.print_rounded),
                                label: Text('Imprimir ($n)'),
                              ),
                      ),
                      // Si falló al terminar, la etiqueta pudo salir igual: no repetirla.
                      if (estado.fase == FaseImpresion.error && !estado.fallaAlConectar)
                        TextButton(
                          onPressed: lote.preparando ? null : ctrl.siSalio,
                          child: Text(falla + 1 >= estado.total
                              ? 'La ${falla + 1} sí salió: terminar'
                              : 'La ${falla + 1} sí salió: seguir con la ${falla + 2}'),
                        ),
                      if (estado.fase == FaseImpresion.error)
                        TextButton(
                          onPressed: lote.preparando ? null : ctrl.empezarDeNuevo,
                          child: Text(varios ? 'Empezar de nuevo este pedido' : 'Empezar de nuevo'),
                        ),
                      // Dejar los pedidos que faltan para después.
                      if (estado.fase == FaseImpresion.error && varios)
                        TextButton(
                          onPressed: lote.preparando ? null : ctrl.terminarAqui,
                          child: const Text('Terminar aquí'),
                        ),
                    ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _barraPausa(EstadoLote lote, LoteEtiquetasController ctrl) {
    final hecho = lote.tramos[lote.tramo], sig = lote.tramos[lote.tramo + 1];
    final cuenta = lote.pausa == PausaLote.cuenta;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Text(
          'Listo el pedido de ${_pedidos[hecho.pedido].nombre} (${ctrl.perfumesDe(hecho).length}). '
          'Siguiente: ${_pedidos[sig.pedido].nombre} (${ctrl.perfumesDe(sig).length})'
          '${cuenta ? ' en ${lote.segundos} s' : ''}',
          style: AppTextStyles.body.copyWith(color: AppColors.success),
          textAlign: TextAlign.center,
        ),
      ),
      SizedBox(
        width: double.infinity,
        child: cuenta
            ? FilledButton.tonalIcon(
                onPressed: ctrl.pausar,
                icon: const Icon(Icons.pause_rounded),
                label: const Text('Pausar'),
              )
            : FilledButton.icon(
                onPressed: ctrl.siguientePedido,
                icon: const Icon(Icons.print_rounded),
                label: const Text('Imprimir siguiente pedido'),
              ),
      ),
      TextButton(
        onPressed: ctrl.terminarAqui,
        child: const Text('Terminar aquí'),
      ),
    ];
  }
}
```

(`dart:async` ya no se usa en la pantalla: no está en los imports. `Perfume` se sigue usando en `_FilaEtiqueta`.)

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/etiquetas_screen_test.dart`
Expected: PASS (29 tests). Si `'continuo: cuenta 5 s…'` no avanza, es que el `Timer.periodic` quedó en la zona real: cambiar `await t.pump(const Duration(seconds: 5));` por `await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5100)));` seguido de `await _esperar(t);`.

- [ ] **Step 5: Run analyzer**

Run: `flutter analyze lib/features/etiquetas lib/features/ventas test`
Expected: `No issues found!` (arreglar imports sin uso si los marca).

- [ ] **Step 6: Commit**

```powershell
git add lib/features/etiquetas/screens/etiquetas_screen.dart test/etiquetas_screen_test.dart
git commit -m "refactor(flutter): pantalla de etiquetas sobre el controlador del lote

Con modo continuo entre pedidos y menú \"Seguir solo entre pedidos\".

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 8: Consultar la impresora cada 200 ms

**Files:**
- Modify: `lib/features/etiquetas/impresion/niimbot_impresora.dart` (`_opciones`)

- [ ] **Step 1: Change** — en `_opciones`:

```dart
    // 100 ms amontonaba consultas ('Future already completed'); 200 ms es el
    // punto medio (2027-01-01). Si ese error vuelve, regresar a 300.
    statusPollIntervalMs: 200,
```

- [ ] **Step 2: Run analyzer**

Run: `flutter analyze lib/features/etiquetas/impresion`
Expected: `No issues found!`

- [ ] **Step 3: Commit**

```powershell
git add lib/features/etiquetas/impresion/niimbot_impresora.dart
git commit -m "perf(flutter): consultar el estado de la impresora cada 200 ms

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 9: Documentación y verificación final

**Files:**
- Modify: `perfuteca_flutter/CLAUDE.md` (fila `resolverFuente()` / … de la tabla de helpers)

- [ ] **Step 1: Update CLAUDE.md** — en la fila de etiquetas, reemplazar el tramo desde `se imprime tramo por tramo con pausa ("Imprimir siguiente pedido" / "Terminar aquí").` hasta `y en el lote de varios esos pedidos arrancan desmarcados (\`incluidasIniciales\`).` por:

```
la lógica del lote vive en `LoteEtiquetasController` (`lote_controller.dart`, `loteEtiquetasProvider` autoDispose.family por la lista de pedidos; la pantalla solo dibuja): imprime tramo por tramo; entre pedidos, con "Seguir solo entre pedidos" (⋮, `continuoEtiquetasProvider`, SharedPreferences `etiquetas_continuo`, prendido por defecto) cuenta `kSegundosContinuo` (5 s) con "Pausar" y sigue solo; apagado o en pausa: "Imprimir siguiente pedido" / "Terminar aquí". Mientras imprime prepara por adelantado el pedido siguiente (caché por perfume, se vacía al guardar un ajuste y al reintentar/empezar de nuevo; bits vía `prepararBitsProvider`, sobrescribible en tests). Pantalla encendida mientras prepara/imprime/cuenta (`pantallaEncendidaProvider`, `wakelock_plus`; en tests, sobrescribir). Impresas por frasco: cada etiqueta que sale bien guarda `claveFrasco` = `idCompra#filaSheet` en `etiquetasImpresasProvider` (SharedPreferences `etiquetas_impresas`; una clave vieja sin `#` vale por el pedido entero; podado en `PendientesScreen` contra `pendientesProvider` por `idCompraDeClave`); `pedidoImpreso` (todos sus frascos) da en la tarjeta "Etiquetas impresas" + "Reimprimir" y el "faltan" del botón del grupo; en el lote de varios solo arrancan marcados los frascos que faltan (`incluidasIniciales`).
```

- [ ] **Step 2: Full test run**

Run: `flutter test`
Expected: todos PASS.

- [ ] **Step 3: Full analyze**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 4: Commit**

```powershell
git add CLAUDE.md
git commit -m "docs(flutter): lote de etiquetas continuo, por frasco y por adelantado

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

- [ ] **Step 5: Prueba manual en el celular (la usuaria, con la D11_H)**

Compilar desde la rama (o tras el merge, desde `master`): `.\build_apk.ps1` y `adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`. Probar:
1. Pendientes → "Etiquetas de N pedidos" con 3+ pedidos: entre pedidos aparece "… en 5 s", sigue solo; "Pausar" detiene.
2. Del segundo pedido en adelante no aparece "Preparando etiquetas…".
3. Lote de 5+ etiquetas sin tocar el celular: la pantalla no se apaga.
4. Sin errores "Future already completed" (si aparece: Task 8 vuelve a 300).
5. Desmarcar un frasco de un pedido, imprimir, salir y volver: ese pedido no dice "✓ ya impresas" y solo viene marcado el frasco que faltó.
```
