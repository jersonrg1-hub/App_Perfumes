# Etiquetas: varios pedidos por lote + ya impresos — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Imprimir las etiquetas de varios pedidos de Pendientes en un lote con pausa entre pedidos, y recordar qué pedidos ya tienen sus etiquetas impresas.

**Architecture:** Un lote pasa a ser `List<PedidoEtiquetas>`; `tramosLote()` (pura) decide qué filas salen y en qué orden, un tramo por pedido. La pantalla imprime tramo por tramo con el `ImpresionController` de siempre y pausa entre tramos. Los pedidos impresos viven en SharedPreferences vía `etiquetasImpresasProvider` (AsyncNotifier), podados contra `pendientesProvider`.

**Tech Stack:** Flutter 3.41, Riverpod 2.6 (providers clásicos), shared_preferences, flutter_test.

Spec: `docs/superpowers/specs/2027-01-02-etiquetas-varios-pedidos-design.md`.

Reglas del proyecto: colores/tamaños solo con `AppColors`/`AppSpacing`/`AppTextStyles`; lógica fuera de las pantallas; `if (!mounted) return` tras cada `await`; tests sin datos reales (repo público). Comandos desde `perfuteca_flutter/`. No usar `dart format` (el proyecto no está formateado con él).

---

### Task 1: Modelo de lote (`lote_etiquetas.dart`)

**Files:**
- Create: `lib/features/etiquetas/lote_etiquetas.dart`
- Test: `test/lote_etiquetas_test.dart`

- [ ] **Step 1: Test**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/models/venta.dart';

const _yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');
const _habik = Perfume(idPerfume: '13', marca: 'Lattafa', nombre: 'Habik');

void main() {
  const a = PedidoEtiquetas(idCompra: 'A', cliente: 'Ana', perfumes: [_yara, _habik]);
  const b = PedidoEtiquetas(idCompra: 'B', cliente: 'Luis', perfumes: [_yara]);

  test('un tramo por pedido con filas marcadas, en orden', () {
    final t = tramosLote([a, b], {(0, 1), (1, 0)});
    expect([for (final x in t) (x.pedido, x.filas)], [(0, [1]), (1, [0])]);
  });

  test('pedido sin filas marcadas no es tramo', () {
    expect(tramosLote([a, b], {(1, 0)}).single.pedido, 1);
  });

  test('al abrir: con varios pedidos, los ya impresos van desmarcados', () {
    expect(incluidasIniciales([a, b], {'B'}), {(0, 0), (0, 1)});
  });

  test('al abrir: con un solo pedido ya impreso, va marcado (reimprimir)', () {
    expect(incluidasIniciales([b], {'B'}), {(0, 0)});
  });

  test('nombre: cliente o "Pedido <id>"', () {
    expect(a.nombre, 'Ana');
    expect(const PedidoEtiquetas(idCompra: 'C9', perfumes: []).nombre, 'Pedido C9');
  });

  test('pedidosConEtiquetas deja fuera los pedidos sin perfumes del catálogo', () {
    final ordenes = [
      OrdenAgrupada(idCompra: 'A', items: const [VentaResponse(idCompra: 'A', idPerfume: '12')]),
      OrdenAgrupada(idCompra: 'B', items: const [VentaResponse(idCompra: 'B', idPerfume: '999')]),
    ];
    final p = pedidosConEtiquetas(ordenes, {'12': _yara});
    expect(p.map((e) => e.idCompra), ['A']);
    expect(p.single.perfumes, [_yara]);
  });
}
```

- [ ] **Step 2: Run, expect FAIL** — `flutter test test/lote_etiquetas_test.dart` (archivo no existe).

- [ ] **Step 3: Implement**

```dart
import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';

/// Un pedido del lote: un perfume por frasco. Sin [idCompra] = ficha del perfume.
class PedidoEtiquetas {
  const PedidoEtiquetas({this.idCompra, this.cliente, required this.perfumes, this.sinCatalogo = 0});

  factory PedidoEtiquetas.deOrden(OrdenAgrupada o, Map<String, Perfume> perfumesMap) {
    final e = perfumesParaEtiquetas(o, perfumesMap);
    return PedidoEtiquetas(
        idCompra: o.idCompra, cliente: o.comprador, perfumes: e.perfumes, sinCatalogo: e.sinCatalogo);
  }

