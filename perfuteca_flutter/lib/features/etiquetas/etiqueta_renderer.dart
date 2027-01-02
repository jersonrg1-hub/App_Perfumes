import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_layout.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';

const int kAnchoEtiqueta = 472; // 40 mm a 300 dpi
const int kAltoEtiqueta = 136; // área imprimible D11_H (12 mm)
const String kFuenteEtiqueta = 'MontserratEtiqueta';
const int kUmbralNegro = 140; // probado en la D11_H con niim.blue

/// Imágenes que el renderer necesita. [cargarImagen] recibe un asset o una
/// ruta de archivo (según la fuente) y devuelve una imagen NUEVA en cada
/// llamada: renderEtiqueta la libera al terminar. [franjaPerfuteca] es
/// compartida y nunca se libera aquí.
class RecursosEtiqueta {
  const RecursosEtiqueta({required this.franjaPerfuteca, required this.cargarImagen});
  final ui.Image franjaPerfuteca;
  final Future<ui.Image> Function(String assetORuta) cargarImagen;
}

/// Ancho del texto a tamaño 1 con la fuente real (se mide a 100 y se divide).
double medirTextoEtiqueta(String texto) {
  final tp = TextPainter(
    text: TextSpan(
        text: texto,
        style: const TextStyle(
            fontFamily: kFuenteEtiqueta, fontSize: 100, fontWeight: FontWeight.w800)),
    textDirection: TextDirection.ltr,
  )..layout();
  return tp.width / 100;
}

/// Cortes automáticos de una generada, medidos con la fuente real.
List<LineaEtiqueta> lineasAutomaticasDe(FuenteGenerada f) => lineasAutomaticas(
      nombre: f.nombre,
      marca: f.marca,
      marcaArriba: f.marcaArriba,
      medir: medirTextoEtiqueta,
    );

Future<ui.Image> renderEtiqueta(FuenteEtiqueta fuente, RecursosEtiqueta r) async {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  const todo = ui.Rect.fromLTWH(0, 0, kAnchoEtiqueta * 1.0, kAltoEtiqueta * 1.0);
  c.drawRect(todo, ui.Paint()..color = const ui.Color(0xFFFFFFFF));

  final cargadas = <ui.Image>[];
  Future<ui.Image> cargar(String assetORuta) async {
    final img = await r.cargarImagen(assetORuta);
    cargadas.add(img);
    return img;
  }

  try {
    switch (fuente) {
      case FuenteArchivo(:final path):
        _dibujarLlenando(c, await cargar(path), todo);
      case FuenteAsset(:final asset):
        _dibujarLlenando(c, await cargar(asset), todo);
      case FuenteGenerada():
        await _dibujarGenerada(c, fuente, r, cargar);
    }
    final picture = rec.endRecording();
    try {
      return await picture.toImage(kAnchoEtiqueta, kAltoEtiqueta);
    } finally {
      picture.dispose();
    }
  } finally {
    for (final img in cargadas) {
      img.dispose();
    }
  }
}

void _dibujarLlenando(ui.Canvas c, ui.Image img, ui.Rect destino) => c.drawImageRect(
      img,
      ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      destino,
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );

/// Encaja [img] en [caja] manteniendo proporción, centrada.
void _dibujarEncajando(ui.Canvas c, ui.Image img, ui.Rect caja) {
  final esc = [caja.width / img.width, caja.height / img.height].reduce((a, b) => a < b ? a : b);
  final w = img.width * esc, h = img.height * esc;
  _dibujarLlenando(
      c, img, ui.Rect.fromLTWH(caja.left + (caja.width - w) / 2, caja.top + (caja.height - h) / 2, w, h));
}

TextPainter _texto(String t, double tamano) => TextPainter(
      text: TextSpan(
          text: t,
          style: TextStyle(
              fontFamily: kFuenteEtiqueta,
              fontSize: tamano,
              fontWeight: FontWeight.w800,
              color: const ui.Color(0xFF000000),
              height: 1)),
      textDirection: TextDirection.ltr,
    )..layout();

Future<void> _dibujarGenerada(ui.Canvas c, FuenteGenerada f, RecursosEtiqueta r,
    Future<ui.Image> Function(String) cargar) async {
  // Logo (x 4–137, margen vertical 6)
  const cajaLogo = ui.Rect.fromLTRB(4, 6, 137, kAltoEtiqueta - 6.0);
  switch (f.logo) {
    case LogoAsset(:final asset):
      _dibujarEncajando(c, await cargar(asset), cajaLogo);
    case LogoArchivo(:final path):
      _dibujarEncajando(c, await cargar(path), cajaLogo);
    case LogoTexto(:final texto):
      final ancho = medirTextoEtiqueta(texto);
      final tam = (cajaLogo.width / (ancho == 0 ? 1 : ancho)).clamp(6.0, 22.0);
      final tp = _texto(texto, tam);
      tp.paint(c, ui.Offset(cajaLogo.center.dx - tp.width / 2, cajaLogo.center.dy - tp.height / 2));
  }

  // Franja "Perfuteca" (x 386–472, toda la altura)
  _dibujarLlenando(c, r.franjaPerfuteca,
      const ui.Rect.fromLTWH(386, 0, kAnchoEtiqueta - 386.0, kAltoEtiqueta * 1.0));

  // Nombre
  final lineas = f.lineas ?? lineasAutomaticasDe(f);
  final layout = calcularLayout(lineas, medir: medirTextoEtiqueta, marcaArriba: f.marcaArriba);
  const centroX = kXNombre + kAnchoNombre / 2;
  for (final l in layout) {
    final tp = _texto(l.texto, l.tamano);
    final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(c, ui.Offset(centroX - tp.width / 2, l.baseline - base));
  }
}

/// Bits fila por fila (1 = negro), 472×136, con el umbral probado en la D11_H.
Future<List<int>> aMonocromo(ui.Image img) async {
  final data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final px = data.buffer.asUint8List();
  final out = List<int>.filled(img.width * img.height, 0);
  for (var i = 0; i < out.length; i++) {
    final r = px[i * 4], g = px[i * 4 + 1], b = px[i * 4 + 2], a = px[i * 4 + 3];
    if (a < 128) continue; // transparente = blanco
    out[i] = (r * 299 + g * 587 + b * 114) ~/ 1000 < kUmbralNegro ? 1 : 0;
  }
  return out;
}

Future<Uint8List> aPng(ui.Image img) async =>
    (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
