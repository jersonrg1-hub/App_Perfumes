import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Frascos con su etiqueta ya impresa ([claveFrasco]; una clave sin `#` es un
/// pedido entero, guardado antes de recordar por frasco). Solo en el celular.
class EtiquetasImpresasNotifier extends AsyncNotifier<Set<String>> {
  static const _k = 'etiquetas_impresas';

  @override
  Future<Set<String>> build() async =>
      ((await SharedPreferences.getInstance()).getStringList(_k) ?? const <String>[]).toSet();

  Future<void> marcar(Iterable<String> claves) async {
    await future;
    // El estado, no el future: otra marca pudo entrar mientras esperaba.
    final actual = state.requireValue;
    final nuevo = {...actual, ...claves};
    if (nuevo.length == actual.length) return;
    await _guardar(nuevo);
  }

  /// Quita las de pedidos que ya no están en Pendientes (entregados o anulados).
  Future<void> podar(Set<String> vigentes) async {
    await future;
    final actual = state.requireValue;
    final quedan = {
      for (final c in actual)
        if (vigentes.contains(idCompraDeClave(c))) c,
    };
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
