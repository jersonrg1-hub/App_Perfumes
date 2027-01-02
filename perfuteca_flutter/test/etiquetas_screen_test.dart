import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/aviso_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/pantalla_encendida.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/screens/etiquetas_screen.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Imp implements ImpresoraEtiquetas {
  _Imp({this.fallarEn});

  /// Índice que falla una sola vez con 'Sin etiquetas'.
  int? fallarEn;
  final impresas = <int>[];

  /// Bits de cada etiqueta enviada (para ver si se volvió a preparar).
  final enviadas = <List<int>>[];
  int desconexiones = 0;
  int soltadas = 0;

  /// Si no es null, cada etiqueta espera a que se complete (imprime "lento").
  Completer<void>? espera;

  @override
  Future<void> conectar() async {}
  @override
  Future<void> imprimirUna(EtiquetaBits e) async {
    await espera?.future;
    enviadas.add(e.bits);
    if (e.indice == fallarEn) {
      fallarEn = null;
      throw const ImpresoraException('Sin etiquetas');
    }
    impresas.add(e.indice);
  }

  @override
  Future<void> desconectar() async => desconexiones++;
  @override
  void soltar() => soltadas++;
}

class _Avisos implements AvisoEtiquetas {
  final tipos = <TipoAviso>[];
  @override
  Future<void> avisar(TipoAviso tipo) async => tipos.add(tipo);
}

class _Pantalla implements PantallaEncendida {
  @override
  Future<void> mantener(bool encendida) async {}
}

/// Simula editar la etiqueta: 0 = blanca, 1 = negra.
final _version = StateProvider<int>((ref) => 0);

Future<ui.Image> _llena(int color) async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(
      const ui.Rect.fromLTWH(0, 0, 472, 136), ui.Paint()..color = ui.Color(color));
  return rec.endRecording().toImage(472, 136);
}

Future<ui.Image> _blanca() => _llena(0xFFFFFFFF);

const yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');
const habik = Perfume(idPerfume: '13', marca: 'Lattafa', nombre: 'Habik');
const _ana = PedidoEtiquetas(
    idCompra: 'A', cliente: 'Ana', perfumes: [yara, habik], claves: ['A#2', 'A#3']);
const _luis = PedidoEtiquetas(idCompra: 'B', cliente: 'Luis', perfumes: [yara], claves: ['B#4']);


Future<void> _montar(WidgetTester t, _Imp imp,
    {String? fallaRenderDe,
    bool conRuta = false,
    List<PedidoEtiquetas> pedidos = const [PedidoEtiquetas(perfumes: [yara, habik, yara])],
    List<String> impresos = const [],
    _Avisos? avisos,
    bool avisosActivos = true,
    bool continuo = false}) async {
  SharedPreferences.setMockInitialValues({
    'etiquetas_impresas': impresos,
    'etiquetas_avisos': avisosActivos,
    'etiquetas_continuo': continuo,
  });
  final img = await t.runAsync(_blanca);
  final negra = await t.runAsync(() => _llena(0xFF000000));
  final pantalla = EtiquetasScreen(pedidos: pedidos);
  await t.pumpWidget(ProviderScope(
    overrides: [
      etiquetaImagenProvider.overrideWith((ref, p) async {
        if (p.nombre == fallaRenderDe) throw StateError('sin fuente');
        return ref.watch(_version) == 0 ? img! : negra!;
      }),
      impresoraEtiquetasProvider.overrideWithValue(imp),
      avisoEtiquetasProvider.overrideWithValue(avisos ?? _Avisos()),
      impresionControllerProvider.overrideWith((ref) => ImpresionController(imp)),
      pantallaEncendidaProvider.overrideWithValue(_Pantalla()),
    ],
    child: MaterialApp(
      home: conRuta
          ? Builder(
              builder: (c) => TextButton(
                  onPressed: () => Navigator.of(c)
                      .push(MaterialPageRoute<void>(builder: (_) => pantalla)),
                  child: const Text('abrir')))
          : pantalla,
    ),
  ));
  await t.pumpAndSettle();
  if (conRuta) {
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
  }
}

