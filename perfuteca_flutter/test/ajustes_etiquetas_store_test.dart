import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/providers/ajustes_etiquetas_store.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('guarda, lee y borra el ajuste de un perfume', () async {
    final s = AjustesEtiquetasStore();
    expect(await s.perfume('12'), isNull);
    await s.guardarPerfume('12', const EtiquetaAjuste(lineas: [LineaEtiqueta('YARA')]));
    expect((await s.perfume('12'))!.lineas.single.texto, 'YARA');
    await s.borrarPerfume('12');
    expect(await s.perfume('12'), isNull);
  });

  test('guarda y lee el ajuste de una marca por slug', () async {
    final s = AjustesEtiquetasStore();
    await s.guardarMarca('prada', const MarcaAjuste(marcaArriba: false));
    expect((await s.marca('prada'))!.marcaArriba, isFalse);
    expect(await s.marca('dior'), isNull);
  });
}
