import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ajustes de etiquetas hechos en el celular (un solo dispositivo: sin sync).
class AjustesEtiquetasStore {
  static const _kPerfume = 'etiqueta_perfume_';
  static const _kMarca = 'etiqueta_marca_';

  Future<EtiquetaAjuste?> perfume(String idNorm) async {
    final raw = (await SharedPreferences.getInstance()).getString('$_kPerfume$idNorm');
    return raw == null
        ? null
        : EtiquetaAjuste.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> guardarPerfume(String idNorm, EtiquetaAjuste a) async {
    final antes = (await perfume(idNorm))?.imagenPropiaPath;
    await (await SharedPreferences.getInstance())
        .setString('$_kPerfume$idNorm', jsonEncode(a.toJson()));
    if (antes != a.imagenPropiaPath) await _borrarArchivo(antes);
  }

  /// "Volver a la original": también borra la imagen propia del celular.
  Future<void> borrarPerfume(String idNorm) async {
    final antes = (await perfume(idNorm))?.imagenPropiaPath;
    await (await SharedPreferences.getInstance()).remove('$_kPerfume$idNorm');
    await _borrarArchivo(antes);
  }

  Future<MarcaAjuste?> marca(String slug) async {
    final raw = (await SharedPreferences.getInstance()).getString('$_kMarca$slug');
    return raw == null
        ? null
        : MarcaAjuste.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> guardarMarca(String slug, MarcaAjuste a) async {
    final antes = (await marca(slug))?.logoPropioPath;
    await (await SharedPreferences.getInstance())
        .setString('$_kMarca$slug', jsonEncode(a.toJson()));
    if (antes != a.logoPropioPath) await _borrarArchivo(antes);
  }

  /// Borra una imagen que ya no usa ningún ajuste (si no está, no pasa nada).
  static Future<void> _borrarArchivo(String? ruta) async {
    if (ruta == null) return;
    try {
      final f = File(ruta);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// Copia [origen] a la carpeta de la app como `<nombre>.png` y devuelve la
  /// ruta nueva (la foto original de la galería puede borrarse después).
  Future<String> copiarImagen(String origen, String nombre) async {
    final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/etiquetas');
    await dir.create(recursive: true);
    final destino = '${dir.path}/$nombre.png';
    await File(origen).copy(destino);
    return destino;
  }
}
