import 'dart:async';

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
    // 100 ms amontonaba consultas ('Future already completed'); 200 ms es el
    // punto medio (2027-01-01). Si ese error vuelve, regresar a 300.
    statusPollIntervalMs: 200,
    statusTimeoutMs: 15000,
  );

  /// Tras salir de la pantalla la conexión queda abierta este rato; luego
  /// se suelta para que la app de Niimbot pueda conectarse.
  static const _esperaSoltar = Duration(minutes: 2);

  NiimbotBluetoothClient? _cliente;
  BluetoothDevice? _dispositivo;
  Timer? _temporizador;

  /// Hay una etiqueta saliendo: soltar espera a que termine.
  bool _imprimiendo = false;

  @override
  void soltar() {
    _temporizador?.cancel();
    _temporizador = Timer(_esperaSoltar, () {
      if (_imprimiendo) {
        soltar();
      } else {
        unawaited(desconectar());
      }
    });
  }

  @override
  Future<void> conectar() async {
    _temporizador?.cancel();
    _temporizador = null;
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

  /// Conecta con [d] y confirma el modelo. Si falla, cierra el enlace GATT
  /// (si queda abierto, la impresora deja de anunciarse).
  Future<bool> _intentar(BluetoothDevice d) async {
    await desconectar(); // cliente viejo colgado
    final c = NiimbotBluetoothClient()..setDevice(d);
    try {
      await c.connect();
    } catch (_) {
      await _cerrar(c, d);
      return false;
    }
    // connect() se traga el error de fetchPrinterInfo: sin modelo, el
    // cabezal sería 384 px y los paquetes saldrían mal.
    if (c.getModelMetadata() == null) {
      try {
        await c.fetchPrinterInfo();
      } catch (_) {}
    }
    if (c.getModelMetadata() == null) {
      await _cerrar(c, d);
      throw const ImpresoraException(
          'No pude leer el modelo de la impresora. Apágala y enciéndela, y reintenta.');
    }
    _cliente = c;
    _dispositivo = d;
    return true;
  }

  static Future<void> _cerrar(NiimbotBluetoothClient c, BluetoothDevice? d) async {
    try {
      await c.dispose();
    } catch (_) {}
    try {
      await d?.disconnect();
    } catch (_) {}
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
    _imprimiendo = true;
    AbstractPrintTask? tarea;
    try {
      tarea = c.createPrintTask(_opciones) ??
          c.abstraction.newPrintTask(PrintTaskName.d110mV4, _opciones);
      await tarea.printInit();
      await tarea.printPage(pagina.toEncodedImage(), 1);
      await tarea.waitForFinished();
      await tarea.printEnd();
    } catch (err) {
      // Cerrar el trabajo a medias; si ni eso responde, desconectar para que
      // el reintento empiece con una conexión limpia.
      var cerrado = false;
      try {
        if (tarea != null) {
          await tarea.printEnd();
          cerrado = true;
        }
      } catch (_) {}
      if (!cerrado) await desconectar();
      throw ImpresoraException(_traducir(err));
    } finally {
      _imprimiendo = false;
      if (identical(_cliente, c)) c.startHeartbeat();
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
    _temporizador?.cancel();
    _temporizador = null;
    final c = _cliente, d = _dispositivo;
    _cliente = null;
    _dispositivo = null;
    if (c == null) return;
    await _cerrar(c, d);
  }
}
