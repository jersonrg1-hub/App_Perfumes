import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/models/perfume.dart';

// ── Filtro y orden del catálogo ───────────────────────────────────────────────
// Antes vivía en CatalogoScreen y re-ordenaba la lista completa en cada
// build (scroll, loadMore, cualquier setState). Como Provider derivado solo
// se recalcula cuando cambia la lista de perfumes, la marca o el orden.

enum CatalogoOrden { nombre, precioAsc, precioDesc, stock }

final catalogoMarcaFiltroProvider = StateProvider<String?>((ref) => null);
final catalogoOrdenProvider =
    StateProvider<CatalogoOrden>((ref) => CatalogoOrden.nombre);

final catalogoFiltradoProvider = Provider<List<Perfume>>((ref) {
  // select: no recalcular por cambios de isLoadingMore/error/total.
  final perfumes = ref.watch(catalogoProvider.select((s) => s.perfumes));
  return filtrarYOrdenarCatalogo(
    perfumes,
    marca: ref.watch(catalogoMarcaFiltroProvider),
    orden: ref.watch(catalogoOrdenProvider),
  );
});

double _minPrecio(Perfume p) => p.precios.isEmpty
    ? double.infinity
    : p.precios.values.reduce((a, b) => a < b ? a : b);

/// Filtra por [marca] (null = todas) y ordena según [orden]. Nunca muta
/// [perfumes]. Sin precio → al final en precio ascendente.
List<Perfume> filtrarYOrdenarCatalogo(
  List<Perfume> perfumes, {
  String? marca,
  CatalogoOrden orden = CatalogoOrden.nombre,
}) {
  final lista = marca == null
      ? [...perfumes]
      : perfumes.where((p) => p.marca == marca).toList();

  switch (orden) {
    case CatalogoOrden.nombre:
      lista.sort((a, b) => a.nombre.compareTo(b.nombre));
    case CatalogoOrden.precioAsc:
    case CatalogoOrden.precioDesc:
      // Precio mínimo calculado una vez por perfume, no en cada comparación.
      final min = {for (final p in lista) p.idPerfume: _minPrecio(p)};
      final signo = orden == CatalogoOrden.precioAsc ? 1 : -1;
      lista.sort((a, b) => signo * min[a.idPerfume]!.compareTo(min[b.idPerfume]!));
    case CatalogoOrden.stock:
      lista.sort((a, b) => (b.stockMl ?? 0).compareTo(a.stockMl ?? 0));
  }
  return lista;
}
