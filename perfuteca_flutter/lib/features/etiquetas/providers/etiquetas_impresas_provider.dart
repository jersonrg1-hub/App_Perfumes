import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pedidos (idCompra) con sus etiquetas ya impresas. Solo en el celular.
class EtiquetasImpresasNotifier extends AsyncNotifier<Set<String>> {
  static const _k = 'etiquetas_impresas';

  @override
  Future<Set<String>> build() async =>
      ((await SharedPreferences.getInstance()).getStringList(_k) ?? const <String>[]).toSet();

  Future<void> marcar(String idCompra) async {
    final actual = await future;
    if (actual.contains(idCompra)) return;
    await _guardar({...actual, idCompra});
  }

  /// Quita los que ya no están en Pendientes (entregados o anulados).
  Future<void> podar(Set<String> vigentes) async {
    final actual = await future;
    final quedan = actual.intersection(vigentes);
    if (quedan.length == actual.length) return;
    await _guardar(quedan);
  }

  Future<void> _guardar(Set<String> ids) async {
    state = AsyncData(ids);
    await (await SharedPreferences.getInstance()).setStringList(_k, ids.toList()..sort());
  }
}

final etiquetasImpresasProvider =
    AsyncNotifierProvider<EtiquetasImpresasNotifier, Set<String>>(EtiquetasImpresasNotifier.new);
