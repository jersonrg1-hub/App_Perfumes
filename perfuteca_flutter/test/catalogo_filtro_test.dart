import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_filtro_provider.dart';
import 'package:perfuteca/models/perfume.dart';

const _a = Perfume(idPerfume: '1', marca: 'Dior', nombre: 'Sauvage',
    precio2ml: 12, precio5ml: 25, stockMl: 30);
const _b = Perfume(idPerfume: '2', marca: 'Chanel', nombre: 'Bleu',
    precio5ml: 20, stockMl: 80);
const _c = Perfume(idPerfume: '3', marca: 'Dior', nombre: 'Aqua', stockMl: 5);
const _todos = [_a, _b, _c];

List<String> _ids(List<Perfume> l) => l.map((p) => p.idPerfume).toList();

void main() {
  test('nombre A-Z por defecto, sin mutar la lista original', () {
    final original = [..._todos];
    expect(_ids(filtrarYOrdenarCatalogo(original)), ['3', '2', '1']);
    expect(_ids(original), ['1', '2', '3']);
  });

  test('filtra por marca', () {
    expect(_ids(filtrarYOrdenarCatalogo(_todos, marca: 'Dior')), ['3', '1']);
  });

  test('precio ascendente usa el mínimo; sin precio al final', () {
    expect(_ids(filtrarYOrdenarCatalogo(_todos, orden: CatalogoOrden.precioAsc)),
        ['1', '2', '3']);
  });

  test('precio descendente: sin precio primero (infinity)', () {
    expect(_ids(filtrarYOrdenarCatalogo(_todos, orden: CatalogoOrden.precioDesc)),
        ['3', '2', '1']);
  });

  test('más stock primero', () {
    expect(_ids(filtrarYOrdenarCatalogo(_todos, orden: CatalogoOrden.stock)),
        ['2', '1', '3']);
  });
}
