// Evaluación del parser Shalom sobre el OCR de vouchers reales.
// No es un test del CI: vive en tool/ y solo corre a mano.
//
//   $env:OCR_JSON='ruta/ocr.json'; $env:OUT='ruta/resultado.json'
//   flutter test tool/eval_shalom_test.dart
//
// ocr.json sale de herramientas/ocr_lab (ML Kit en el celular). Repite el
// flujo de leerComprobanteShalom: texto crudo, completado con el rearmado por
// filas, y combinado con la pasada sobre la copia ampliada (<foto>__amp.png).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';

ComprobanteShalom _pasada(Map<String, dynamic> e) {
  final lineas = <LineaOcr>[
    for (final l in (e['lineas'] as List).cast<Map<String, dynamic>>())
      (
        texto: l['t'] as String,
        izq: (l['izq'] as num).toDouble(),
        arriba: (l['arriba'] as num).toDouble(),
        abajo: (l['abajo'] as num).toDouble(),
      ),
  ];
  return parsearComprobanteShalom(e['texto'] as String)
      .completarCon(parsearComprobanteShalom(unirPorFilas(lineas)));
}

void main() {
  test('eval', () {
    final entrada = Platform.environment['OCR_JSON'];
    if (entrada == null) return;
    final datos = (jsonDecode(File(entrada).readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    final porArchivo = {for (final e in datos) e['archivo'] as String: e};
    final salida = <Map<String, dynamic>>[];
    for (final e in datos) {
      final nombre = e['archivo'] as String;
      if (nombre.contains('__amp') || e['error'] != null) continue;
      final orig = _pasada(e);
      final ampE = porArchivo[nombre.replaceFirst(RegExp(r'\.\w+$'), '__amp.png')];
      final deAmp = ampE != null && ampE['error'] == null ? _pasada(ampE) : null;
      final c = deAmp == null ? orig : combinarPasadas(orig, deAmp);
      salida.add({
        'archivo': nombre,
        'orden': c.orden,
        'confirmada': c.ordenConfirmada,
        'codigo': c.codigo,
        'destinatario': c.destinatario,
        'agencia': agenciaDeZona(c.zonaDestino),
        'parcial': c.ordenParcial,
        'codigoConfirmado': c.codigoConfirmado,
        'orden_o': orig.orden,
        'codigo_o': orig.codigo,
        'orden_a': deAmp?.orden ?? '',
        'codigo_a': deAmp?.codigo ?? '',
      });
    }
    File(Platform.environment['OUT']!)
        .writeAsStringSync(const JsonEncoder.withIndent(' ').convert(salida));
  });
}
