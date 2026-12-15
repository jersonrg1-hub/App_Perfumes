// Comprobante Shalom: OCR de la foto (ML Kit, en el celular, sin internet),
// foto guardada en el teléfono por venta, guardado de orden/código/clave en
// Sheets y envío a la clienta por el panel "Compartir" de Android.
//
// El parseo y la búsqueda de la venta son puros: core/utils/comprobante_shalom.dart.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/repositories/ventas_repository.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ── OCR ───────────────────────────────────────────────────────────────────────

/// Lee el texto de la foto y extrae orden, código, destinatario y destino.
/// Si la foto es chica (siempre, con el escáner), la lee también ampliada
/// ([_fotoAmpliada]) y junta las dos lecturas ([combinarPasadas]): lo que
/// las dos leen igual queda confirmado. En 113 vouchers reales, con una
/// sola pasada casi ninguna orden salía confirmada.
Future<ComprobanteShalom> leerComprobanteShalom(String rutaFoto) async {
  final lector = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    var c = await _leer(lector, rutaFoto);
    try {
      final ampliada = await _fotoAmpliada(rutaFoto);
      if (ampliada != null) c = combinarPasadas(c, await _leer(lector, ampliada));
    } catch (_) {
      // Segunda pasada best-effort: queda lo de la primera lectura.
    }
    return c;
  } finally {
    await lector.close();
  }
}

/// Ancho desde el que la foto ya tiene letra de sobra para ML Kit (pide
/// ≥16 px por letra; en un voucher de ~880 px la línea de la orden queda
/// en ~18 px, al límite).
const _anchoMinOcr = 1600;
const _anchoAmpliada = 2000;

/// Copia ampliada de una foto chica (PNG temporal), o null si no hace falta.
/// En un ticket alto ya recortado solo la mitad de arriba: orden, código,
/// destino y destinatario están ahí, y así la imagen no pesa de más.
Future<String?> _fotoAmpliada(String ruta) async {
  final codec = await ui.instantiateImageCodec(await File(ruta).readAsBytes());
  final img = (await codec.getNextFrame()).image;
  codec.dispose();
  try {
    if (img.width >= _anchoMinOcr) return null;
    final escala = _anchoAmpliada / img.width;
    final altoFuente =
        img.height > img.width * 2 ? img.height / 2 : img.height.toDouble();
    const w = _anchoAmpliada;
    final h = (altoFuente * escala).round();
    final grabadora = ui.PictureRecorder();
    ui.Canvas(grabadora).drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), altoFuente),
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..filterQuality = FilterQuality.high,
    );
    final ampliada = await grabadora.endRecording().toImage(w, h);
    final png = await ampliada.toByteData(format: ui.ImageByteFormat.png);
    ampliada.dispose();
    if (png == null) return null;
    final f = File('${(await getTemporaryDirectory()).path}/shalom_ocr_ampliada.png');
    await f.writeAsBytes(png.buffer.asUint8List(), flush: true);
    return f.path;
  } finally {
    img.dispose();
  }
}

/// Una pasada de OCR: texto tal cual y, para lo que falte, rearmado por filas.
Future<ComprobanteShalom> _leer(TextRecognizer lector, String ruta) async {
  final r = await lector.processImage(InputImage.fromFilePath(ruta));
  final crudo = parsearComprobanteShalom(r.text);
  // Lo que falte se busca en el texto rearmado por filas de la foto.
  final lineas = <LineaOcr>[
    for (final b in r.blocks)
      for (final l in b.lines)
        (
          texto: l.text,
          izq: l.boundingBox.left,
          arriba: l.boundingBox.top,
          abajo: l.boundingBox.bottom,
        ),
  ];
  return crudo.completarCon(parsearComprobanteShalom(unirPorFilas(lineas)));
}

// ── Escáner de documentos ─────────────────────────────────────────────────────

/// Máximo de vouchers en una tanda.
const maxVouchersTanda = 10;

