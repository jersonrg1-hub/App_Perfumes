import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';

/// Clave de un frasco en "etiquetas impresas": su fila de venta en la hoja.
String claveFrasco(String idCompra, int filaSheet) => '$idCompra#$filaSheet';

/// `idCompra` de una clave de frasco. Una clave sin `#` (guardada antes de
/// recordar por frasco) ya es un `idCompra`: vale por el pedido entero.
String idCompraDeClave(String clave) {
  final i = clave.lastIndexOf('#');
  return i < 0 ? clave : clave.substring(0, i);
}

/// Un perfume por frasco (cada fila de venta es un frasco), con su clave
/// ([claveFrasco]). Los ítems cuyo perfume no está en el catálogo no tienen
/// etiqueta: se cuentan para avisar.
({List<Perfume> perfumes, List<String> claves, int sinCatalogo}) perfumesParaEtiquetas(
  OrdenAgrupada orden,
  Map<String, Perfume> perfumesMap,
) {
  final perfumes = <Perfume>[];
  final claves = <String>[];
  var sin = 0;
  for (final e in orden.itemsConNormId) {
    final p = perfumeDeItem(e, perfumesMap);
    if (p == null) {
      sin++;
    } else {
      perfumes.add(p);
      claves.add(claveFrasco(orden.idCompra, e.item.filaSheet));
    }
  }
  return (perfumes: perfumes, claves: claves, sinCatalogo: sin);
}
