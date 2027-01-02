import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';

Future<ui.Image> imagenLisa(int w, int h, ui.Color c) async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = c);
  return rec.endRecording().toImage(w, h);
}

/// Cuenta píxeles negros (monocromo) dentro de [x0, x1).
int tinta(List<int> bits, int x0, int x1) {
  var n = 0;
  for (var y = 0; y < kAltoEtiqueta; y++) {
    for (var x = x0; x < x1; x++) {
      n += bits[y * kAnchoEtiqueta + x];
    }
  }
  return n;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = File('assets/fonts/Montserrat-ExtraBold.ttf').readAsBytesSync();
    await (FontLoader(kFuenteEtiqueta)
          ..addFont(Future.value(ByteData.view(font.buffer))))
        .load();
  });

  testWidgets('generada: 472×136 con tinta en logo, nombre y franja', (t) async {
    await t.runAsync(() async {
      final recursos = RecursosEtiqueta(
        franjaPerfuteca: await imagenLisa(86, 142, const ui.Color(0xFF000000)),
        cargarImagen: (_) async => imagenLisa(100, 100, const ui.Color(0xFF000000)),
      );
      final img = await renderEtiqueta(
        const FuenteGenerada(
          logo: LogoAsset('x'),
          nombre: 'Habik',
          marca: 'Lattafa',
          marcaArriba: false,
        ),
        recursos,
      );
      expect(img.width, kAnchoEtiqueta);
      expect(img.height, kAltoEtiqueta);
      final bits = await aMonocromo(img);
      expect(tinta(bits, 4, 137), greaterThan(1000)); // logo
      expect(tinta(bits, 142, 382), greaterThan(500)); // nombre
      expect(tinta(bits, 386, 472), greaterThan(1000)); // franja
    });
  });

  testWidgets('Canva: se escala a 472×136 llenando todo', (t) async {
    await t.runAsync(() async {
      final recursos = RecursosEtiqueta(
        franjaPerfuteca: await imagenLisa(86, 142, const ui.Color(0xFFFFFFFF)),
        cargarImagen: (_) async => imagenLisa(472, 142, const ui.Color(0xFF000000)),
      );
      final bits = await aMonocromo(
          await renderEtiqueta(const FuenteAsset('a.png'), recursos));
      expect(bits.every((b) => b == 1), isTrue);
    });
  });

  testWidgets('libera las imágenes que carga, pero no la franja compartida', (t) async {
    await t.runAsync(() async {
      final cargadas = <ui.Image>[];
      final franja = await imagenLisa(86, 142, const ui.Color(0xFF000000));
      final recursos = RecursosEtiqueta(
        franjaPerfuteca: franja,
        cargarImagen: (_) async {
          final img = await imagenLisa(100, 100, const ui.Color(0xFF000000));
          cargadas.add(img);
          return img;
        },
      );
      await renderEtiqueta(const FuenteAsset('a.png'), recursos);
      await renderEtiqueta(
          const FuenteGenerada(
              logo: LogoAsset('x'), nombre: 'Yara', marca: 'Lattafa', marcaArriba: false),
          recursos);
      expect(cargadas.length, 2);
      expect(cargadas.every((i) => i.debugDisposed), isTrue);
      expect(franja.debugDisposed, isFalse);
    });
  });
}