/// Abre el escáner de documentos de Google (ML Kit, vía Google Play): detecta
/// los bordes del voucher, lo recorta, endereza y limpia. Rutas de los JPEG
/// (hasta [maxPaginas]); vacía si la usuaria cancela. Lanza si el escáner no
/// está disponible.
Future<List<String>> escanearDocumentoShalom({int maxPaginas = 1}) async {
  final escaner = DocumentScanner(
    options: DocumentScannerOptions(
      mode: ScannerMode.full, // con limpieza de sombras/manchas y filtros
      pageLimit: maxPaginas,
      isGalleryImport: true,
    ),
  );
  try {
    final r = await escaner.scanDocument();
    return r.images ?? const [];
  } on PlatformException catch (e) {
    if (e.message?.toLowerCase().contains('cancel') ?? false) return const [];
    rethrow;
  } finally {
    await escaner.close();
  }
}

// ── Fotos guardadas en el celular ─────────────────────────────────────────────

/// Una foto por venta en la carpeta privada de la app. No se sube a ningún
/// lado: si se desinstala la app o se cambia de celular, se pierden (orden,
/// código y clave siguen en Sheets).
class ComprobantesShalomStore {
  static const _carpeta = 'comprobantes_shalom';

  /// Fotos más viejas que esto se borran al guardar una nueva: el paquete
  /// ya se recogió o Shalom lo desechó (custodia máxima 30 días).
  static const _diasConservar = 60;

  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/$_carpeta');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<String?> ruta(String idCompra) async {
    final f = File('${(await _dir()).path}/$idCompra.jpg');
    return await f.exists() ? f.path : null;
  }

  /// Copia [origen] como la foto de [idCompra] (reemplaza la anterior).
  Future<String> guardar(String idCompra, String origen) async {
    final dir = await _dir();
    final destino = '${dir.path}/$idCompra.jpg';
    if (origen != destino) await File(origen).copy(destino);
    // Image.file cachea por ruta: sin esto se seguiría viendo la foto anterior.
    await FileImage(File(destino)).evict();
    await _limpiarViejas(dir);
    return destino;
  }

  Future<void> _limpiarViejas(Directory dir) async {
    final limite = DateTime.now().subtract(const Duration(days: _diasConservar));
    try {
      await for (final f in dir.list()) {
        if (f is File && (await f.lastModified()).isBefore(limite)) {
          await f.delete();
        }
      }
    } catch (_) {
      // Limpieza best-effort: nunca debe impedir guardar.
    }
  }
}

final comprobantesShalomStoreProvider =
    Provider<ComprobantesShalomStore>((ref) => ComprobantesShalomStore());

/// Ruta de la foto guardada de una venta, o null si no hay. autoDispose: no
/// acumula una entrada por cada venta abierta.
final fotoComprobanteProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, idCompra) {
  return ref.read(comprobantesShalomStoreProvider).ruta(idCompra);
});

// ── Clave del día ─────────────────────────────────────────────────────────────

/// Última clave usada y su día, en el celular, para sugerir la de hoy
/// ([claveSugerida]).
class ClaveShalomStore {
  static const _kClave = 'shalom_ultima_clave';
  static const _kFecha = 'shalom_ultima_clave_fecha';

  Future<String> sugerida({DateTime? hoy}) async {
    final p = await SharedPreferences.getInstance();
    final f = p.getString(_kFecha);
    return claveSugerida(
      hoy: hoy ?? DateTime.now(),
      ultimaClave: p.getString(_kClave),
      ultimaFecha: f == null ? null : DateTime.tryParse(f),
    );
  }

  Future<void> recordar(String clave, {DateTime? hoy}) async {
    final d = hoy ?? DateTime.now();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kClave, clave);
    await p.setString(
        _kFecha,
        '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}');
  }
}

final claveShalomStoreProvider =
    Provider<ClaveShalomStore>((ref) => ClaveShalomStore());

