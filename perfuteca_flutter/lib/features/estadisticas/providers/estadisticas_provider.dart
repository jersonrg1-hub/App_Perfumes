import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:perfuteca/repositories/estadisticas_repository.dart';
import 'package:perfuteca/repositories/ventas_repository.dart';

// Perú es UTC-5 fijo (sin DST) — el backend agrupa "hoy"/mes/semana con esa
// fecha, así que la UI debe usar el mismo día en vez del reloj local del
// dispositivo (evita desfases con viajeros o celulares mal configurados).
// Se devuelve como DateTime "local" (no isUtc) a propósito: DateTime.parse()
// de fechas sin hora (ej. "2026-08-07", como vienen del backend) también
// crea DateTime locales — si nowPeru() quedara marcado isUtc=true, cualquier
// .isBefore/.isAfter/.difference/.subtract que lo mezcle con esas fechas
// compararía instantes absolutos con convenciones de offset distintas y
// volvería a romperse justo en el caso (huso del dispositivo ≠ Perú) que
// se busca arreglar.
DateTime nowPeru() {
  final u = DateTime.now().toUtc().subtract(const Duration(hours: 5));
  return DateTime(u.year, u.month, u.day, u.hour, u.minute, u.second,
      u.millisecond, u.microsecond);
}

// Proveedor principal: datos pre-agregados del backend (hoy, mes, semana, top)
final resumenBackendProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  ref.keepAlive();
  return ref.watch(estadisticasRepositoryProvider).getResumen();
});

// Ventas de UN día — alimenta el detalle de ventas de un día en ResumenTab.
// El backend filtra por fecha (GET /ventas/?fecha=YYYY-MM-DD), así que solo
// viajan las ventas de ese día sin importar cuántas filas tenga el Sheet.
// Antes se bajaba TODO el historial paginado (crecía con cada venta).
// La key se normaliza a medianoche para que la misma fecha comparta caché.
// Se sigue paginando por si un día excepcional supera 500 items.
final ventasDelDiaProvider =
    FutureProvider.autoDispose.family<List<VentaResponse>, DateTime>((ref, dia) async {
  final repo = ref.watch(ventasRepositoryProvider);
  final ventas = <VentaResponse>[];
  var offset = 0;
  while (true) {
    final page = await repo.getVentas(
      limit: 500, offset: offset, fecha: dia, bypassCache: true,
    );
    ventas.addAll(page.items);
    if (!page.hasMore || page.items.isEmpty) break;
    offset += page.items.length;
  }
  return ventas;
});

// Históricos pre-agregados del backend (sin tope de 500) — alimenta
// historialGlobalProvider, mesesDisponiblesProvider y mesStatsMapProvider.
final historicoBackendProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  ref.keepAlive();
  return ref.watch(estadisticasRepositoryProvider).getHistorico();
});

// ── Resumen (hoy + mes + top perfumes) ───────────────────────────────────────

class DistritoStat {
  const DistritoStat({
    required this.nombre,
    required this.pedidos,
    required this.totalSoles,
  });
  final String nombre;
  final int    pedidos;
  final double totalSoles;
}

class TopPerfume {
  const TopPerfume({
    required this.nombre,
    required this.marca,
    required this.totalMl,
    required this.totalSoles,
    this.cantidad = 0,
    this.idPerfume = '',
  });
  // Id normalizado ("7.0" → "7") — sirve para navegar a /catalogo/:id.
  final String idPerfume;
  final String nombre;
  final String marca;
  final int    totalMl;
  final double totalSoles;
  // Filas de venta (= frascos, en la lista de completos).
  final int    cantidad;
}

