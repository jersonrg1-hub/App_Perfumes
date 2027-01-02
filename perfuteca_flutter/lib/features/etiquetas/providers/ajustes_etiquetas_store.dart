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

  Future<void> guardarPerfume(String idNorm, EtiquetaAjuste a) async =>
      (await SharedPreferences.getInstance())
          .setString('$_kPerfume$idNorm', jsonEncode(a.toJson()));

  Future<void> borrarPerfume(String idNorm) async =>
      (await SharedPreferences.getInstance()).remove('$_kPerfume$idNorm');

  Future<MarcaAjuste?> marca(String slug) async {
    final raw = (await SharedPreferences.getInstance()).getString('$_kMarca$slug');
    return raw == null
        ? null
        : MarcaAjuste.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> guardarMarca(String slug, MarcaAjuste a) async =>
      (await SharedPreferences.getInstance())
          .setString('$_kMarca$slug', jsonEncode(a.toJson()));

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
