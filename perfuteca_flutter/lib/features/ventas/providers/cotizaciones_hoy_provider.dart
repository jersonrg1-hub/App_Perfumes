import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart'
    show nowPeru;
import 'package:perfuteca/models/cotizacion.dart';
import 'package:perfuteca/repositories/cotizaciones_repository.dart';

final _fmtDia = DateFormat('yyyy-MM-dd');

/// Cotizaciones de un día puntual (`yyyy-MM-dd`), más recientes primero.
Future<List<CotizacionResponse>> _cotizacionesDelDia(
  Ref ref,
  String dia, {
  required bool bypassCache,
}) async {
  final page = await ref.read(cotizacionesRepositoryProvider).getCotizaciones(
        limit: 100,
        fechaDesde: dia,
        bypassCache: bypassCache,
      );
  // La API serializa fecha como ISO "2026-05-16T00:00:00", no como "2026-05-16"
  final items =
      page.items.where((c) => c.fecha?.startsWith(dia) == true).toList();
  return items.reversed.toList();
}

// ── Cotizaciones registradas hoy ──────────────────────────────────────────────

final cotizacionesHoyProvider =
    FutureProvider<List<CotizacionResponse>>((ref) async {
  return _cotizacionesDelDia(ref, _fmtDia.format(nowPeru()), bypassCache: true);
});

// ── Cotizaciones de ayer (solo para comparar) ─────────────────────────────────

/// Family por fecha: si la app queda abierta pasada la medianoche, el
/// siguiente refresh de "hoy" pide el "ayer" correcto en vez de reusar el
/// del día anterior. Solo se vuelve a pedir en un refresh manual (que la
/// invalida), así que puede saltarse el cache HTTP sin costo extra — con
/// cache, ese refresh devolvería la misma respuesta vieja por 3 min.
final cotizacionesDelDiaProvider =
    FutureProvider.family<List<CotizacionResponse>, String>((ref, dia) {
  return _cotizacionesDelDia(ref, dia, bypassCache: true);
});

// ── Métricas del día ──────────────────────────────────────────────────────────

class MetricasHoy {
  const MetricasHoy({
    required this.vendido,
    required this.cotizado,
    required this.cantidad,
    required this.pendientes,
    required this.convertidas,
    this.vendidoAyer,
  });

  /// Suma de las cotizaciones convertidas en venta.
  final double vendido;

  /// Suma de todas las cotizaciones del día.
  final double cotizado;
  final int    cantidad;
  final int    pendientes;
  final int    convertidas;

  /// Vendido ayer. null si no se pudo cargar (la comparación es opcional).
  final double? vendidoAyer;

  /// Convertidas sobre el total de cotizaciones. 0 si no hubo cotizaciones.
  double get tasaConversion => cantidad == 0 ? 0 : convertidas / cantidad;

  /// Promedio por venta convertida. 0 si no hubo ventas.
  double get ticketPromedio => convertidas == 0 ? 0 : vendido / convertidas;

  static bool esConvertida(CotizacionResponse c) =>
      c.estado?.toLowerCase().startsWith('aceptad') == true;

  static double vendidoDe(List<CotizacionResponse> lista) => lista
      .where(esConvertida)
      .fold(0.0, (s, c) => s + (c.total ?? 0));

  factory MetricasHoy.from(
    List<CotizacionResponse> hoy, {
    List<CotizacionResponse>? ayer,
  }) {
    var convertidas = 0;
    var vendido = 0.0, cotizado = 0.0;
    for (final c in hoy) {
      final t = c.total ?? 0;
      cotizado += t;
      if (esConvertida(c)) {
        convertidas++;
        vendido += t;
      }
    }
    return MetricasHoy(
      vendido:     vendido,
      cotizado:    cotizado,
      cantidad:    hoy.length,
      pendientes:  hoy.length - convertidas,
      convertidas: convertidas,
      vendidoAyer: ayer == null ? null : vendidoDe(ayer),
    );
  }
}

/// null mientras "hoy" no tenga datos. Ayer es opcional: si falla o aún
/// carga, las métricas salen igual sin la comparación.
final metricasHoyProvider = Provider<MetricasHoy?>((ref) {
  final hoy = ref.watch(cotizacionesHoyProvider).valueOrNull;
  if (hoy == null) return null;
  final ayerDia =
      _fmtDia.format(nowPeru().subtract(const Duration(days: 1)));
  final ayer = ref.watch(cotizacionesDelDiaProvider(ayerDia)).valueOrNull;
  return MetricasHoy.from(hoy, ayer: ayer);
});
