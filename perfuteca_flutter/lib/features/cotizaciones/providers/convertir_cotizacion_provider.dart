// Lógica de convertir una cotización en venta — compartida por
// CotizacionConvertirCard (CotizacionesTab en Estadísticas y
// CotizacionesHoyScreen en Ventas › Hoy). La card solo maneja UI; todo lo que
// toca red, disco o providers globales vive aquí.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/features/ventas/providers/cotizaciones_hoy_provider.dart'
    show cotizacionesHoyProvider;
import 'package:perfuteca/features/estadisticas/providers/cotizaciones_14d_provider.dart'
    show cotizaciones14dProvider;
import 'package:perfuteca/models/cesta_parseada.dart';
import 'package:perfuteca/models/cotizacion.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:perfuteca/repositories/cotizaciones_repository.dart';
import 'package:perfuteca/repositories/ventas_repository.dart';

// IDs de cotizaciones convertidas en esta sesión — bloquea re-apertura
// aunque la API de estado falle, y es la misma fuente para ambas pantallas.
final cotizacionesAceptadasSesionProvider =
    StateProvider<Set<String>>((ref) => const {});

void _marcarAceptadaEnSesion(ProviderContainer container, String idCotizacion) =>
    container
        .read(cotizacionesAceptadasSesionProvider.notifier)
        .update((s) => {...s, idCotizacion});

// Marca la cotización como 'Aceptada'. Solo con ProviderContainer +
// idCotizacion como dependencias — así lo puede llamar tanto la card (al
// registrar) como el diálogo de éxito (al reintentar), ninguno de los dos
// atado al ciclo de vida del otro.
Future<bool> marcarCotizacionAceptada(
  ProviderContainer container,
  String idCotizacion,
) async {
  try {
    await container.read(cotizacionesRepositoryProvider).actualizarEstado(
      idCotizacion: idCotizacion,
      nuevoEstado:  'Aceptada',
    );
    _marcarAceptadaEnSesion(container, idCotizacion);
    // Sin esto, MetricasHoyGrid (Pendientes/Convertidas) seguía contando esta
    // cotización como pendiente hasta el próximo refresh no relacionado — la
    // card individual ya mostraba "Aceptada" vía el set de sesión, pero el
    // grid lee el estado crudo del backend en cotizacionesHoyProvider/14d.
    container.invalidate(cotizacionesHoyProvider);
    container.invalidate(cotizaciones14dProvider);
    return true;
  } catch (_) {
    return false;
  }
}

// ── Borrador del formulario ───────────────────────────────────────────────────
// Persiste el formulario en disco en cada edición real — PopScope no confía
// en go_router para rutas raíz de un StatefulShellBranch como '/ventas' o
// '/estadisticas' (bug sin resolver: flutter/flutter#140869), así que un
// swipe-back ahí puede cerrar la app sin avisar. En vez de pelear con esa
// navegación rota, el borrador sobrevive al cierre — al reabrir la app y
// volver a tocar esta cotización, los datos vuelven.

class BorradorVenta {
  const BorradorVenta({
    this.comprador    = '',
    this.direccion    = '',
    this.distrito     = '',
    this.celularNuevo = '',
    this.tipoEnvio    = '',
    this.metodoPago   = '',
  });

  factory BorradorVenta.fromJson(Map<String, dynamic> j) => BorradorVenta(
        comprador:    j['comprador']    as String? ?? '',
        direccion:    j['direccion']    as String? ?? '',
        distrito:     j['distrito']     as String? ?? '',
        celularNuevo: j['celularNuevo'] as String? ?? '',
        tipoEnvio:    j['tipoEnvio']    as String? ?? '',
        metodoPago:   j['metodoPago']   as String? ?? '',
      );

  final String comprador;
  final String direccion;
  final String distrito;
  final String celularNuevo;
  final String tipoEnvio;
  final String metodoPago;

  Map<String, String> toJson() => {
        'comprador':    comprador,
        'direccion':    direccion,
        'distrito':     distrito,
        'celularNuevo': celularNuevo,
        'tipoEnvio':    tipoEnvio,
        'metodoPago':   metodoPago,
      };
}

