import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';

void main() {
  test('EtiquetaAjuste ida y vuelta JSON', () {
    const a = EtiquetaAjuste(
      lineas: [
        LineaEtiqueta('MISS DIOR'),
        LineaEtiqueta('BLOOMING BOUQUET', chica: true),
      ],
      imagenPropiaPath: '/x/y.png',
    );
    final b = EtiquetaAjuste.fromJson(a.toJson());
    expect(b.lineas.length, 2);
    expect(b.lineas[1].texto, 'BLOOMING BOUQUET');
    expect(b.lineas[1].chica, isTrue);
    expect(b.imagenPropiaPath, '/x/y.png');
  });

  test('MarcaAjuste ida y vuelta JSON, campos opcionales', () {
    final m = MarcaAjuste.fromJson(const MarcaAjuste(marcaArriba: false).toJson());
    expect(m.marcaArriba, isFalse);
    expect(m.logoPropioPath, isNull);
  });
}