class ResumenStats {
  const ResumenStats({
    required this.ventasHoy,
    required this.totalHoy,
    required this.ticketPromedioHoy,
    required this.mlHoy,
    required this.ventasMes,
    required this.totalMes,
    required this.ticketPromedioMes,
    required this.mlMes,
    required this.ventasMesPasado,
    required this.totalMesPasado,
    required this.pendientesCount,
    required this.masVendidosDecants,
    required this.masVendidosCompletos,
    required this.fecha,
    this.totalMesPasadoAFecha,
    this.ventasMesPasadoAFecha,
    this.pendientesPorEnvio = const {},
  });
  final int    ventasHoy;
  final double totalHoy;
  final double ticketPromedioHoy;
  final int    mlHoy;
  final int    ventasMes;
  final double totalMes;
  final double ticketPromedioMes;
  final int    mlMes;
  final int    ventasMesPasado;
  final double totalMesPasado;
  final int    pendientesCount;
  final List<TopPerfume> masVendidosDecants;
  final List<TopPerfume> masVendidosCompletos;
  // Fecha (Perú) con la que se calcularon estos datos. La UI la usa para
  // etiquetas (mes, "Hoy · …") en vez de nowPeru(): si la app queda abierta
  // pasada la medianoche, textos y números siguen siendo coherentes.
  final DateTime fecha;
  int get diaDelMes => fecha.day;
  // Mes pasado hasta el mismo día; null si el backend aún no lo envía.
  final double? totalMesPasadoAFecha;
  final int?    ventasMesPasadoAFecha;
  // Órdenes pendientes por Tipo_Envio ("Motorizado", "Shalom", "Otro").
  final Map<String, int> pendientesPorEnvio;

  bool get comparaAFecha => totalMesPasadoAFecha != null;

  /// Total del mes pasado contra el que se compara el mes en curso.
  double get totalMesComparable => totalMesPasadoAFecha ?? totalMesPasado;
  int    get ventasMesComparable => ventasMesPasadoAFecha ?? ventasMesPasado;

  double get variacionMes => totalMesComparable > 0
      ? (totalMes - totalMesComparable) / totalMesComparable * 100
      : 0;

  /// Promedio diario de los días ya cerrados del mes (excluye hoy, que va
  /// en curso). Null el día 1: no hay días previos.
  double? get promedioDiarioMes =>
      diaDelMes > 1 ? (totalMes - totalHoy) / (diaDelMes - 1) : null;

  double? get variacionHoyVsPromedio {
    final p = promedioDiarioMes;
    if (p == null || p <= 0) return null;
    return (totalHoy - p) / p * 100;
  }
}

final resumenStatsProvider = FutureProvider<ResumenStats>((ref) async {
  ref.keepAlive();
  final data        = await ref.watch(resumenBackendProvider.future);
  final perfumesMap = await ref.watch(perfumesMapProvider.future);
  return resumenStatsFromJson(data, perfumesMap, nowPeru());
});

