import 'package:flutter_test/flutter_test.dart';
import 'package:niim_blue_flutter/niim_blue_flutter.dart';
import 'package:perfuteca/features/etiquetas/impresion/codificar_d11h.dart';

void main() {
  test('rotación "left": fila = x de la etiqueta, col = alto-1-y', () {
    // Etiqueta 3×2:  a b c / d e f  (marcamos solo "c": x=2, y=0)
    final bits = [0, 0, 1, 0, 0, 0];
    final r = rotarParaD11H(bits, ancho: 3, alto: 2);
    expect(r.length, 3); // rows = ancho
    expect(r.first.length, 2); // cols = alto
    // c (x=2,y=0) → row 2, col alto-1-0 = 1
    expect(r[2][1], 1);
    expect(r.expand((f) => f).where((b) => b == 1).length, 1);
  });

  test('PrintPage(alto, ancho) con la rotación: 136 cols × 472 filas, pixel en su sitio', () {
    const ancho = 472, alto = 136, x = 100, y = 20;
    final bits = List<int>.filled(ancho * alto, 0)..[y * ancho + x] = 1;
    final img = (PrintPage(alto, ancho)
          ..pixels = rotarParaD11H(bits, ancho: ancho, alto: alto))
        .toEncodedImage();

    expect(img.cols, alto);
    expect(img.rows, ancho);
    final conTinta = img.rowsData.where((r) => r.dataType == 'pixels').toList();
    expect(conTinta.length, 1);
    final fila = conTinta.single;
    expect(fila.rowNumber, x);
    expect(fila.repeat, 1);
    expect(fila.blackPixelsCount, 1);
    const col = alto - 1 - y;
    expect(fila.rowData!.length, (alto + 7) ~/ 8);
    for (var b = 0; b < fila.rowData!.length; b++) {
      expect(fila.rowData![b], b == col ~/ 8 ? 1 << (7 - col % 8) : 0, reason: 'byte $b');
    }
  });
}