abstract final class BorradorVentaStore {
  static String _key(String idCotizacion) => 'borrador_venta_$idCotizacion';

  /// El jsonEncode corre síncrono antes del primer await — seguro de llamar
  /// desde dispose() con datos leídos de controllers a punto de disponerse.
  static Future<void> guardar(String idCotizacion, BorradorVenta b) async {
    final datos = jsonEncode(b.toJson());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(idCotizacion), datos);
  }

  /// null si no hay borrador o está corrupto (versión vieja) — el usuario
  /// llena de nuevo.
  static Future<BorradorVenta?> cargar(String idCotizacion) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(idCotizacion));
    if (raw == null) return null;
    try {
      return BorradorVenta.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> borrar(String idCotizacion) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(idCotizacion));
  }
}

// ── Registro de la venta ──────────────────────────────────────────────────────

sealed class ResultadoConversion {
  const ResultadoConversion();
}

class ConversionOk extends ResultadoConversion {
  const ConversionOk({
    required this.idVenta,
    required this.cesta,
    required this.syncOk,
  });
  final String          idVenta;
  final List<ItemCesta> cesta;
  /// false si el back avisó que algo no terminó de cerrar de su lado.
  final bool            syncOk;
}

class ConversionError extends ResultadoConversion {
  const ConversionError(this.mensaje, {this.yaConvertida = false});
  final String mensaje;
  /// true si otra conversión concurrente ya la aceptó — la card debe dejar
  /// de considerarse "con cambios sin guardar".
  final bool   yaConvertida;
}

/// Registra la venta de [cotizacion] con los datos del formulario.
///
/// Solo depende de [container] (no de un `ref` de widget): con 6+ perfumes
/// registrarVenta() puede tardar varios segundos (Sheets), tiempo suficiente
/// para que la lista se reordene y la card se desmonte a mitad del registro.
/// Así el registro, el marcado en sesión y la limpieza del borrador corren
/// igual aunque el widget ya no esté en pantalla.
///
/// Tras un [ConversionOk], el llamador debe invocar [invalidarTrasVenta]
/// (después de mostrar su confirmación).
Future<ResultadoConversion> convertirCotizacionEnVenta(
  ProviderContainer container, {
  required CotizacionResponse cotizacion,
  required String comprador,
  required String celular,
  required String direccion,
  required String distrito,
  required String tipoEnvio,
  required String metodoPago,
}) async {
  // catalogoProvider pagina de a 50 — leer su estado actual sin más no
  // garantiza tener el catálogo completo (ej. si el usuario entró directo
  // a esta pantalla sin pasar antes por "Nueva cotización", que es quien
  // normalmente dispara loadAll()). Forzamos carga completa aquí para que
  // el matching de perfumes no falle silenciosamente por catálogo a medias.
  await container.read(catalogoProvider.notifier).loadAll();
  final catalogo = container.read(catalogoProvider).perfumes;
  final parseada = parsearCesta(cotizacion.items ?? '', catalogo, metodoPago);
  final cesta    = parseada.items;

  if (cesta.isEmpty) {
    return const ConversionError(
        'No se pudieron reconocer los perfumes de esta cotización');
  }
  // No registrar una venta incompleta en silencio: si algún ítem del texto
  // original no matcheó a un perfume del catálogo, es mejor bloquear y
  // avisar que descontar stock solo de una parte del pedido.
  if (!parseada.completa) {
    return ConversionError(
        'No se pudieron reconocer todos los perfumes de esta cotización '
        '(${parseada.fallos} de ${cesta.length + parseada.fallos}). '
        'Revisa que el catálogo tenga esos perfumes antes de registrar la venta.');
  }

  try {
    final registrada =
        await container.read(ventasRepositoryProvider).registrarVenta(
      comprador:    comprador,
      celular:      celular,
      alias:        cotizacion.alias,
      direccion:    direccion,
      distrito:     distrito,
      tipoEnvio:    tipoEnvio,
      fecha:        DateFormat('yyyy-MM-dd').format(nowPeru()),
      items:        cesta.map((i) => i.toApiMap()).toList(),
      idCotizacion: cotizacion.idCotizacion,
    );
    container.read(catalogoProvider.notifier).load();
    // El back ya marcó la cotización 'Aceptada' atómicamente al crear la
    // venta (dentro de su propio lock, antes de responder) — no hace falta
    // un PUT separado desde acá. `registrada.warning` es la señal real:
    // viene del back solo si algo no terminó de cerrar del lado del servidor.
    _marcarAceptadaEnSesion(container, cotizacion.idCotizacion);
    // Venta ya registrada — el borrador ya cumplió su función.
    BorradorVentaStore.borrar(cotizacion.idCotizacion);
    return ConversionOk(
      idVenta: registrada.idCompra,
      cesta:   cesta,
      syncOk:  registrada.warning == null,
    );
  } catch (e) {
    var yaConvertida = false;
    if (e is ServerException && e.statusCode == 409) {
      // El back también devuelve 409 para una cotización 'Anulado' (no
      // convertible) — no solo para una ya 'Aceptada'. Solo la primera debe
      // marcarse como aceptada localmente; marcar la anulada sería mentirle
      // a la UI. Se distingue por el mensaje porque el status code es el
      // mismo: el back (ventas.py) arma el detail como "...(estado actual:
      // {Estado})" con el valor crudo de la hoja.
      if (e.message.toLowerCase().contains('aceptada')) {
        yaConvertida = true;
        _marcarAceptadaEnSesion(container, cotizacion.idCotizacion);
        // Sin esto, la card no vuelve a ser reabrible y el borrador queda
        // guardado para siempre sin forma de borrarlo.
        BorradorVentaStore.borrar(cotizacion.idCotizacion);
      }
      // En ambos casos el estado mostrado quedó desactualizado — refrescar
      // para traer el estado real (Aceptada o Anulado) en vez de reintentar.
      container.invalidate(cotizacionesHoyProvider);
      container.invalidate(cotizaciones14dProvider);
    }
    return ConversionError(e.toString(), yaConvertida: yaConvertida);
  }
}

