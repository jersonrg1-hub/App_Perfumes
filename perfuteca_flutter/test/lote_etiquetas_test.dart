import 'package:flutter_test/flutter_test.dart';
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
}
