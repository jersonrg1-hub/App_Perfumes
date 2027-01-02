import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Segundos entre un pedido y el siguiente en modo continuo.
const kSegundosContinuo = 5;

/// "Seguir solo entre pedidos" del menú de etiquetas; prendido por defecto.
class ContinuoEtiquetasNotifier extends AsyncNotifier<bool> {
  static const _k = 'etiquetas_continuo';

  @override
  Future<bool> build() async => (await SharedPreferences.getInstance()).getBool(_k) ?? true;

  Future<void> cambiar(bool continuo) async {
    state = AsyncData(continuo);
    await (await SharedPreferences.getInstance()).setBool(_k, continuo);
  }
}

final continuoEtiquetasProvider =
    AsyncNotifierProvider<ContinuoEtiquetasNotifier, bool>(ContinuoEtiquetasNotifier.new);