/// La orden Shalom más alta guardada y el día en que se guardó: referencia
/// para [ordenFueraDeRango]. En SharedPreferences, como la clave.
class UltimaOrdenShalomStore {
  static const _kOrden = 'shalom_ultima_orden';
  static const _kFecha = 'shalom_ultima_orden_fecha';

  Future<({String orden, DateTime fecha})?> leer() async {
    final p = await SharedPreferences.getInstance();
    final o = p.getString(_kOrden);
    final f = DateTime.tryParse(p.getString(_kFecha) ?? '');
    return o == null || f == null ? null : (orden: o, fecha: f);
  }

  /// Solo si [orden] es más alta que la guardada: reenviar o guardar un
  /// voucher viejo no baja la referencia.
  Future<void> recordar(String orden, {DateTime? hoy}) async {
    final n = int.tryParse(orden);
    if (n == null || orden.length != 9) return;
    final p = await SharedPreferences.getInstance();
    final actual = int.tryParse(p.getString(_kOrden) ?? '');
    if (actual != null && n <= actual) return;
    final d = hoy ?? DateTime.now();
    await p.setString(_kOrden, orden);
    await p.setString(
        _kFecha,
        '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}');
  }
}

final ultimaOrdenShalomStoreProvider =
    Provider<UltimaOrdenShalomStore>((ref) => UltimaOrdenShalomStore());

/// Órdenes Shalom guardadas desde este celular (las últimas
/// [_maximo]): al traer envíos de Shalom Pro no se vuelven a proponer los
/// que ya se guardaron, aunque la venta ya no esté en Pendientes.
class OrdenesShalomGuardadasStore {
  static const _k = 'shalom_ordenes_guardadas';
  static const _maximo = 300;

  Future<Set<String>> leer() async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList(_k) ?? const <String>[]).toSet();
  }

  Future<void> recordar(String orden) async {
    if (orden.trim().isEmpty) return;
    final p = await SharedPreferences.getInstance();
    final lista = [
      ...(p.getStringList(_k) ?? const <String>[]).where((o) => o != orden),
      orden,
    ];
    await p.setStringList(
        _k, lista.length > _maximo ? lista.sublist(lista.length - _maximo) : lista);
  }
}

final ordenesShalomGuardadasStoreProvider = Provider<OrdenesShalomGuardadasStore>(
    (ref) => OrdenesShalomGuardadasStore());

/// Filas de ventas recientes que se revisan: Seguimiento de Shalom Pro solo
/// muestra envíos aún sin recoger (días o pocas semanas).
const _ventasRecientesShalom = 300;

/// Órdenes Shalom ya guardadas en alguna venta: las que recuerda este
/// celular más las de las ventas recientes, entregadas incluidas (siguen en
/// Seguimiento hasta que la clienta recoge). Si la API falla, solo las del
/// celular: a lo más vuelve a proponer alguna, sin marcar. Con tope de
/// tiempo: si Render está despertando no se queda esperando (con los
/// reintentos podría pasar de un minuto).
/// Usar con `ref.refresh(...future)` para leerlas frescas cada vez.
final ordenesShalomYaGuardadasProvider = FutureProvider<Set<String>>((ref) async {
  final delCelular = await ref
      .read(ordenesShalomGuardadasStoreProvider)
      .leer()
      .catchError((_) => <String>{});
  try {
    final page = await ref
        .read(ventasRepositoryProvider)
        .getVentas(limit: _ventasRecientesShalom, bypassCache: true)
        .timeout(const Duration(seconds: 25));
    return {
      ...delCelular,
      for (final v in page.items)
        if ((v.shalomOrden ?? '').trim().isNotEmpty) v.shalomOrden!.trim(),
    };
  } catch (_) {
    return delCelular;
  }
});

