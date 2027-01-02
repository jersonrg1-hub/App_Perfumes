import 'package:flutter_test/flutter_test.dart';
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
}
