import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Que la pantalla no se apague mientras sale un lote largo (apagada, la app
/// pasa a segundo plano y el Bluetooth puede cortarse).
abstract class PantallaEncendida {
  Future<void> mantener(bool encendida);
}

class PantallaWakelock implements PantallaEncendida {
  @override
  Future<void> mantener(bool encendida) async {
    try {
      await WakelockPlus.toggle(enable: encendida);
    } catch (_) {}
  }
}

final pantallaEncendidaProvider = Provider<PantallaEncendida>((ref) => PantallaWakelock());
