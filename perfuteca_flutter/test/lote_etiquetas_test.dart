import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/models/venta.dart';

const _yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');
const _habik = Perfume(idPerfume: '13', marca: 'Lattafa', nombre: 'Habik');

void main() {
  const a = PedidoEtiquetas(idCompra: 'A', cliente: 'Ana', perfumes: [_yara, _habik]);
  const b = PedidoEtiquetas(idCompra: 'B', cliente: 'Luis', perfumes: [_yara]);

  test('un tramo por pedido con filas marcadas, en orden', () {
    final t = tramosLote([a, b], {(0, 1), (1, 0)});
    expect([for (final x in t) x.pedido], [0, 1]);
    expect([for (final x in t) x.filas], [[1], [0]]);
  });

  test('pedido sin filas marcadas no es tramo', () {
    expect(tramosLote([a, b], {(1, 0)}).single.pedido, 1);
  });

  test('al abrir: con varios pedidos, los ya impresos van desmarcados', () {
    expect(incluidasIniciales([a, b], {'B'}), {(0, 0), (0, 1)});
  });

  test('al abrir: con un solo pedido ya impreso, va marcado (reimprimir)', () {
    expect(incluidasIniciales([b], {'B'}), {(0, 0)});
  });

  test('nombre: cliente o "Pedido <id>"', () {
    expect(a.nombre, 'Ana');
    expect(const PedidoEtiquetas(idCompra: 'C9', perfumes: []).nombre, 'Pedido C9');
  });

  test('pedidosConEtiquetas deja fuera los pedidos sin perfumes del catálogo', () {
    final ordenes = [
      OrdenAgrupada(idCompra: 'A', items: const [VentaResponse(idCompra: 'A', idPerfume: '12')]),
      OrdenAgrupada(idCompra: 'B', items: const [VentaResponse(idCompra: 'B', idPerfume: '999')]),
    ];
    final p = pedidosConEtiquetas(ordenes, {'12': _yara});
    expect(p.map((e) => e.idCompra), ['A']);
    expect(p.single.perfumes, [_yara]);
  });

  test('claveFrasco / idCompraDeClave (clave vieja sin # = pedido entero)', () {
    expect(claveFrasco('A', 5), 'A#5');
    expect(idCompraDeClave('A#5'), 'A');
    expect(idCompraDeClave('A'), 'A');
  });

  test('deOrden: una clave por frasco con perfume en catálogo (fila de la hoja)', () {
    final o = OrdenAgrupada(idCompra: 'A', items: const [
      VentaResponse(idCompra: 'A', idPerfume: '12', filaSheet: 5),
      VentaResponse(idCompra: 'A', idPerfume: '999', filaSheet: 6),
      VentaResponse(idCompra: 'A', idPerfume: '13', filaSheet: 7),
    ]);
    final p = PedidoEtiquetas.deOrden(o, {'12': _yara, '13': _habik});
    expect(p.perfumes, [_yara, _habik]);
    expect(p.claves, ['A#5', 'A#7']);
    expect(p.sinCatalogo, 1);
  });

  const a2 = PedidoEtiquetas(
      idCompra: 'A', cliente: 'Ana', perfumes: [_yara, _habik], claves: ['A#1', 'A#2']);
  const b2 = PedidoEtiquetas(idCompra: 'B', cliente: 'Luis', perfumes: [_yara], claves: ['B#3']);

  test('al abrir: con varios pedidos, solo los frascos que faltan van marcados', () {
    expect(incluidasIniciales([a2, b2], {'A#1'}), {(0, 1), (1, 0)});
  });

  test('pedidoImpreso: todas sus claves, o la clave vieja del pedido', () {
    expect(pedidoImpreso({'A#1'}, a2), isFalse);
    expect(pedidoImpreso({'A#1', 'A#2'}, a2), isTrue);
    expect(pedidoImpreso({'A'}, a2), isTrue);
    expect(pedidoImpreso({'A'}, const PedidoEtiquetas(perfumes: [_yara])), isFalse);
  });

  test('frascoImpreso por clave o por clave vieja', () {
    expect(frascoImpreso({'A#2'}, a2, 1), isTrue);
    expect(frascoImpreso({'A#2'}, a2, 0), isFalse);
    expect(frascoImpreso({'A'}, a2, 0), isTrue);
  });
}