  final String? idCompra;
  final String? cliente;
  final List<Perfume> perfumes;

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

/// Filas marcadas al abrir: todas; con varios pedidos, menos las de los ya impresos.
Set<(int, int)> incluidasIniciales(List<PedidoEtiquetas> pedidos, Set<String> impresos) => {
      for (var p = 0; p < pedidos.length; p++)
        if (pedidos.length == 1 || !impresos.contains(pedidos[p].idCompra))
          for (var f = 0; f < pedidos[p].perfumes.length; f++) (p, f),
    };

/// Pedidos con al menos una etiqueta, en el orden recibido.
List<PedidoEtiquetas> pedidosConEtiquetas(
        List<OrdenAgrupada> ordenes, Map<String, Perfume> perfumesMap) =>
    [
      for (final o in ordenes) PedidoEtiquetas.deOrden(o, perfumesMap),
    ].where((p) => p.perfumes.isNotEmpty).toList();
```

- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** — `feat(flutter): modelo de lote de etiquetas por pedido`.

### Task 2: Pedidos ya impresos (store + provider)

**Files:**
- Create: `lib/features/etiquetas/providers/etiquetas_impresas_provider.dart`
- Test: `test/etiquetas_impresas_provider_test.dart`

- [ ] **Step 1: Test**

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('marcar guarda y sobrevive a un contenedor nuevo', () async {
    final c = ProviderContainer();
    await c.read(etiquetasImpresasProvider.future);
    await c.read(etiquetasImpresasProvider.notifier).marcar('A');
    expect(c.read(etiquetasImpresasProvider).value, {'A'});
    c.dispose();

    final c2 = ProviderContainer();
    expect(await c2.read(etiquetasImpresasProvider.future), {'A'});
  });

  test('podar deja solo los pedidos aún pendientes', () async {
    SharedPreferences.setMockInitialValues({'etiquetas_impresas': ['A', 'B']});
    final c = ProviderContainer();
    await c.read(etiquetasImpresasProvider.notifier).podar({'B', 'C'});
    expect(c.read(etiquetasImpresasProvider).value, {'B'});
    final c2 = ProviderContainer();
    expect(await c2.read(etiquetasImpresasProvider.future), {'B'});
  });
}
```

- [ ] **Step 2: Run, expect FAIL.**

- [ ] **Step 3: Implement**

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pedidos (idCompra) con sus etiquetas ya impresas. Solo en el celular.
class EtiquetasImpresasNotifier extends AsyncNotifier<Set<String>> {
  static const _k = 'etiquetas_impresas';

  @override
  Future<Set<String>> build() async =>
      ((await SharedPreferences.getInstance()).getStringList(_k) ?? const <String>[]).toSet();

  Future<void> marcar(String idCompra) async {
    final actual = await future;
    if (actual.contains(idCompra)) return;
    await _guardar({...actual, idCompra});
  }

