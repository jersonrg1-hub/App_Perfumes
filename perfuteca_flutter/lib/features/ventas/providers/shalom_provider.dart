// Comprobante Shalom: OCR de la foto (ML Kit, en el celular, sin internet),
// foto guardada en el teléfono por venta, guardado de orden/código/clave en
// Sheets y envío a la clienta por el panel "Compartir" de Android.
//
// El parseo y la búsqueda de la venta son puros: core/utils/comprobante_shalom.dart.

import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/repositories/ventas_repository.dart';
import 'package:share_plus/share_plus.dart';

// ── OCR ───────────────────────────────────────────────────────────────────────

/// Lee el texto de la foto y extrae orden, código, destinatario y destino.
Future<ComprobanteShalom> leerComprobanteShalom(String rutaFoto) async {
  final lector = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final r = await lector.processImage(InputImage.fromFilePath(rutaFoto));
    return parsearComprobanteShalom(r.text);
  } finally {
    await lector.close();
  }
}

// ── Escáner de documentos ─────────────────────────────────────────────────────

/// Abre el escáner de documentos de Google (ML Kit, vía Google Play): detecta
/// los bordes del voucher, lo recorta, endereza y limpia. Ruta del JPEG, o
/// null si la usuaria cancela. Lanza si el escáner no está disponible.
Future<String?> escanearDocumentoShalom() async {
  final escaner = DocumentScanner(
    options: DocumentScannerOptions(
      mode: ScannerMode.full, // con limpieza de sombras/manchas y filtros
      pageLimit: 1,
      isGalleryImport: true,
    ),
  );
  try {
    final r = await escaner.scanDocument();
    final imagenes = r.images;
    return imagenes == null || imagenes.isEmpty ? null : imagenes.first;
  } on PlatformException catch (e) {
    if (e.message?.toLowerCase().contains('cancel') ?? false) return null;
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
          );
      ref.invalidate(pendientesProvider);
      ref.invalidate(historialProvider);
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

/// Abre el panel "Compartir" de Android con la foto y el mensaje (WhatsApp lo
/// pone como descripción de la foto). Copia además el mensaje al
/// portapapeles por si la app elegida no lo toma.
Future<void> compartirEnvioShalom({
  required String mensaje,
  String? rutaFoto,
}) async {
  await Clipboard.setData(ClipboardData(text: mensaje));
  final hayFoto = rutaFoto != null && await File(rutaFoto).exists();
  await SharePlus.instance.share(ShareParams(
    text: mensaje,
    files: hayFoto ? [XFile(rutaFoto, mimeType: 'image/jpeg')] : null,
  ));
}
