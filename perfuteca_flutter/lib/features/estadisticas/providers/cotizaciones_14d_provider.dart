import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart'
    show nowPeru;
import 'package:perfuteca/models/cotizacion.dart';
import 'package:perfuteca/repositories/cotizaciones_repository.dart';

// ── Cotizaciones últimos 14 días, sin las de hoy ─────────────────────────────
// Las de hoy ya se ven en Ventas > Cotizaciones de Hoy — el tab de
// estadísticas muestra el resto del historial reciente para no duplicar la
// misma cotización en dos pantallas a la vez.

final cotizaciones14dProvider =
    FutureProvider<List<CotizacionResponse>>((ref) async {
  final ahora      = nowPeru();
  final hoy        = DateTime(ahora.year, ahora.month, ahora.day);
  final limite     = hoy.subtract(const Duration(days: 14));
  final fechaDesde = DateFormat('yyyy-MM-dd').format(limite);
  final page       = await ref.read(cotizacionesRepositoryProvider)
      .getCotizaciones(limit: 200, fechaDesde: fechaDesde, bypassCache: true);
  return page.items.where((c) {
    if (c.fecha == null) return false;
    try {
      final fecha = DateTime.parse(c.fecha!);
      return !fecha.isBefore(limite) && fecha.isBefore(hoy);
    } catch (_) {
      return false;
    }
  }).toList()
    ..sort((a, b) => (b.fecha ?? '').compareTo(a.fecha ?? ''));
});