/// Mapea la respuesta de /estadisticas/resumen a [ResumenStats].
/// [hoy] = fecha en Perú (inyectable para tests).
ResumenStats resumenStatsFromJson(
  Map<String, dynamic> data,
  Map<String, dynamic> perfumesMap,
  DateTime hoy,
) {
  final aFecha    = data['mes_pasado_a_fecha'] as Map<String, dynamic>?;
  final porEnvio  = data['pendientes_por_envio'] as Map<String, dynamic>? ?? {};
  final hoyData   = data['hoy']       as Map<String, dynamic>? ?? {};
  final mes       = data['mes']       as Map<String, dynamic>? ?? {};
  final mesPasado = data['mes_pasado'] as Map<String, dynamic>? ?? {};
  final pendientesData = data['pendientes'] as int? ?? 0;

  final (decantsRaw, completosRaw) = _topPorTipoRaw(data);
  final masVendidosDecants = decantsRaw.take(5)
      .map((e) => _topPerfumeFromJson(e as Map<String, dynamic>, perfumesMap))
      .toList();
  final masVendidosCompletos = completosRaw.take(5)
      .map((e) => _topPerfumeFromJson(e as Map<String, dynamic>, perfumesMap))
      .toList();

  final ventasHoy = (hoyData['ventas'] as num?)?.toInt() ?? 0;
  final totalHoy  = (hoyData['total']  as num?)?.toDouble() ?? 0;
  final ventasMes = (mes['ventas'] as num?)?.toInt() ?? 0;
  final totalMes  = (mes['total']  as num?)?.toDouble() ?? 0;

  return ResumenStats(
    ventasHoy:         ventasHoy,
    totalHoy:          totalHoy,
    ticketPromedioHoy: ventasHoy > 0 ? totalHoy / ventasHoy : 0,
    mlHoy:             (hoyData['ml'] as num?)?.toInt() ?? 0,
    ventasMes:         ventasMes,
    totalMes:          totalMes,
    ticketPromedioMes: ventasMes > 0 ? totalMes / ventasMes : 0,
    mlMes:             (mes['ml'] as num?)?.toInt() ?? 0,
    ventasMesPasado:   (mesPasado['ventas'] as num?)?.toInt() ?? 0,
    totalMesPasado:    (mesPasado['total']  as num?)?.toDouble() ?? 0,
    pendientesCount:   pendientesData,
    masVendidosDecants:   masVendidosDecants,
    masVendidosCompletos: masVendidosCompletos,
    fecha:                DateTime(hoy.year, hoy.month, hoy.day),
    totalMesPasadoAFecha:  (aFecha?['total']  as num?)?.toDouble(),
    ventasMesPasadoAFecha: (aFecha?['ventas'] as num?)?.toInt(),
    pendientesPorEnvio: {
      for (final e in porEnvio.entries) e.key: (e.value as num?)?.toInt() ?? 0,
    },
  );
}

// ── Tamaños ───────────────────────────────────────────────────────────────────

class TamanioStat {
  const TamanioStat({
    required this.ml,
    required this.cantidad,
    required this.total,
  });
  final int    ml;
  final int    cantidad;
  final double total;
}

/// Mapea una lista cruda `{ml, cantidad, total}` del backend a [TamanioStat],
/// ordenada por cantidad descendente.
List<TamanioStat> tamaniosFromJson(List<dynamic> raw) {
  return raw
      .map((e) {
        final m = e as Map<String, dynamic>;
        return TamanioStat(
          ml:       (m['ml']       as num?)?.toInt()    ?? 0,
          cantidad: (m['cantidad'] as num?)?.toInt()    ?? 0,
          total:    (m['total']    as num?)?.toDouble() ?? 0,
        );
      })
      .toList()
    ..sort((a, b) => b.cantidad.compareTo(a.cantidad));
}

// Pre-agregado por el backend sobre TODO el mes (sin tope de 500 filas).
final tamaniosStatsProvider = FutureProvider<List<TamanioStat>>((ref) async {
  ref.keepAlive();
  final data = await ref.watch(resumenBackendProvider.future);
  return tamaniosFromJson(data['tamanios'] as List<dynamic>? ?? []);
});

// ── Desglose genérico (tamaño / tipo de envío) — usado en HistoricoTab ────────

class DesgloseItem {
  const DesgloseItem({
    required this.label,
    required this.cantidad,
    required this.total,
  });
  final String label;
  final int    cantidad;
  final double total;
}

List<DesgloseItem> tamaniosDesglose(List<dynamic> raw) {
  return tamaniosFromJson(raw)
      .map((t) => DesgloseItem(
            label:    '${t.ml} ml',
            cantidad: t.cantidad,
            total:    t.total,
          ))
      .toList();
}

List<DesgloseItem> tiposEnvioDesglose(List<dynamic> raw) {
  return raw
      .map((e) {
        final m = e as Map<String, dynamic>;
        return DesgloseItem(
          label:    m['tipo'] as String? ?? '',
          cantidad: (m['cantidad'] as num?)?.toInt()    ?? 0,
          total:    (m['total']    as num?)?.toDouble() ?? 0,
        );
      })
      .toList()
    ..sort((a, b) => b.cantidad.compareTo(a.cantidad));
}

