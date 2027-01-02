import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_layout.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';

/// Medidor falso: cada carácter mide 0,7 a tamaño 1.
double medir(String t) => t.length * 0.7;

void main() {
  test('una línea corta queda limitada por el alto', () {
    final l = calcularLayout(const [LineaEtiqueta('YARA')], medir: medir);
    // alto 120 / 0,70 = 171 > tamMax 80 → 80; ancho 4*0,7*80 = 224 <= 240
    expect(l.single.tamano, 80);
  });

  test('línea larga queda limitada por el ancho', () {
    final l = calcularLayout(const [LineaEtiqueta('IRRESISTIBLE')], medir: medir);
    // 240 / (12*0,7) = 28,57 → bajando de a 0,5 desde 80: 28,5
    expect(l.single.tamano, 28.5);
  });

  test('línea chica mide 0,6 del tamaño base', () {
    final l = calcularLayout(
        const [LineaEtiqueta('SOLO ELLA'), LineaEtiqueta('EDP', chica: true)],
        medir: medir);
    expect(l[1].tamano, closeTo(l[0].tamano * 0.6, 0.001));
  });

  test('las líneas quedan centradas en el alto y en orden', () {
    final l = calcularLayout(
        const [LineaEtiqueta('MISS DIOR'), LineaEtiqueta('ESSENCE')],
        medir: medir);
    expect(l[0].baseline, lessThan(l[1].baseline));
    final arriba = l[0].baseline - l[0].tamano * 0.70;
    final abajo = kAltoNombre + kTopNombre - l[1].baseline;
    expect((arriba - kTopNombre - abajo).abs(), lessThan(0.01));
  });

  test('marca arriba: la primera línea llega a 1,25× si cabe a lo ancho', () {
    final l = calcularLayout(
        const [LineaEtiqueta('PRADA'), LineaEtiqueta('PARADOXE INTENSE')],
        medir: medir,
        marcaArriba: true);
    expect(l[0].tamano, closeTo(l[1].tamano * 1.25, 0.001));
  });

  test('lineasAutomaticas corta en 2 cuando da letra más grande', () {
    final ls = lineasAutomaticas(
        nombre: 'Eclaire Banoffi', marca: 'Lattafa', marcaArriba: false, medir: medir);
    expect(ls.map((e) => e.texto), ['ECLAIRE', 'BANOFFI']);
  });

  test('lineasAutomaticas con marca arriba pone la marca primero', () {
    final ls = lineasAutomaticas(
        nombre: 'Paradoxe Intense', marca: 'Prada', marcaArriba: true, medir: medir);
    expect(ls.first.texto, 'PRADA');
    expect(ls.length, inInclusiveRange(2, 3));
  });
}
