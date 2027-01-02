import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';

/// Un pedido del lote: un perfume por frasco. Sin [idCompra] = ficha del perfume.
class PedidoEtiquetas {
  const PedidoEtiquetas({this.idCompra, this.cliente, required this.perfumes, this.sinCatalogo = 0});

  factory PedidoEtiquetas.deOrden(OrdenAgrupada o, Map<String, Perfume> perfumesMap) {
    final e = perfumesParaEtiquetas(o, perfumesMap);
    return PedidoEtiquetas(
        idCompra: o.idCompra, cliente: o.comprador, perfumes: e.perfumes, sinCatalogo: e.sinCatalogo);
  }

  final String? idCompra;
  final String? cliente;
  final List<Perfume> perfumes;

  /// Frascos sin perfume en el catálogo (sin etiqueta).
  final int sinCatalogo;

  String get nombre {
    final c = cliente?.trim() ?? '';
    return c.isNotEmpty ? c : 'Pedido ${idCompra ?? ''}'.trim();
  }
}

/// Lo que sale seguido de un pedido: sus filas marcadas, en orden.
class TramoLote {
  const TramoLote(this.pedido, this.filas);
  final int pedido;
  final List<int> filas;
}

/// Un tramo por pedido con al menos una fila en [incluidas] ((pedido, fila)).
List<TramoLote> tramosLote(List<PedidoEtiquetas> pedidos, Set<(int, int)> incluidas) => [
      for (var p = 0; p < pedidos.length; p++)
        if (pedidos[p].perfumes.indexed.any((e) => incluidas.contains((p, e.$1))))
          TramoLote(p, [
            for (var f = 0; f < pedidos[p].perfumes.length; f++)
              if (incluidas.contains((p, f))) f,
          ]),
    ];

/// Filas marcadas al abrir: todas; con varios pedidos, menos las de los ya impresos.
Set<(int, int)> incluidasIniciales(List<PedidoEtiquetas> pedidos, Set<String> impresos) => {
      for (var p = 0; p < pedidos.length; p++)
        if (pedidos.length == 1 || !impresos.contains(pedidos[p].idCompra))
          for (var f = 0; f < pedidos[p].perfumes.length; f++) (p, f),
    };

/// Pedidos con al menos una etiqueta, en el orden recibido.
List<PedidoEtiquetas> pedidosConEtiquetas(
        List<OrdenAgrupada> ordenes, Map<String, Perfume> perfumesMap) =>
    [
      for (final o in ordenes) PedidoEtiquetas.deOrden(o, perfumesMap),
    ].where((p) => p.perfumes.isNotEmpty).toList();