// ── Semanal ───────────────────────────────────────────────────────────────────

class DiaStat {
  const DiaStat({
    required this.fecha,
    required this.numOrdenes,
    required this.total,
  });
  final DateTime fecha;
  final int      numOrdenes;
  final double   total;
}

class SemanaStat {
  const SemanaStat({
    required this.total,
    required this.totalMl,
    required this.numOrdenes,
    required this.porDia,
    required this.inicio,
    required this.fin,
    required this.totalSemanaAnterior,
    required this.hoy,
  });
  final double        total;
  final int           totalMl;
  final int           numOrdenes;
  final List<DiaStat> porDia;
  final DateTime      inicio;
  final DateTime      fin;
  /// Semana anterior hasta el mismo día de la semana (lunes→hoy-7) si el
  /// backend lo manda; si no, la semana anterior completa.
  final double        totalSemanaAnterior;
  /// Día (Perú) con el que se calcularon los datos — la UI marca "hoy" y los
  /// días futuros con esta fecha, no con el reloj, para que sigan coherentes
  /// si la app queda abierta pasada la medianoche.
  final DateTime      hoy;

  double get variacionSemana => totalSemanaAnterior > 0
      ? (total - totalSemanaAnterior) / totalSemanaAnterior * 100
      : 0;

  /// Índice en [porDia] del día con más ingresos; null si no hubo ventas.
  int? get mejorDiaIdx {
    int? idx;
    for (var i = 0; i < porDia.length; i++) {
      if (porDia[i].total > 0 &&
          (idx == null || porDia[i].total > porDia[idx].total)) {
        idx = i;
      }
    }
    return idx;
  }
}

final semanaStatsProvider = FutureProvider<SemanaStat>((ref) async {
  ref.keepAlive();
  final data = await ref.watch(resumenBackendProvider.future);
  return semanaStatFromJson(data, nowPeru());
});

/// Mapea el bloque semanal de /estadisticas/resumen a [SemanaStat].
/// [ahora] = fecha en Perú (inyectable para tests).
SemanaStat semanaStatFromJson(Map<String, dynamic> data, DateTime ahora) {
  final semanalRaw = data['semanal'] as List<dynamic>? ?? [];
  // Comparar la semana en curso contra la anterior completa daba caídas
  // falsas los primeros días: se usa la anterior "a la misma fecha" y se
  // cae a la completa solo si el backend aún no la manda.
  final semAnt = (data['semana_anterior_a_fecha_total'] as num?)?.toDouble() ??
      (data['semana_anterior_total'] as num?)?.toDouble() ??
      0;

  // Derivar inicio/fin a partir de hoy en Perú — mismo huso que usa el
  // backend para agrupar 'semanal' (ver nota de nowPeru() arriba).
  final hoy    = DateTime(ahora.year, ahora.month, ahora.day);
  final inicio = hoy.subtract(Duration(days: hoy.weekday - 1));
  final fin    = inicio.add(const Duration(days: 6));

  final porDia = semanalRaw.map((e) {
    final map = e as Map<String, dynamic>;
    return DiaStat(
      fecha:      DateTime.parse(map['fecha'] as String),
      numOrdenes: (map['ordenes'] as num?)?.toInt() ?? 0,
      total:      (map['total']   as num?)?.toDouble() ?? 0,
    );
  }).toList();

  return SemanaStat(
    total:               porDia.fold(0.0, (s, d) => s + d.total),
    totalMl:             semanalRaw.fold<int>(
        0, (s, e) => s + ((e as Map)['ml'] as num? ?? 0).toInt()),
    numOrdenes:          porDia.fold(0, (s, d) => s + d.numOrdenes),
    porDia:              porDia,
    inicio:              inicio,
    fin:                 fin,
    totalSemanaAnterior: semAnt,
    hoy:                 hoy,
  );
}

