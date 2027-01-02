import 'package:perfuteca/models/etiqueta_ajuste.dart';

// Zona del nombre dentro de la etiqueta 472×136 (ver spec).
const double kXNombre = 142;
const double kAnchoNombre = 240; // 142 → 382
const double kTopNombre = 8;
const double kAltoNombre = 120; // 8 → 128
const double kCap = 0.70; // cap height / tamaño (Montserrat, mayúsculas)
const double kInterlineado = 0.18;
const double kFactorChica = 0.6;
const double kFactorMarcaMax = 1.25;
const double kTamMax = 80;

typedef MedirTexto = double Function(String texto); // ancho a tamaño 1

class LineaDibujada {
  const LineaDibujada(this.texto, this.tamano, this.baseline);
  final String texto;
  final double tamano;
  final double baseline; // y absoluta en la etiqueta
}

/// Tamaño base más grande (de a 0,5, desde [kTamMax]) en que todas las líneas
/// entran en la zona del nombre. Las `chica` usan 0,6× la base. Con
/// [marcaArriba], la línea 0 usa hasta 1,25× la base si cabe a lo ancho.
List<LineaDibujada> calcularLayout(
  List<LineaEtiqueta> lineas, {
  required MedirTexto medir,
  bool marcaArriba = false,
}) {
  if (lineas.isEmpty) return const [];
  final anchos = [for (final l in lineas) medir(l.texto)];

  List<double>? tamanos(double base) {
    final t = <double>[];
    for (var i = 0; i < lineas.length; i++) {
      double s;
      if (marcaArriba && i == 0) {
        final maxAncho = anchos[i] == 0 ? double.infinity : kAnchoNombre / anchos[i];
        s = (base * kFactorMarcaMax).clamp(0, maxAncho).toDouble();
        if (s < base && anchos[i] * base > kAnchoNombre) return null;
      } else {
        s = lineas[i].chica ? base * kFactorChica : base;
        if (anchos[i] * s > kAnchoNombre) return null;
      }
      t.add(s);
    }
    final alto = t.fold<double>(0, (a, s) => a + s * kCap) +
        base * kInterlineado * (t.length - 1);
    return alto <= kAltoNombre ? t : null;
  }

  var base = kTamMax;
  List<double>? t;
  while (base > 4 && (t = tamanos(base)) == null) {
    base -= 0.5;
  }
  t ??= List.filled(lineas.length, 4);

  final alto = t.fold<double>(0, (a, s) => a + s * kCap) +
      base * kInterlineado * (t.length - 1);
  var y = kTopNombre + (kAltoNombre - alto) / 2;
  final out = <LineaDibujada>[];
  for (var i = 0; i < lineas.length; i++) {
    y += t[i] * kCap;
    out.add(LineaDibujada(lineas[i].texto, t[i], y));
    y += base * kInterlineado;
  }
  return out;
}

/// Cortes automáticos del nombre en MAYÚSCULAS: 1 línea o el corte en 2 que
/// dé la letra más grande. Con [marcaArriba], la marca va como línea 0.
List<LineaEtiqueta> lineasAutomaticas({
  required String nombre,
  required String marca,
  required bool marcaArriba,
  required MedirTexto medir,
}) {
  final palabras = nombre.toUpperCase().trim().split(RegExp(r'\s+'));
  final opciones = <List<String>>[
    [palabras.join(' ')],
    for (var i = 1; i < palabras.length; i++)
      [palabras.sublist(0, i).join(' '), palabras.sublist(i).join(' ')],
  ];
  List<LineaEtiqueta> conMarca(List<String> ls) => [
        if (marcaArriba) LineaEtiqueta(marca.toUpperCase()),
        for (final l in ls) LineaEtiqueta(l),
      ];
  double tamanoNombre(List<LineaEtiqueta> ls) {
    final d = calcularLayout(ls, medir: medir, marcaArriba: marcaArriba);
    return d[marcaArriba ? 1 : 0].tamano;
  }

  var mejor = conMarca(opciones.first);
  var mejorTam = tamanoNombre(mejor);
  for (final o in opciones.skip(1)) {
    final c = conMarca(o);
    final t = tamanoNombre(c);
    if (t > mejorTam) {
      mejor = c;
      mejorTam = t;
    }
  }
  return mejor;
}
