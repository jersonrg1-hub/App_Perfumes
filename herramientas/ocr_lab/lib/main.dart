// Mini-app de laboratorio: pasa ML Kit (el mismo OCR que Perfuteca) sobre
// todas las fotos de <documentos de la app>/fotos y guarda el texto y
// las líneas con su posición en ocr.json, para analizarlo en la PC.
//
//   adb push <carpeta>/. /data/local/tmp/fotos/
//   adb shell run-as com.perfuteca.ocrlab cp -r /data/local/tmp/fotos app_flutter/
//   (abrir la app, esperar "Listo")
//   adb exec-out run-as com.perfuteca.ocrlab cat app_flutter/ocr.json > ocr.json
//
// (Android/data no sirve: la carpeta que crea adb la app no la puede leer.)
//
// No comparte id con Perfuteca: instalarla no toca la app ni sus datos.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';

void main() => runApp(const MaterialApp(home: Lab()));

class Lab extends StatefulWidget {
  const Lab({super.key});
  @override
  State<Lab> createState() => _LabState();
}

class _LabState extends State<Lab> {
  String estado = 'Iniciando…';

  @override
  void initState() {
    super.initState();
    _correr();
  }

  Future<void> _correr() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/fotos');
    if (!dir.existsSync()) {
      setState(() => estado = 'Falta la carpeta ${dir.path}');
      return;
    }
    final fotos = dir
        .listSync()
        .whereType<File>()
        .where((f) => RegExp(r'\.(jpe?g|png)$', caseSensitive: false).hasMatch(f.path))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final lector = TextRecognizer(script: TextRecognitionScript.latin);
    final salida = <Map<String, dynamic>>[];
    for (var i = 0; i < fotos.length; i++) {
      final f = fotos[i];
      setState(() => estado = '${i + 1}/${fotos.length}');
      try {
        final r = await lector.processImage(InputImage.fromFilePath(f.path));
        salida.add({
          'archivo': f.uri.pathSegments.last,
          'texto': r.text,
          'lineas': [
            for (final b in r.blocks)
              for (final l in b.lines)
                {
                  't': l.text,
                  'izq': l.boundingBox.left,
                  'arriba': l.boundingBox.top,
                  'abajo': l.boundingBox.bottom,
                },
          ],
        });
      } catch (e) {
        salida.add({'archivo': f.uri.pathSegments.last, 'error': '$e'});
      }
    }
    await lector.close();
    await File('${base.path}/ocr.json')
        .writeAsString(const JsonEncoder.withIndent(' ').convert(salida));
    setState(() => estado = 'Listo: ${fotos.length} fotos');
  }

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(estado, style: const TextStyle(fontSize: 24))));
}
