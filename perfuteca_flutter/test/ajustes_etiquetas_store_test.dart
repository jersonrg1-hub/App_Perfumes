import 'dart:io';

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

  test('volver a la original borra la imagen propia del celular', () async {
    final dir = await Directory.systemTemp.createTemp('etiq');
    addTearDown(() => dir.delete(recursive: true));
    final img = File('${dir.path}/perfume_12.png')..writeAsBytesSync([1, 2, 3]);
    final store = AjustesEtiquetasStore();
    await store.guardarPerfume('12', EtiquetaAjuste(imagenPropiaPath: img.path));
    await store.borrarPerfume('12');
    expect(img.existsSync(), isFalse);
  });

  test('reemplazar la imagen por líneas borra la imagen; misma ruta no se borra', () async {
    final dir = await Directory.systemTemp.createTemp('etiq');
    addTearDown(() => dir.delete(recursive: true));
    final img = File('${dir.path}/perfume_12.png')..writeAsBytesSync([1]);
    final store = AjustesEtiquetasStore();
    await store.guardarPerfume('12', EtiquetaAjuste(imagenPropiaPath: img.path));
    // Elegir otra foto reusa la ruta: el archivo sigue.
    await store.guardarPerfume('12', EtiquetaAjuste(imagenPropiaPath: img.path));
    expect(img.existsSync(), isTrue);
    await store.guardarPerfume('12', const EtiquetaAjuste(lineas: [LineaEtiqueta('YARA')]));
    expect(img.existsSync(), isFalse);
  });
}
