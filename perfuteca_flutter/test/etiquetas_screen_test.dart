import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/screens/etiquetas_screen.dart';
import 'package:perfuteca/models/perfume.dart';

class _Imp implements ImpresoraEtiquetas {
  _Imp({this.fallarEn});

  /// Índice que falla una sola vez con 'Sin etiquetas'.
  int? fallarEn;
  final impresas = <int>[];
  int desconexiones = 0;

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
  Future<void> desconectar() async => desconexiones++;
}

Future<ui.Image> _blanca() async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(const ui.Rect.fromLTWH(0, 0, 472, 136),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  return rec.endRecording().toImage(472, 136);
}

const yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');
const habik = Perfume(idPerfume: '13', marca: 'Lattafa', nombre: 'Habik');

Future<void> _montar(WidgetTester t, _Imp imp, {String? fallaRenderDe}) async {
  final img = await t.runAsync(_blanca);
  await t.pumpWidget(ProviderScope(
    overrides: [
      etiquetaImagenProvider.overrideWith((ref, p) async {
        if (p.nombre == fallaRenderDe) throw StateError('sin fuente');
        return img!;
      }),
      impresoraEtiquetasProvider.overrideWithValue(imp),
      impresionControllerProvider.overrideWith((ref) => ImpresionController(imp)),
    ],
    child: const MaterialApp(home: EtiquetasScreen(perfumes: [yara, habik, yara])),
  ));
  await t.pumpAndSettle();
}

/// Toca [finder] y deja correr el trabajo async real (monocromo, impresora).
Future<void> _tocarYEsperar(WidgetTester t, Finder finder) async {
  await t.tap(finder);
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

  testWidgets('al salir de la pantalla suelta la impresora', (t) async {
    final imp = _Imp();
    await _montar(t, imp);
    await t.pumpWidget(const SizedBox());
    expect(imp.desconexiones, 1);
  });
}
