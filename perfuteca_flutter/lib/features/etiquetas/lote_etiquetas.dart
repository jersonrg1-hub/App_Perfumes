import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';

/// Un pedido del lote: un perfume por frasco. Sin [idCompra] = ficha del perfume.
class PedidoEtiquetas {
  const PedidoEtiquetas({
    this.idCompra,
    this.cliente,
    required this.perfumes,
    this.claves = const [],
    this.sinCatalogo = 0,
  });

  factory PedidoEtiquetas.deOrden(OrdenAgrupada o, Map<String, Perfume> perfumesMap) {
    final e = perfumesParaEtiquetas(o, perfumesMap);
    return PedidoEtiquetas(
        idCompra: o.idCompra,
        cliente: o.comprador,
        perfumes: e.perfumes,
        claves: e.claves,
        sinCatalogo: e.sinCatalogo);
  }

  final String? idCompra;
  final String? cliente;
  final List<Perfume> perfumes;

  /// Clave de cada frasco ([claveFrasco]), en paralelo a [perfumes]. Vacía =
  /// no se recuerda (etiqueta suelta desde la ficha del perfume).
  final List<String> claves;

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

/// El frasco [fila] de [p] ya salió: su clave, o la clave vieja del pedido entero.
bool frascoImpreso(Set<String> impresos, PedidoEtiquetas p, int fila) =>
    (p.idCompra != null && impresos.contains(p.idCompra)) ||
    (fila < p.claves.length && impresos.contains(p.claves[fila]));

/// Todos los frascos de [p] ya salieron.
bool pedidoImpreso(Set<String> impresos, PedidoEtiquetas p) =>
    p.perfumes.isNotEmpty &&
    [for (var f = 0; f < p.perfumes.length; f++) f].every((f) => frascoImpreso(impresos, p, f));

/// Filas marcadas al abrir: todas; con varios pedidos, menos los frascos ya impresos.
Set<(int, int)> incluidasIniciales(List<PedidoEtiquetas> pedidos, Set<String> impresos) => {
      for (var p = 0; p < pedidos.length; p++)
        for (var f = 0; f < pedidos[p].perfumes.length; f++)
          if (pedidos.length == 1 || !frascoImpreso(impresos, pedidos[p], f)) (p, f),
    };

/// Pedidos con al menos una etiqueta, en el orden recibido.
List<PedidoEtiquetas> pedidosConEtiquetas(
        List<OrdenAgrupada> ordenes, Map<String, Perfume> perfumesMap) =>
    [
      for (final o in ordenes) PedidoEtiquetas.deOrden(o, perfumesMap),
    ].where((p) => p.perfumes.isNotEmpty).toList();