/// Detalle (celular y destino) de los envíos de Shalom Pro ya leídos, por
/// orden, mientras la app siga abierta: al volver a leer no se abre otra vez
/// su "Ver detalle". Solo en memoria.
final detallesShalomProProvider =
    Provider<Map<String, EnvioShalomPro>>((ref) => <String, EnvioShalomPro>{});

// ── Guardar y enviar ──────────────────────────────────────────────────────────

class EnvioShalomNotifier extends Notifier<void> {
  @override
  void build() {}

  /// Guarda orden/código/clave en Sheets (si cambiaron) y la foto en el
  /// celular (si hay una nueva). Retorna la ruta de la foto guardada (o la
  /// que ya había); lanza si el API falla.
  Future<String?> guardar({
    required OrdenAgrupada orden,
    required String nroOrden,
    required String codigo,
    required String clave,
    String? fotoNueva,
    bool permitirRepetida = false,
  }) async {
    final sinCambios = orden.shalomOrden == nroOrden &&
        orden.shalomCodigo == codigo &&
        orden.shalomClave == clave;
    if (!sinCambios) {
      await ref.read(ventasRepositoryProvider).guardarEnvioShalom(
            idVenta: orden.idCompra,
            filasSheet: orden.filas,
            orden: nroOrden,
            codigo: codigo,
            clave: clave,
            permitirRepetida: permitirRepetida,
          );
      ref.invalidate(pendientesProvider);
      ref.invalidate(historialProvider);
    }
    // Solo una clave nueva cuenta como "la de hoy": reenviar desde el
    // historial un envío de otro día no debe cambiar la sugerencia.
    if (orden.shalomClave?.trim() != clave) {
      try {
        await ref.read(claveShalomStoreProvider).recordar(clave);
      } catch (_) {
        // Solo sirve para sugerir: nunca debe impedir guardar.
      }
    }

    try {
      await ref.read(ultimaOrdenShalomStoreProvider).recordar(nroOrden);
      await ref.read(ordenesShalomGuardadasStoreProvider).recordar(nroOrden);
    } catch (_) {
      // Solo sirve para avisar: nunca debe impedir guardar.
    }

    final store = ref.read(comprobantesShalomStoreProvider);
    String? foto;
    try {
      foto = fotoNueva != null
          ? await store.guardar(orden.idCompra, fotoNueva)
          : await store.ruta(orden.idCompra);
    } catch (_) {
      // Sin foto guardada igual se puede enviar el mensaje con la temporal.
      foto = fotoNueva;
    }
    ref.invalidate(fotoComprobanteProvider(orden.idCompra));
    return foto;
  }
}

final envioShalomProvider =
    NotifierProvider<EnvioShalomNotifier, void>(EnvioShalomNotifier.new);

/// Qué decirle a la usuaria si [EnvioShalomNotifier.guardar] falla.
String mensajeErrorGuardarShalom(Object e) {
  if (e is ServerException && e.statusCode == 409) {
    return 'Esta venta cambió en la hoja. Cierra, recarga Pendientes '
        'e intenta de nuevo.';
  }
  if (e is NetworkException) return e.message;
  return 'No se pudieron guardar los datos. Intenta de nuevo.';
}

/// Abre el panel "Compartir" de Android con la foto y el mensaje (WhatsApp lo
/// pone como descripción de la foto). Copia además el mensaje al
/// portapapeles por si la app elegida no lo toma. false si la usuaria cerró
/// el panel sin elegir dónde mandarlo.
Future<bool> compartirEnvioShalom({
  required String mensaje,
  String? rutaFoto,
}) async {
  await Clipboard.setData(ClipboardData(text: mensaje));
  final hayFoto = rutaFoto != null && await File(rutaFoto).exists();
  final r = await SharePlus.instance.share(ShareParams(
    text: mensaje,
    files: hayFoto ? [XFile(rutaFoto, mimeType: 'image/jpeg')] : null,
  ));
  return r.status != ShareResultStatus.dismissed;
}