/// Refresca todo lo que depende de ventas/stock tras registrar una venta.
void invalidarTrasVenta(ProviderContainer container) {
  container.invalidate(historialProvider);
  container.invalidate(pendientesProvider);
  container.invalidate(cotizacionesHoyProvider);
  container.invalidate(cotizaciones14dProvider);
  container.invalidate(resumenBackendProvider);
  container.invalidate(resumenStatsProvider);
  container.invalidate(semanaStatsProvider);
  container.invalidate(ventasDelDiaProvider);
  container.invalidate(tamaniosStatsProvider);
  container.invalidate(clientesStatsProvider);
  container.invalidate(historicoBackendProvider);
  container.invalidate(historialGlobalProvider);
}

/// Texto del pedido para el grupo/comunidad de WhatsApp Business.
String mensajePedidoComunidad({
  required String idVenta,
  required String comprador,
  required String celular,
  required String tipoEnvio,
  required String direccion,
  required String distrito,
  required String metodoPago,
  required List<ItemCesta> cesta,
  required double total,
}) {
  const sep = '────────────────────';
  final itemsLineas = cesta.asMap().entries.map((entry) {
    final idx  = entry.key + 1;
    final item = entry.value;
    return '  *$idx.* *${item.perfume.marca} — ${item.perfume.nombre}* ${item.ml}ml — S/ ${item.precio.toStringAsFixed(2)}';
  }).join('\n');
  final dirLinea  = direccion.isNotEmpty ? '\n📍 *Dirección:* $direccion' : '';
  final distLinea = distrito.isNotEmpty  ? '\n🗺️ *Distrito:* $distrito'  : '';
  return '📦 *Perfuteca — Pedido $idVenta*\n$sep\n'
      '👤 *Cliente:* $comprador\n📱 *Celular:* $celular\n'
      '🚚 *Envío:* $tipoEnvio$dirLinea$distLinea\n$sep\n'
      '🌸 *Perfumes:*\n$itemsLineas\n$sep\n'
      '💰 *Total: S/ ${total.toStringAsFixed(2)}*\n'
      '💳 *Pago:* $metodoPago';
}
