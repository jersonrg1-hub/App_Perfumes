import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:niim_blue_flutter/niim_blue_flutter.dart';
// PrintTaskName no se exporta desde el barrel de la librería.
// ignore: implementation_imports
import 'package:niim_blue_flutter/src/print_tasks/print_task_factory.dart' show PrintTaskName;
import 'package:perfuteca/features/etiquetas/impresion/codificar_d11h.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D11_H por BLE con niim_blue_flutter. Config probada con niim.blue el
/// 2027-01-01: tarea D110M_V4, densidad 3, etiqueta con espacios.
class NiimbotImpresora implements ImpresoraEtiquetas {
  static const _kDispositivo = 'niimbot_dispositivo';
  static const _opciones = PrintOptions(
    totalPages: 1,
    density: 3,
    labelType: LabelType.withGaps,
    statusPollIntervalMs: 100,
    statusTimeoutMs: 15000,
  );

  NiimbotBluetoothClient? _cliente;

  @override
  Future<void> conectar() async {
    if (_cliente?.isConnected() ?? false) return;

    final permisos = await [Permission.bluetoothScan, Permission.bluetoothConnect].request();
    if (permisos.values.any((s) => !s.isGranted)) {
      throw const ImpresoraException(
          'Falta el permiso de Bluetooth. Actívalo en Ajustes → Apps → Perfuteca.');
    }
    if (await FlutterBluePlus.adapterState.first != BluetoothAdapterState.on) {
      throw const ImpresoraException('El Bluetooth está apagado. Enciéndelo y reintenta.');
    }

    final prefs = await SharedPreferences.getInstance();
    final guardado = prefs.getString(_kDispositivo);
    if (guardado != null && await _intentar(BluetoothDevice.fromId(guardado))) return;

    final encontrados = await NiimbotBluetoothClient.listDevices(timeout: const Duration(seconds: 4));
    final d11 = encontrados.where((d) => d.platformName.toUpperCase().startsWith('D11'));
    for (final d in d11) {
      if (await _intentar(d)) {
        await prefs.setString(_kDispositivo, d.remoteId.str);
        return;
      }
    }
    throw const ImpresoraException(
        'No encontré la impresora. Revisa que esté encendida y cierra la app de Niimbot '
        '(la impresora acepta una sola conexión).');
  }

  Future<bool> _intentar(BluetoothDevice d) async {
    try {
      final c = NiimbotBluetoothClient()..setDevice(d);
      await c.connect();
      _cliente = c;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> imprimirUna(EtiquetaBits e) async {
    final c = _cliente;
    if (c == null || !c.isConnected()) {
      throw const ImpresoraException('Se perdió la conexión con la impresora.');
    }
    final filas = rotarParaD11H(e.bits, ancho: e.ancho, alto: e.alto);
    final pagina = PrintPage(e.alto, e.ancho)..pixels = filas;

    c.stopHeartbeat();
    c.packetIntervalMs = 0;
    try {
      final tarea = c.createPrintTask(_opciones) ??
          c.abstraction.newPrintTask(PrintTaskName.d110mV4, _opciones);
      await tarea.printInit();
      await tarea.printPage(pagina.toEncodedImage(), 1);
      await tarea.waitForFinished();
      await tarea.printEnd();
    } catch (err) {
      throw ImpresoraException(_traducir(err));
    } finally {
      c.startHeartbeat();
    }
  }

  String _traducir(Object err) {
    final s = err.toString().toLowerCase();
    if (s.contains('timeout')) return 'La impresora no respondió a tiempo. Revisa que tenga etiquetas y la tapa cerrada.';
    if (s.contains('disconnect')) return 'Se perdió la conexión con la impresora.';
    return 'Error de la impresora: $err';
  }

  @override
  Future<void> desconectar() async {
    final c = _cliente;
    _cliente = null;
    if (c == null) return;
    try {
      await c.disconnect();
    } catch (_) {}
  }
}
