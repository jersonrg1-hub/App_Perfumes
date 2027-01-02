import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/screens/editor_etiqueta_screen.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:perfuteca/models/perfume.dart';

Future<ui.Image> _lisa(int w, int h) async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..color = const ui.Color(0xFF000000));
  return rec.endRecording().toImage(w, h);
}

const yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');

Future<void> _montar(WidgetTester t, FuenteEtiqueta fuente, {bool fallaCarga = false}) async {
  await t.pumpWidget(ProviderScope(
    overrides: [
      fuenteEtiquetaProvider.overrideWith((ref, p) async => fuente),
      catalogoAssetsEtiquetasProvider
          .overrideWith((ref) async => const CatalogoAssetsEtiquetas({}, {}, {})),
      recursosEtiquetaProvider.overrideWith((ref) async => RecursosEtiqueta(
            franjaPerfuteca: await _lisa(86, 136),
            cargarImagen: (_) async =>
                fallaCarga ? throw StateError('archivo roto') : _lisa(472, 136),
          )),
    ],
    child: const MaterialApp(home: EditorEtiquetaScreen(perfume: yara)),
  ));
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

void main() {
  testWidgets('Canva: muestra la actual y cómo quedaría generada', (t) async {
    await _montar(t, const FuenteAsset('assets/etiquetas/canva/12.png'));
    expect(find.text('Actual'), findsOneWidget);
    expect(find.text('Cómo quedaría generada'), findsOneWidget);
    expect(find.byType(RawImage), findsNWidgets(2));
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('sin líneas no se puede guardar', (t) async {
    await _montar(t, const FuenteGenerada(
        logo: LogoTexto('LATTAFA'), nombre: 'Yara', marca: 'Lattafa', marcaArriba: false,
        lineas: [LineaEtiqueta('YARA')]));
    FilledButton boton() => t.widget<FilledButton>(find.byType(FilledButton));
    expect(boton().onPressed, isNotNull);

    await t.enterText(find.byType(TextField).first, '  ');
    await t.pump();
    expect(boton().onPressed, isNull);
  });

  testWidgets('si la imagen no se puede dibujar, muestra el error y no un spinner eterno',
      (t) async {
    await _montar(t, const FuenteArchivo('/no/existe.png'), fallaCarga: true);
    expect(find.textContaining('No se pudo dibujar la etiqueta'), findsOneWidget);
  });
}
