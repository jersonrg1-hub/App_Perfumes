import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibration/vibration.dart';

enum TipoAviso { pedidoListo, loteListo, fallo }

/// Vibración de cada aviso (ms: espera, vibra, espera, vibra…): distinta para
/// saber qué pasó sin mirar la pantalla.
List<int> patronAviso(TipoAviso t) => switch (t) {
      TipoAviso.pedidoListo => const [0, 250],
      TipoAviso.loteListo => const [0, 250, 150, 250],
      TipoAviso.fallo => const [0, 600, 200, 600, 200, 600],
    };

/// Qué aviso toca al volver de imprimir un pedido (null = ninguno). Una sola
/// etiqueta no avisa al terminar: la usuaria la está mirando.
TipoAviso? avisoAlTerminar({
  required FaseImpresion fase,
  required bool quedanPedidos,
  required int etiquetasLote,
}) =>
    switch (fase) {
      FaseImpresion.error => TipoAviso.fallo,
      FaseImpresion.terminada when quedanPedidos => TipoAviso.pedidoListo,
      FaseImpresion.terminada when etiquetasLote > 1 => TipoAviso.loteListo,
      _ => null,
    };

abstract class AvisoEtiquetas {
  Future<void> avisar(TipoAviso tipo);
}

/// Tono de notificación del celular (en silencio no suena) + vibración.
class AvisoSonidoVibracion implements AvisoEtiquetas {
  @override
  Future<void> avisar(TipoAviso tipo) async {
    try {
      await FlutterRingtonePlayer().playNotification();
    } catch (_) {}
    try {
      if (await Vibration.hasVibrator()) await Vibration.vibrate(pattern: patronAviso(tipo));
    } catch (_) {}
  }
}

final avisoEtiquetasProvider = Provider<AvisoEtiquetas>((ref) => AvisoSonidoVibracion());

/// "Avisos con sonido" del menú de etiquetas; prendido por defecto.
class AvisosEtiquetasActivosNotifier extends AsyncNotifier<bool> {
  static const _k = 'etiquetas_avisos';

  @override
  Future<bool> build() async => (await SharedPreferences.getInstance()).getBool(_k) ?? true;

  Future<void> cambiar(bool activos) async {
    state = AsyncData(activos);
    await (await SharedPreferences.getInstance()).setBool(_k, activos);
  }
}

final avisosEtiquetasActivosProvider =
    AsyncNotifierProvider<AvisosEtiquetasActivosNotifier, bool>(AvisosEtiquetasActivosNotifier.new);