// ── Meses disponibles (para comparación) ─────────────────────────────────────

final mesesDisponiblesProvider = FutureProvider<List<String>>((ref) async {
  ref.keepAlive();
  final data   = await ref.watch(historicoBackendProvider.future);
  final porMes = data['por_mes'] as List<dynamic>? ?? [];
  return porMes
      .map((e) => (e as Map<String, dynamic>)['clave'] as String)
      .toList()
    ..sort();
});

// ── Mapa de stats por mes ─────────────────────────────────────────────────────

class MesStat {
  const MesStat({
    required this.numOrdenes,
    required this.total,
    this.label = '',
  });
  final int    numOrdenes;
  final double total;
  // "Nov 2026" — vacío si el backend no lo manda; la UI cae a la clave.
  final String label;

  double get ticketPromedio => numOrdenes > 0 ? total / numOrdenes : 0;
}

final mesStatsMapProvider = FutureProvider<Map<String, MesStat>>((ref) async {
  ref.keepAlive();
  final data   = await ref.watch(historicoBackendProvider.future);
  final porMes = data['por_mes'] as List<dynamic>? ?? [];

  return {
    for (final e in porMes)
      (e as Map<String, dynamic>)['clave'] as String: MesStat(
        numOrdenes: (e['num_ordenes'] as num?)?.toInt() ?? 0,
        total:      (e['total'] as num?)?.toDouble() ?? 0,
        label:      e['label'] as String? ?? '',
      ),
  };
});

// ── Clientes ──────────────────────────────────────────────────────────────────

class ClienteStat {
  const ClienteStat({
    required this.celular,
    required this.nombre,
    required this.direccion,
    required this.distrito,
    required this.totalCompras,
    required this.totalItems,
    required this.totalGastado,
    required this.primeraCompra,
    required this.ultimaCompra,
  });
  final String  celular;
  final String  nombre;
  final String  direccion;
  final String  distrito;
  final int     totalCompras;
  final int     totalItems;
  final double  totalGastado;
  final String? primeraCompra;
  final String? ultimaCompra;
}

// Lista de clientes pre-agregada por el backend — mucho más ligero que
// descargar 500 ventas y procesarlas localmente.
final clientesStatsProvider = FutureProvider<List<ClienteStat>>((ref) async {
  ref.keepAlive();
  final lista = await ref.watch(estadisticasRepositoryProvider).getClientes();
  return lista.map((m) => ClienteStat(
    celular:       m['celular']       as String?  ?? '',
    nombre:        m['nombre']        as String?  ?? '',
    direccion:     m['direccion']     as String?  ?? '',
    distrito:      m['distrito']      as String?  ?? '',
    totalCompras:  m['total_compras'] as int?     ?? 0,
    totalItems:    m['total_items']   as int?     ?? 0,
    totalGastado:  (m['total_gastado'] as num?)?.toDouble() ?? 0.0,
    primeraCompra: m['primera_compra'] as String?,
    ultimaCompra:  m['ultima_compra']  as String?,
  )).toList();
});

// Historial de ventas de un cliente — carga on-demand al expandir la tarjeta.
final ventasClienteProvider =
    FutureProvider.autoDispose.family<List<VentaResponse>, String>(
  (ref, celular) =>
      ref.watch(ventasRepositoryProvider).getVentasCliente(celular),
);

// ── Histórico por perfume individual (usado en DetallePerfumeScreen) ─────────
// Reusa /historico (ya cargado en el resto de estadísticas) — evita un
// endpoint dedicado. `top_perfumes` ahí trae TODOS los perfumes vendidos
// alguna vez (sin cap de n), así que sirve como índice completo por id.