/// Como pumpAndSettle, pero con spinners girando (nunca "asientan").
Future<void> _avanzar(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

Semantics _numero(WidgetTester t, int fila) => t.widget<Semantics>(find.descendant(
    of: find.byKey(ValueKey('numero_$fila')), matching: find.byType(Semantics), matchRoot: true).first);

/// Toca [finder] y deja correr el trabajo async real (monocromo, impresora).
Future<void> _tocarYEsperar(WidgetTester t, Finder finder) async {
  await t.tap(finder);
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

/// Deja correr el trabajo async real (monocromo, impresora).
Future<void> _esperar(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

void main() {
  testWidgets('desmarcar una etiqueta baja el conteo e imprime solo las marcadas', (t) async {
    final imp = _Imp();
    await _montar(t, imp);
    expect(find.text('Imprimir (3)'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('incluir_1'))); // quita Habik
    await t.pump();
    expect(find.text('Imprimir (2)'), findsOneWidget);

    await _tocarYEsperar(t, find.text('Imprimir (2)'));
    expect(imp.impresas.length, 2);
  });

  testWidgets('si falla la 2, muestra el error y reintenta desde ahí', (t) async {
    final imp = _Imp(fallarEn: 1);
    await _montar(t, imp);

    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(find.text('Sin etiquetas'), findsOneWidget);
    expect(find.text('Reintentar desde la 2'), findsOneWidget);
    expect(imp.impresas, [0]);

    await _tocarYEsperar(t, find.text('Reintentar desde la 2'));
    expect(imp.impresas, [0, 1, 2]);
    expect(find.text('Listo: 3 impresas'), findsOneWidget);
  });

  testWidgets('doble toque en Imprimir imprime el lote una sola vez', (t) async {
    final imp = _Imp();
    await _montar(t, imp);
    await t.tap(find.text('Imprimir (3)'));
    await t.pump();
    expect(find.text('Preparando etiquetas…'), findsOneWidget);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(imp.impresas, [0, 1, 2]);
  });

  testWidgets('tras un error no se cambia el lote y "Empezar de nuevo" imprime todo', (t) async {
    final imp = _Imp(fallarEn: 1);
    await _montar(t, imp);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(imp.impresas, [0]);

    await t.tap(find.byKey(const ValueKey('incluir_1')));
    await t.pump();
    expect(find.text('Imprimir (3)'), findsNothing); // sigue en error, nada cambió
    final cb = t.widget<Checkbox>(find.byKey(const ValueKey('incluir_1')));
    expect(cb.onChanged, isNull);

    await _tocarYEsperar(t, find.text('Empezar de nuevo'));
    expect(imp.impresas, [0, 0, 1, 2]);
    expect(find.text('Listo: 3 impresas'), findsOneWidget);
  });

  testWidgets('si una etiqueta no se puede preparar, avisa y no imprime', (t) async {
    final imp = _Imp();
    await _montar(t, imp, fallaRenderDe: 'Habik');
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(find.textContaining('No se pudo preparar la etiqueta de Habik'), findsOneWidget);
    expect(imp.impresas, isEmpty);
    expect(find.text('Imprimir (3)'), findsOneWidget);
  });

  testWidgets('al salir deja la impresora conectada un rato (no desconecta ya)', (t) async {
    final imp = _Imp();
    await _montar(t, imp);
    await t.pumpWidget(const SizedBox());
    expect(imp.soltadas, 1);
    expect(imp.desconexiones, 0);
  });

  testWidgets('numera las etiquetas en el orden en que salen y marca las impresas', (t) async {
    t.view.physicalSize = const Size(2400, 4800); // que entren todas las filas
    addTearDown(t.view.reset);
    final imp = _Imp(fallarEn: 1);
    await _montar(t, imp);
    await t.tap(find.byKey(const ValueKey('incluir_0'))); // quita la 1.ª Yara
    await t.pump();
    expect(find.byKey(const ValueKey('numero_0')), findsNothing);
    expect(_numero(t, 1).properties.label, 'Etiqueta 1, pendiente');
    expect(_numero(t, 2).properties.label, 'Etiqueta 2, pendiente');

    await _tocarYEsperar(t, find.text('Imprimir (2)'));
    expect(_numero(t, 1).properties.label, 'Etiqueta 1, impresa');
    expect(_numero(t, 2).properties.label, 'Etiqueta 2, falló');

    await _tocarYEsperar(t, find.text('Reintentar desde la 2'));
    expect(_numero(t, 1).properties.label, 'Etiqueta 1, impresa');
    expect(_numero(t, 2).properties.label, 'Etiqueta 2, impresa');
  });

  testWidgets('al reintentar se vuelven a preparar (toma lo editado)', (t) async {
    final imp = _Imp(fallarEn: 1);
    await _montar(t, imp);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(imp.enviadas.every((b) => !b.contains(1)), isTrue); // blancas

    // Editar la etiqueta mientras está el error.
    ProviderScope.containerOf(t.element(find.byType(EtiquetasScreen)))
        .read(_version.notifier)
        .state = 1;
    await t.pump();
    await _tocarYEsperar(t, find.text('Reintentar desde la 2'));
    expect(imp.impresas, [0, 1, 2]);
    expect(imp.enviadas.last.contains(1), isTrue); // ya negra
  });

  testWidgets('"sí salió" sigue con la siguiente sin repetirla', (t) async {
    final imp = _Imp(fallarEn: 1);
    await _montar(t, imp);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    await _tocarYEsperar(t, find.text('La 2 sí salió: seguir con la 3'));
    expect(imp.impresas, [0, 2]);
    expect(find.text('Listo: 3 impresas'), findsOneWidget);
  });

  testWidgets('si la última falló, "sí salió" termina el lote', (t) async {
    final imp = _Imp(fallarEn: 2);
    await _montar(t, imp);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    await _tocarYEsperar(t, find.text('La 3 sí salió: terminar'));
    expect(imp.impresas, [0, 1]);
    expect(find.text('Listo: 3 impresas'), findsOneWidget);
  });

  testWidgets('salir mientras imprime pide confirmar; "Seguir aquí" no sale', (t) async {
    final imp = _Imp()..espera = Completer<void>();
    await _montar(t, imp, conRuta: true);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(find.textContaining('Imprimiendo 1 de 3'), findsOneWidget);

    await t.pageBack();
    await _avanzar(t);
    expect(find.text('Se está imprimiendo'), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await _avanzar(t);
    expect(find.byType(EtiquetasScreen), findsOneWidget);

    await t.pageBack();
    await _avanzar(t);
    await t.tap(find.text('Salir'));
    await _avanzar(t);
    expect(find.byType(EtiquetasScreen), findsNothing);
    imp.espera!.complete();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    expect(imp.impresas, [0]); // terminó la que salía, no siguió
    expect(imp.desconexiones, 0);
  });

  testWidgets('el lápiz se desactiva mientras imprime', (t) async {
    final imp = _Imp()..espera = Completer<void>();
    await _montar(t, imp);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    final lapiz = t.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.edit_outlined).first);
    expect(lapiz.onPressed, isNull);
    imp.espera!.complete();
    await _tocarYEsperar(t, find.byType(EtiquetasScreen));
  });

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
    expect(prefs.getStringList('etiquetas_impresas'), ['A#2', 'A#3']);
  });

  testWidgets('un pedido ya impreso sale desmarcado y se puede volver a marcar', (t) async {
    t.view.physicalSize = const Size(2400, 4800);
    addTearDown(t.view.reset);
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
    expect(prefs.getStringList('etiquetas_impresas'), ['A#2', 'A#3']);
  });

  testWidgets('aviso: un pedido de 3 etiquetas avisa "lote listo" al terminar', (t) async {
    final avisos = _Avisos();
    await _montar(t, _Imp(), avisos: avisos);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(avisos.tipos, [TipoAviso.loteListo]);
  });

  testWidgets('aviso: "pedido listo" en la pausa y "lote listo" al final', (t) async {
    final avisos = _Avisos();
    await _montar(t, _Imp(), pedidos: [_ana, _luis], avisos: avisos);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(avisos.tipos, [TipoAviso.pedidoListo]);
    await _tocarYEsperar(t, find.text('Imprimir siguiente pedido'));
    expect(avisos.tipos, [TipoAviso.pedidoListo, TipoAviso.loteListo]);
  });

  testWidgets('aviso: si falla avisa "fallo"', (t) async {
    final avisos = _Avisos();
    await _montar(t, _Imp(fallarEn: 1), avisos: avisos);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(avisos.tipos, [TipoAviso.fallo]);
  });

  testWidgets('aviso: una sola etiqueta no avisa al terminar', (t) async {
    final avisos = _Avisos();
    await _montar(t, _Imp(), pedidos: [const PedidoEtiquetas(perfumes: [yara])], avisos: avisos);
    await _tocarYEsperar(t, find.text('Imprimir (1)'));
    expect(avisos.tipos, isEmpty);
  });

  testWidgets('aviso: apagado no avisa', (t) async {
    final avisos = _Avisos();
    await _montar(t, _Imp(fallarEn: 0), avisos: avisos, avisosActivos: false);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(avisos.tipos, isEmpty);
  });

  testWidgets('menú "Avisos con sonido" los apaga y lo guarda', (t) async {
    await _montar(t, _Imp());
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'Avisos con sonido'));
    await t.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('etiquetas_avisos'), isFalse);
  });

  testWidgets('con error en un lote de varios pedidos, "Terminar aquí" deja el resto', (t) async {
    final imp = _Imp(fallarEn: 1);
    await _montar(t, imp, pedidos: [_ana, _luis]);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(find.text('Terminar aquí'), findsOneWidget);
    await _tocarYEsperar(t, find.text('Terminar aquí'));
    expect(find.text('Imprimir (3)'), findsOneWidget); // vuelve al inicio
    expect(imp.impresas, [0]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('etiquetas_impresas'), ['A#2']); // la 1.ª sí salió
  });

  testWidgets('con un solo pedido no hay "Terminar aquí" en el error', (t) async {
    await _montar(t, _Imp(fallarEn: 1));
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(find.text('Terminar aquí'), findsNothing);
  });

  testWidgets('continuo: cuenta 5 s y sigue solo con el siguiente pedido', (t) async {
    t.view.physicalSize = const Size(2400, 4800);
    addTearDown(t.view.reset);
    final imp = _Imp();
    await _montar(t, imp, pedidos: [_ana, _luis], continuo: true);
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    expect(find.text('Listo el pedido de Ana (2). Siguiente: Luis (1) en 5 s'), findsOneWidget);
    expect(find.text('Pausar'), findsOneWidget);

    await t.pump(const Duration(seconds: 1));
    expect(find.text('Listo el pedido de Ana (2). Siguiente: Luis (1) en 4 s'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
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
    await _tocarYEsperar(t, find.text('Imprimir siguiente pedido'));
    expect(imp.impresas, [0, 1, 0]);
  });

  testWidgets('si no se puede preparar el siguiente pedido, vuelve a la pausa', (t) async {
    const kayali = Perfume(idPerfume: '14', marca: 'Kayali', nombre: 'Vanilla');
    const sol = PedidoEtiquetas(
        idCompra: 'C', cliente: 'Sol', perfumes: [kayali], claves: ['C#5']);
    final imp = _Imp();
    await _montar(t, imp, pedidos: [_ana, sol], fallaRenderDe: 'Vanilla');
    await _tocarYEsperar(t, find.text('Imprimir (3)'));
    await _tocarYEsperar(t, find.text('Imprimir siguiente pedido'));
    expect(imp.impresas, [0, 1]);
    expect(find.textContaining('No se pudo preparar la etiqueta de Vanilla'), findsOneWidget);
    expect(find.text('Listo el pedido de Ana (2). Siguiente: Sol (1)'), findsOneWidget);
    expect(find.text('Imprimir siguiente pedido'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('etiquetas_impresas'), ['A#2', 'A#3']);
  });

  testWidgets('menú "Seguir solo entre pedidos" lo apaga y lo guarda', (t) async {
    await _montar(t, _Imp(), continuo: true);
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'Seguir solo entre pedidos'));
    await t.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('etiquetas_continuo'), isFalse);
  });
}
