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

/// Lado máximo al decodificar una imagen de la galería: 2× la etiqueta
/// (472 px) basta; una foto de 4000 px no se decodifica entera en cada render.
const int kLadoMaxImagenPropia = 944;

Future<ui.Image> _decodificar(Uint8List bytes, {int? ladoMax}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buffer);
  int? ancho;
  if (ladoMax != null && (desc.width > ladoMax || desc.height > ladoMax)) {
    final esc = ladoMax / (desc.width > desc.height ? desc.width : desc.height);
    ancho = (desc.width * esc).round().clamp(1, ladoMax);
  }
  // Solo targetWidth: el alto sigue la proporción.
  final codec = await desc.instantiateCodec(targetWidth: ancho);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
    desc.dispose();
    buffer.dispose();
  }
}

/// Imagen nueva en cada llamada: quien la pide la libera (ver renderEtiqueta).
Future<ui.Image> cargarImagenEtiqueta(String assetORuta) async =>
    assetORuta.startsWith('assets/')
        ? _decodificar((await rootBundle.load(assetORuta)).buffer.asUint8List())
        : _decodificar(await File(assetORuta).readAsBytes(),
            ladoMax: kLadoMaxImagenPropia);

/// Lee el future de un provider autoDispose sin que se libere a mitad:
/// `ref.read` solo no lo retiene si ningún widget lo está mirando.
Future<R> usarProvider<T, R>(
  WidgetRef ref,
  ProviderListenable<Future<T>> provider,
  Future<R> Function(T valor) usar,
) async {
  final sub = ref.listenManual(provider, (_, __) {});
  try {
    return await usar(await sub.read());
  } finally {
    sub.close();
  }
}

final recursosEtiquetaProvider = FutureProvider<RecursosEtiqueta>((ref) async =>
    RecursosEtiqueta(
      franjaPerfuteca: await cargarImagenEtiqueta('assets/etiquetas/perfuteca.png'),
      cargarImagen: cargarImagenEtiqueta,
    ));

final fuenteEtiquetaProvider =
    FutureProvider.autoDispose.family<FuenteEtiqueta, Perfume>((ref, perfume) async {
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

/// autoDispose: se suelta al salir de la pantalla que la mira. No se llama
/// `dispose()` a mano: un `AsyncValue` con el valor anterior podría seguir
/// pintándola; el recolector la libera.
final etiquetaImagenProvider =
    FutureProvider.autoDispose.family<ui.Image, Perfume>((ref, perfume) async {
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

/// Bits monocromo de la etiqueta de un perfume, con sus ajustes guardados.
typedef PrepararBits = Future<List<int>> Function(Perfume perfume);

/// Lo usa el lote; en tests se sobrescribe con uno falso.
final prepararBitsProvider = Provider<PrepararBits>((ref) => (perfume) async {
      // listen (no read): el provider autoDispose no se libera a mitad.
      final sub = ref.listen(etiquetaImagenProvider(perfume).future, (_, __) {});
      try {
        return aMonocromo(await sub.read());
      } finally {
        sub.close();
      }
    });