  /// Quita los que ya no están en Pendientes (entregados o anulados).
  Future<void> podar(Set<String> vigentes) async {
    final actual = await future;
    final quedan = actual.intersection(vigentes);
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

- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** — `feat(flutter): recordar pedidos con etiquetas impresas`.

### Task 3: `EtiquetasScreen` por pedidos, con tramos y pausa

**Files:**
- Modify: `lib/features/etiquetas/screens/etiquetas_screen.dart`
- Modify: `lib/features/catalogo/screens/detalle_perfume_screen.dart:116` → `EtiquetasScreen(pedidos: [PedidoEtiquetas(perfumes: [perfume])])`
- Modify: `test/etiquetas_screen_test.dart`

Cambios en el estado de la pantalla:

- `EtiquetasScreen({super.key, required this.pedidos})`, `final List<PedidoEtiquetas> pedidos`.
- `Set<(int, int)> _incluidas` = `incluidasIniciales(pedidos, impresos)`; `impresos` de `ref.read(etiquetasImpresasProvider).valueOrNull`; si aún no cargó, `ref.read(etiquetasImpresasProvider.future).then(...)` rehace `_incluidas` si la usuaria no tocó nada (`_tocado`).
- `_varios => pedidos.length > 1`; `_unaSola =>` total de filas == 1 (copias solo ahí).
- `_tramo` (índice del tramo actual) y `_enPausa`.
- `_perfumesDe(TramoLote t)`: perfumes de sus filas (× copias si `_unaSola`).
- `_bits(List<Perfume> lista)` recibe la lista.
- `_imprimir({int desde = 0})`: prepara el tramo `_tramo` e imprime; al volver, si `fase == terminada` → `_terminoTramo()`.
- `_terminoTramo()`: `marcar(idCompra)` si el pedido tiene id; si hay otro tramo → `_enPausa = true`.
- `_siguientePedido()`: `_tramo++`, `_enPausa = false`, `reiniciar()`, `_imprimir()`.
- `_terminarAqui()` y `_cambiarLote()`: `_tramo = 0`, `_enPausa = false`, `reiniciar()`.
- Botón "Imprimir (n)" (n = etiquetas de todos los tramos): `_tramo = 0`, `reiniciar()`, `_imprimir()`.
- `bloqueado` también con `_enPausa`.
- Estado de fila (pedido p, fila f): tramo `ti` de p; `ti < _tramo` → impresa; `ti > _tramo` → pendiente; igual → `estadoEtiqueta(estado, posición en el tramo)`. Número = posición + 1 (por pedido). Sin número si `_unaSola` o fila excluida.
- Claves: índice global de fila `g` (cuenta corrida) → `incluir_$g`, `numero_$g` (los tests de un pedido siguen igual). Encabezado: `pedido_$p`.
- Con `_varios`: `_EncabezadoPedido` antes de las filas de cada pedido: `Checkbox(tristate)` (todas/ninguna/algunas), `pedido.nombre`, `(${perfumes.length})`, y "✓ ya impresas" (`AppColors.success`) si `idCompra` está en impresos (`ref.watch`).
- Barra inferior en pausa: texto `Listo el pedido de ${actual} (${n}). Siguiente: ${sig} (${m})` (`AppColors.success`), `FilledButton.icon` "Imprimir siguiente pedido", `TextButton` "Terminar aquí".
- `_EstadoImpresion` recibe `prefijo` (con `_varios`: `'${nombre}: '` antes de "Imprimiendo…") y `listo` (con `_varios` al terminar el último: `'Listo: $k pedidos'`).
- Aviso `sinCatalogo`: suma de todos los pedidos.
- Guardar imágenes: todas las filas marcadas, en orden de tramos.

- [ ] **Step 1: Tests nuevos en `test/etiquetas_screen_test.dart`** (además de pasar los existentes a `pedidos:`). `setUp(() => SharedPreferences.setMockInitialValues({}))`; `_montar` acepta `pedidos` (por defecto `[PedidoEtiquetas(perfumes: [yara, habik, yara])]`) e `impresos` (lista guardada en el mock antes de montar).

```dart
const _ana = PedidoEtiquetas(idCompra: 'A', cliente: 'Ana', perfumes: [yara, habik]);
const _luis = PedidoEtiquetas(idCompra: 'B', cliente: 'Luis', perfumes: [yara]);

testWidgets('varios pedidos: encabezado por cliente y numeración por pedido', (t) async {
  t.view.physicalSize = const Size(2400, 4800);
  addTearDown(t.view.reset);
  await _montar(t, _Imp(), pedidos: [_ana, _luis]);
  expect(find.text('Ana'), findsOneWidget);
  expect(find.text('Luis'), findsOneWidget);
  expect(_numero(t, 0).properties.label, 'Etiqueta 1, pendiente');
  expect(_numero(t, 1).properties.label, 'Etiqueta 2, pendiente');
  expect(_numero(t, 2).properties.label, 'Etiqueta 1, pendiente'); // Luis empieza en 1
});

testWidgets('pausa entre pedidos y "Imprimir siguiente pedido"', (t) async {
  t.view.physicalSize = const Size(2400, 4800);
  addTearDown(t.view.reset);
  final imp = _Imp();
  await _montar(t, imp, pedidos: [_ana, _luis]);
  await _tocarYEsperar(t, find.text('Imprimir (3)'));
  expect(imp.impresas, [0, 1]);
  expect(find.text('Listo el pedido de Ana (2). Siguiente: Luis (1)'), findsOneWidget);
  expect(_numero(t, 2).properties.label, 'Etiqueta 1, pendiente');

  await _tocarYEsperar(t, find.text('Imprimir siguiente pedido'));
  expect(imp.impresas, [0, 1, 0]);
  expect(find.text('Listo: 2 pedidos'), findsOneWidget);
  expect(_numero(t, 0).properties.label, 'Etiqueta 1, impresa');
  expect(_numero(t, 2).properties.label, 'Etiqueta 1, impresa');
});

testWidgets('"Terminar aquí" no imprime el siguiente y marca solo el primero', (t) async {
  final imp = _Imp();
  await _montar(t, imp, pedidos: [_ana, _luis]);
  await _tocarYEsperar(t, find.text('Imprimir (3)'));
  await _tocarYEsperar(t, find.text('Terminar aquí'));
  expect(imp.impresas, [0, 1]);
  final prefs = await SharedPreferences.getInstance();
  expect(prefs.getStringList('etiquetas_impresas'), ['A']);
});

testWidgets('un pedido ya impreso sale desmarcado y se puede volver a marcar', (t) async {
  await _montar(t, _Imp(), pedidos: [_ana, _luis], impresos: ['B']);
  expect(find.text('Imprimir (2)'), findsOneWidget);
  expect(find.text('✓ ya impresas'), findsOneWidget);
  await t.tap(find.byKey(const ValueKey('pedido_1')));
  await t.pump();
  expect(find.text('Imprimir (3)'), findsOneWidget);
});

testWidgets('la casilla del pedido quita todas sus etiquetas', (t) async {
  await _montar(t, _Imp(), pedidos: [_ana, _luis]);
  await t.tap(find.byKey(const ValueKey('pedido_0')));
  await t.pump();
  expect(find.text('Imprimir (1)'), findsOneWidget);
});

testWidgets('un solo pedido: al terminar lo marca impreso, sin pausa', (t) async {
  final imp = _Imp();
  await _montar(t, imp, pedidos: [_ana]);
  await _tocarYEsperar(t, find.text('Imprimir (2)'));
  expect(find.text('Listo: 2 impresas'), findsOneWidget);
  final prefs = await SharedPreferences.getInstance();
  expect(prefs.getStringList('etiquetas_impresas'), ['A']);
});
```

- [ ] **Step 2: Run, expect FAIL** — `flutter test test/etiquetas_screen_test.dart`.
- [ ] **Step 3: Implementar la pantalla** según la lista de arriba; cambiar `detalle_perfume_screen.dart`.
- [ ] **Step 4: Run** `flutter test test/etiquetas_screen_test.dart` y `flutter analyze lib/features/etiquetas` → PASS / sin issues.
- [ ] **Step 5: Commit** — `feat(flutter): lote de etiquetas por pedidos con pausa entre pedidos`.

### Task 4: Pendientes — tarjeta, botón de grupo, poda

**Files:**
- Modify: `lib/features/ventas/screens/pendientes/orden_card.dart` (bloque `Builder` de etiquetas, ~línea 400)
- Modify: `lib/features/ventas/screens/pendientes_screen.dart` (`initState` con poda; `_BotonEtiquetasGrupo` en `_ListaOrdenes` bajo `_ResumenBanner`; imports de `lote_etiquetas.dart` y `etiquetas_impresas_provider.dart`)
- Modify: `test/orden_card_etiquetas_test.dart`

- [ ] **Step 1: Tests** (`setUp` con `SharedPreferences.setMockInitialValues({})`):

```dart
testWidgets('pedido ya impreso: chip y "Reimprimir etiquetas"', (tester) async {
  SharedPreferences.setMockInitialValues({'etiquetas_impresas': ['C1']});
  await _pump(tester, {'12': _yara});
  await tester.pumpAndSettle();
  expect(find.text('Etiquetas impresas'), findsOneWidget);
  expect(find.text('Reimprimir etiquetas (2)'), findsOneWidget);
});
```

- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement**
  - Tarjeta: `final impresa = ref.watch(etiquetasImpresasProvider).valueOrNull?.contains(orden.idCompra) ?? false;`. Si `impresa`: fila con `Icons.check_circle_rounded` (`AppSpacing.lg`, `AppColors.success`) + `Text('Etiquetas impresas', style: AppTextStyles.bodySmall.copyWith(color: AppColors.success))` sobre el botón; etiqueta `'Reimprimir etiquetas (${n})'`. Navega con `EtiquetasScreen(pedidos: [PedidoEtiquetas.deOrden(orden, widget.perfumesMap)])`.
  - `_PendientesScreenState.initState`: `ref.listenManual(pendientesProvider, (_, s) => s.whenData((v) => ref.read(etiquetasImpresasProvider.notifier).podar({for (final x in v) x.idCompra})), fireImmediately: true);`
  - `_BotonEtiquetasGrupo` (ConsumerWidget; `ordenes`, `perfumesMap`): `pedidos = pedidosConEtiquetas(ordenes, perfumesMap)`; si `< 2` → `SizedBox.shrink()`. `faltan` = pedidos cuyo id no está en impresos. Etiqueta: `faltan == pedidos.length ? 'Etiquetas de ${pedidos.length} pedidos' : 'Etiquetas · faltan $faltan de ${pedidos.length}'`. `OutlinedButton.icon` a lo ancho (`Icons.label_outline_rounded`), padding como la fila de Shalom. Abre `EtiquetasScreen(pedidos: pedidos)`.
- [ ] **Step 4: Run** `flutter test` (todo) y `flutter analyze` → PASS / sin issues.
- [ ] **Step 5: Commit** — `feat(flutter): etiquetas del grupo y pedidos impresos en Pendientes`.

### Task 5: Docs

- [ ] Fila de etiquetas en `perfuteca_flutter/CLAUDE.md`: lote = `List<PedidoEtiquetas>` (`lote_etiquetas.dart`, `tramosLote`), pausa entre pedidos, `etiquetasImpresasProvider` (podado contra `pendientesProvider`), botón "Etiquetas de N pedidos" en Pendientes.
- [ ] Commit — `docs(flutter): etiquetas de varios pedidos`.
