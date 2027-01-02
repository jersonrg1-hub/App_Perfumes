import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';

/// Un perfume por frasco (cada fila de venta es un frasco). Los ítems cuyo
/// perfume no está en el catálogo no tienen etiqueta: se cuentan para avisar.
({List<Perfume> perfumes, int sinCatalogo}) perfumesParaEtiquetas(
  OrdenAgrupada orden,
  Map<String, Perfume> perfumesMap,
) {
  final perfumes = <Perfume>[];
  var sin = 0;
  for (final e in orden.itemsConNormId) {
    final p = perfumeDeItem(e, perfumesMap);
    if (p == null) {
      sin++;
    } else {
      perfumes.add(p);
    }
  }
  return (perfumes: perfumes, sinCatalogo: sin);
}