class PerfumeHistoricoStat {
  const PerfumeHistoricoStat({required this.totalMl, required this.totalSoles});
  final int    totalMl;
  final double totalSoles;
}

final historicoPorPerfumeProvider =
    FutureProvider<Map<String, PerfumeHistoricoStat>>((ref) async {
  ref.keepAlive();
  final data = await ref.watch(historicoBackendProvider.future);
  final raw  = data['top_perfumes'] as List<dynamic>? ?? [];

  final map = <String, PerfumeHistoricoStat>{};
  for (final e in raw) {
    final m      = e as Map<String, dynamic>;
    final normId = normalizeId(m['id_perfume']?.toString() ?? '');
    map[normId] = PerfumeHistoricoStat(
      totalMl:    (m['total_ml']    as num?)?.toInt()    ?? 0,
      totalSoles: (m['total_soles'] as num?)?.toDouble() ?? 0,
    );
  }
  return map;
});

// ── Historial global (todo el tiempo) ─────────────────────────────────────────

class MesStatHistorico {
  const MesStatHistorico({
    required this.clave,
    required this.label,
    required this.numOrdenes,
    required this.total,
    required this.totalMl,
    this.topDecants   = const [],
    this.topCompletos = const [],
  });
  final String         clave;
  final String         label;
  final int            numOrdenes;
  final double         total;
  final int            totalMl;
  final List<TopPerfume> topDecants;
  final List<TopPerfume> topCompletos;

  double get ticketPromedio => numOrdenes > 0 ? total / numOrdenes : 0;
}

class HistorialGlobalStats {
  const HistorialGlobalStats({
    required this.totalVentas,
    required this.totalIngresos,
    required this.totalMl,
    required this.ticketPromedio,
    required this.clientesUnicos,
    required this.diasActivo,
    required this.primeraVenta,
    required this.promedioMensual,
    required this.porMes,
    required this.mejorMesClave,
  });
  final int                    totalVentas;
  final double                 totalIngresos;
  final int                    totalMl;
  final double                 ticketPromedio;
  final int                    clientesUnicos;
  final int                    diasActivo;
  final String?                primeraVenta;
  final double                 promedioMensual;
  final List<MesStatHistorico> porMes;
  final String?                mejorMesClave;
}

TopPerfume _topPerfumeFromJson(Map<String, dynamic> e, Map<String, dynamic> perfumesMap) {
  final id     = e['id_perfume']?.toString() ?? '';
  final normId = normalizeId(id);
  final p      = perfumesMap[normId];
  return TopPerfume(
    // Solo navegable si sigue en el catálogo (si no, el detalle daría 404).
    idPerfume:  p != null ? normId : '',
    nombre:     p?.nombre ?? 'Perfume #$id',
    marca:      p?.marca  ?? '',
    totalMl:    (e['total_ml']    as num?)?.toInt()    ?? 0,
    totalSoles: (e['total_soles'] as num?)?.toDouble() ?? 0,
    cantidad:   (e['cantidad']    as num?)?.toInt()    ?? 0,
  );
}

/// (top_decants, top_completos) de un bloque del backend (resumen o un mes).
/// Backend previo a la separación solo trae 'top_perfumes' — se trata como
/// decants para no dejar la sección vacía mientras no se redeploye.
(List<dynamic>, List<dynamic>) _topPorTipoRaw(Map<String, dynamic> m) {
  final decants = m['top_decants'] as List<dynamic>?;
  if (decants == null) {
    return (m['top_perfumes'] as List<dynamic>? ?? [], const []);
  }
  return (decants, m['top_completos'] as List<dynamic>? ?? []);
}

/// /historico y el catálogo en paralelo: antes se esperaba uno y recién
/// después se pedía el otro, sumando ambas latencias al abrir Histórico.
Future<(Map<String, dynamic>, Map<String, dynamic>)> _historicoYPerfumes(
  Ref ref,
) async {
  final dataF     = ref.watch(historicoBackendProvider.future);
  final perfumesF = ref.watch(perfumesMapProvider.future);
  // Evita "unhandled error" si dataF falla mientras se espera perfumesF.
  dataF.ignore();
  perfumesF.ignore();
  return (await dataF, await perfumesF);
}

