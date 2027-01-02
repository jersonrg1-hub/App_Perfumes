import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';

void main() {
  test('slugMarca igual que preparar_assets.py', () {
    expect(slugMarca('Prada'), 'prada');
    expect(slugMarca('Dolce & Gabanna'), 'dolce_gabanna');
    expect(slugMarca('Lancôme'), 'lancome');
    expect(slugMarca('  Oscar De La Renta '), 'oscar_de_la_renta');
    expect(slugMarca('Zadig & Voltaire'), 'zadig_voltaire');
  });

  test('slugMarca con las marcas del catálogo', () {
    expect(slugMarca('Dolce & Gabanna'), 'dolce_gabanna');
    expect(slugMarca('Lataffa'), 'lataffa');
    expect(slugMarca('Fragance World'), 'fragance_world');
    expect(slugMarca('Giardini Di Toscana'), 'giardini_di_toscana');
    expect(slugMarca('Ysl'), 'ysl');
    expect(slugMarca('Zadig & Voltaire'), 'zadig_voltaire');
    expect(slugMarca('Lancome'), 'lancome');
  });
}
