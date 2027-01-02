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