final historialGlobalProvider = FutureProvider<HistorialGlobalStats>((ref) async {
  ref.keepAlive();
  final (data, perfumesMap) = await _historicoYPerfumes(ref);

  final totalVentas   = (data['total_ventas']    as num?)?.toInt()    ?? 0;
  final totalIngresos = (data['total_ingresos']  as num?)?.toDouble() ?? 0;
  final totalMl       = (data['total_ml']        as num?)?.toInt()    ?? 0;
  final clientesUnicos = (data['clientes_unicos'] as num?)?.toInt()   ?? 0;
  final primeraVenta  = data['primera_venta'] as String?;

  int diasActivo = 0;
  if (primeraVenta != null) {
    try {
      diasActivo = nowPeru().difference(DateTime.parse(primeraVenta)).inDays + 1;
    } catch (_) {}
  }

  final porMesRaw = data['por_mes'] as List<dynamic>? ?? [];
  final porMes = porMesRaw.map((e) {
    final m = e as Map<String, dynamic>;
    final (decantsRaw, completosRaw) = _topPorTipoRaw(m);
    return MesStatHistorico(
      clave:       m['clave'] as String,
      label:       m['label'] as String,
      numOrdenes:  (m['num_ordenes'] as num?)?.toInt() ?? 0,
      total:       (m['total']      as num?)?.toDouble() ?? 0,
      totalMl:     (m['total_ml']   as num?)?.toInt() ?? 0,
      topDecants: decantsRaw
          .map((pe) => _topPerfumeFromJson(pe as Map<String, dynamic>, perfumesMap))
          .toList(),
      topCompletos: completosRaw
          .map((pe) => _topPerfumeFromJson(pe as Map<String, dynamic>, perfumesMap))
          .toList(),
    );
  }).toList();

  final mejorMesClave   = data['mejor_mes_clave']  as String?;
  final promedioMensual = (data['promedio_mensual'] as num?)?.toDouble() ?? 0;

  return HistorialGlobalStats(
    totalVentas:          totalVentas,
    totalIngresos:        totalIngresos,
    totalMl:              totalMl,
    ticketPromedio:       totalVentas > 0 ? totalIngresos / totalVentas : 0.0,
    clientesUnicos:       clientesUnicos,
    diasActivo:           diasActivo,
    primeraVenta:         primeraVenta,
    promedioMensual:      promedioMensual,
    porMes:               porMes,
    mejorMesClave:        mejorMesClave,
  );
});

List<DistritoStat> _distritosFromJson(List<dynamic> raw) => raw.map((e) {
      final m = e as Map<String, dynamic>;
      return DistritoStat(
        nombre:     m['nombre'] as String? ?? '',
        pedidos:    (m['pedidos']     as num?)?.toInt()    ?? 0,
        totalSoles: (m['total_soles'] as num?)?.toDouble() ?? 0,
      );
    }).toList();

// ── Tendencias (Timeline / Comparar meses) ────────────────────────────────────

