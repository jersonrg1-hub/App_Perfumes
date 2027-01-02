import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';

Future<File> _png(Directory dir, int w, int h) async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..color = const ui.Color(0xFF000000));
  final img = await rec.endRecording().toImage(w, h);
  final f = File('${dir.path}/img_${w}x$h.png');
  await f.writeAsBytes(await aPng(img));
  return f;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('imagen propia grande se decodifica acotada, con su proporción', (t) async {
    await t.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('etq');
      try {
        final ancha = await cargarImagenEtiqueta((await _png(dir, 2000, 500)).path);
        expect(ancha.width, kLadoMaxImagenPropia);
        expect(ancha.height, 236);

        final alta = await cargarImagenEtiqueta((await _png(dir, 400, 1888)).path);
        expect(alta.height, kLadoMaxImagenPropia);
        expect(alta.width, 200);

        final chica = await cargarImagenEtiqueta((await _png(dir, 300, 100)).path);
        expect((chica.width, chica.height), (300, 100)); // no se agranda
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
