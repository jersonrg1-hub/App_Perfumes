import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart'
    show normalizeId;
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/impresion/niimbot_impresora.dart';
import 'package:perfuteca/features/etiquetas/providers/ajustes_etiquetas_store.dart';
import 'package:perfuteca/models/perfume.dart';

final ajustesEtiquetasStoreProvider =
    Provider<AjustesEtiquetasStore>((ref) => AjustesEtiquetasStore());

/// Sube cada vez que se guarda un ajuste: invalida fuentes e imágenes.
final ajustesEtiquetasVersionProvider = StateProvider<int>((ref) => 0);

/// Lo que viene en el APK: ids con Canva, slugs con logo, marcas.json.
class CatalogoAssetsEtiquetas {
  const CatalogoAssetsEtiquetas(this.canva, this.logos, this.marcaArriba);
  final Set<String> canva;
  final Set<String> logos;
  final Map<String, bool> marcaArriba;
}

final catalogoAssetsEtiquetasProvider = FutureProvider<CatalogoAssetsEtiquetas>((ref) async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final assets = manifest.listAssets();
  Set<String> nombres(String carpeta) => {
        for (final a in assets)
          if (a.startsWith(carpeta) && a.endsWith('.png'))
            a.substring(carpeta.length, a.length - 4),
      };
  final json = jsonDecode(await rootBundle.loadString('assets/etiquetas/marcas.json'))
      as Map<String, dynamic>;
  return CatalogoAssetsEtiquetas(
    nombres('assets/etiquetas/canva/'),
    nombres('assets/etiquetas/logos/'),
    {for (final e in json.entries) e.key: (e.value as Map)['marcaArriba'] == true},
  );
});

Future<ui.Image> _decodificar(Uint8List bytes) async =>
    (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;

Future<ui.Image> cargarImagenEtiqueta(String assetORuta) async =>
    _decodificar(assetORuta.startsWith('assets/')
        ? (await rootBundle.load(assetORuta)).buffer.asUint8List()
        : await File(assetORuta).readAsBytes());

final recursosEtiquetaProvider = FutureProvider<RecursosEtiqueta>((ref) async =>
    RecursosEtiqueta(
      franjaPerfuteca: await cargarImagenEtiqueta('assets/etiquetas/perfuteca.png'),
      cargarImagen: cargarImagenEtiqueta,
    ));

final fuenteEtiquetaProvider =
    FutureProvider.family<FuenteEtiqueta, Perfume>((ref, perfume) async {
  ref.watch(ajustesEtiquetasVersionProvider);
  final assets = await ref.watch(catalogoAssetsEtiquetasProvider.future);
  final store = ref.read(ajustesEtiquetasStoreProvider);
  return resolverFuente(
    perfume: perfume,
    ajuste: await store.perfume(normalizeId(perfume.idPerfume)),
    marcaAjuste: await store.marca(slugMarca(perfume.marca)),
    canvaDisponibles: assets.canva,
    logosDisponibles: assets.logos,
    marcaArribaPorDefecto: assets.marcaArriba,
  );
});

final etiquetaImagenProvider =
    FutureProvider.family<ui.Image, Perfume>((ref, perfume) async {
  final fuente = await ref.watch(fuenteEtiquetaProvider(perfume).future);
  final recursos = await ref.watch(recursosEtiquetaProvider.future);
  return renderEtiqueta(fuente, recursos);
});

/// Una sola instancia: la conexión BLE se reusa entre lotes.
final impresoraEtiquetasProvider = Provider<ImpresoraEtiquetas>((ref) {
  final imp = NiimbotImpresora();
  ref.onDispose(imp.desconectar);
  return imp;
});

final impresionControllerProvider =
    StateNotifierProvider.autoDispose<ImpresionController, EstadoImpresion>(
        (ref) => ImpresionController(ref.watch(impresoraEtiquetasProvider)));