/// 'YYYY-MM' de una fecha.
String claveMes(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

/// Clave del mes calendario anterior ('2026-01' → '2025-12').
String mesAnteriorClave(String clave) {
  final p = clave.split('-');
  return claveMes(DateTime(int.parse(p[0]), int.parse(p[1]) - 1));
}

/// % de cambio de [actual] respecto a [anterior]; null si no hay base.
double? variacionPct(double actual, double anterior) =>
    anterior == 0 ? null : (actual - anterior) / anterior * 100;

/// Total estimado a fin de mes al ritmo actual. Null los días 1-2: con tan
/// pocos días la extrapolación sale absurda.
double? proyeccionMes(double totalAlDia, DateTime hoy) {
  if (hoy.day < 3) return null;
  final diasDelMes = DateTime(hoy.year, hoy.month + 1, 0).day;
  return totalAlDia / hoy.day * diasDelMes;
}

// ── Detalle por período (Desglose + Top perfumes + Distritos) ─────────────────

enum TopOrden { volumen, soles }

/// Ordena una copia de [lista]. `volumen` = ml, o frascos si [completos].
List<TopPerfume> ordenarTop(
  List<TopPerfume> lista,
  TopOrden orden, {
  bool completos = false,
}) {
  num clave(TopPerfume p) => switch (orden) {
        TopOrden.soles   => p.totalSoles,
        TopOrden.volumen => completos ? p.cantidad : p.totalMl,
      };
  return [...lista]..sort((a, b) {
      final c = clave(b).compareTo(clave(a));
      if (c != 0) return c;
      final s = b.totalSoles.compareTo(a.totalSoles);
      return s != 0 ? s : a.nombre.compareTo(b.nombre);
    });
}

class HistoricoPeriodo {
  const HistoricoPeriodo({
    required this.desgloseTamanio,
    required this.desgloseEnvio,
    required this.topDecants,
    required this.topCompletos,
    required this.topTodos,
    required this.distritos,
  });
  final List<DesgloseItem> desgloseTamanio;
  final List<DesgloseItem> desgloseEnvio;
  final List<TopPerfume>   topDecants;
  final List<TopPerfume>   topCompletos;
  final List<TopPerfume>   topTodos;
  final List<DistritoStat> distritos;
}

/// Arma el detalle de [periodo] ('todo' o 'YYYY-MM') desde el JSON de
/// /historico. Un mes sin datos devuelve listas vacías.
HistoricoPeriodo historicoPeriodoDesdeJson(
  Map<String, dynamic> data,
  String periodo,
  Map<String, dynamic> perfumesMap,
) {
  final Map<String, dynamic> bloque;
  if (periodo == 'todo') {
    bloque = {
      'tamanios':      data['tamanios_total'],
      'tipos_envio':   data['tipos_envio_total'],
      'top_perfumes':  data['top_perfumes'],
      'distritos':     data['ranking_distritos'],
      // Backend sin redeploy no manda *_total → _topPorTipoRaw cae a
      // top_perfumes como decants.
      if (data.containsKey('top_decants_total'))
        'top_decants':   data['top_decants_total'],
      if (data.containsKey('top_completos_total'))
        'top_completos': data['top_completos_total'],
    };
  } else {
    final porMes = (data['por_mes'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    bloque = porMes.firstWhere(
      (m) => m['clave'] == periodo,
      orElse: () => const <String, dynamic>{},
    );
  }

  List<TopPerfume> tops(List<dynamic> raw) => raw
      .map((e) => _topPerfumeFromJson(e as Map<String, dynamic>, perfumesMap))
      .toList();

  final (decantsRaw, completosRaw) = _topPorTipoRaw(bloque);
  return HistoricoPeriodo(
    desgloseTamanio: tamaniosDesglose(bloque['tamanios'] as List<dynamic>? ?? []),
    desgloseEnvio:   tiposEnvioDesglose(bloque['tipos_envio'] as List<dynamic>? ?? []),
    topDecants:      tops(decantsRaw),
    topCompletos:    tops(completosRaw),
    topTodos:        tops(bloque['top_perfumes'] as List<dynamic>? ?? []),
    distritos:       _distritosFromJson(bloque['distritos'] as List<dynamic>? ?? []),
  );
}

final historicoPeriodoProvider =
    FutureProvider.family<HistoricoPeriodo, String>((ref, periodo) async {
  final (data, perfumesMap) = await _historicoYPerfumes(ref);
  return historicoPeriodoDesdeJson(data, periodo, perfumesMap);
});
