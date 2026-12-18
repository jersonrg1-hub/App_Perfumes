import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/agradecer_cuando.dart';
import 'package:perfuteca/core/utils/antiguedad_venta.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart';
import 'package:perfuteca/features/ventas/providers/agradecer_shalom_provider.dart';
import 'package:perfuteca/models/grupo_envio.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:perfuteca/repositories/ventas_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

export 'package:perfuteca/models/grupo_envio.dart';

// ── Historial de ventas (paginado, siempre fresco) ────────────────────────────

class HistorialState {
  const HistorialState({
    this.ventas = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.hasMore = true,
  });

  final List<VentaResponse> ventas;
  final bool isLoading;
  final bool isLoadingMore;
  final Object? error;
  final bool hasMore;

  HistorialState copyWith({
    List<VentaResponse>? ventas,
    bool? isLoading,
    bool? isLoadingMore,
    Object? error,
    bool clearError = false,
    bool? hasMore,
  }) =>
      HistorialState(
        ventas: ventas ?? this.ventas,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        error: clearError ? null : (error ?? this.error),
        hasMore: hasMore ?? this.hasMore,
      );
}

class HistorialNotifier extends Notifier<HistorialState> {
  static const _pageSize = 100;

  // Offset real ya consumido del servidor — distinto de state.ventas.length
  // porque el dedup por filaSheet puede descartar filas, y si se pagina por
  // el largo de la lista deduplicada el offset queda corrido para siempre.
  int _offset = 0;

  // Se incrementa en cada load(). loadMore() guarda el valor vigente al
  // arrancar y descarta su resultado si cambió — evita que una página
  // pedida antes de un refresh se aplique después sobre el estado ya
  // reseteado, corrompiendo _offset y duplicando/perdiendo filas.
  int _version = 0;

  @override
  HistorialState build() {
    Future.microtask(load);
    return const HistorialState(isLoading: true);
  }

  VentasRepository get _repo => ref.read(ventasRepositoryProvider);

  Future<void> load() async {
    final version = ++_version;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final page = await _repo.getVentas(
        limit: _pageSize,
        offset: 0,
        bypassCache: true,
      );
      if (version != _version) return;
      _offset = page.items.length;
      state = HistorialState(ventas: page.items, hasMore: page.hasMore);
    } catch (e) {
      if (version != _version) return;
      state = state.copyWith(isLoading: false, error: e);
    }
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.isLoadingMore || state.isLoading) return;
    final version = _version;
    state = state.copyWith(isLoadingMore: true);
    try {
      final page = await _repo.getVentas(
        limit: _pageSize,
        offset: _offset,
        bypassCache: true,
      );
      if (version != _version) return;
      _offset += page.items.length;
      final filasExistentes = state.ventas.map((v) => v.filaSheet).toSet();
      final nuevos =
          page.items.where((v) => !filasExistentes.contains(v.filaSheet));
      state = state.copyWith(
        ventas: [...state.ventas, ...nuevos],
        hasMore: page.hasMore,
        isLoadingMore: false,
      );
    } catch (e) {
      if (version != _version) return;
      state = state.copyWith(isLoadingMore: false, error: e);
    }
  }

  Future<void> refresh() => load();

  /// Los filtros de fecha del Historial filtran lo ya cargado: pide la
  /// siguiente página si aún no cubre desde [desde]. Sin esto "Este mes"
  /// mostraba solo la primera página y, si la lista no llenaba la pantalla,
  /// el scroll nunca pedía más. Se llama de nuevo con cada cambio de estado
  /// hasta quedar cubierto; se detiene ante un error (pull-to-refresh lo
  /// limpia).
  void cubrirDesde(DateTime desde) {
    if (state.isLoading || state.isLoadingMore || state.error != null) return;
    if (historialCubreDesde(state, desde)) return;
    loadMore();
  }
}

/// true si lo cargado ya incluye todas las ventas desde [desde] (día, hora
/// Perú). El backend las ordena por fecha descendente: basta con que la más
/// vieja cargada sea anterior a [desde], o que no queden páginas.
bool historialCubreDesde(HistorialState state, DateTime desde) {
  if (!state.hasMore) return true;
  final masVieja = fechaMasViejaVentas(state.ventas);
  return masVieja != null && masVieja.isBefore(desde);
}

/// Día de la venta más antigua con fecha legible, o null si no hay ninguna.
DateTime? fechaMasViejaVentas(List<VentaResponse> ventas) {
  DateTime? min;
  for (final v in ventas) {
    final d = DateTime.tryParse(v.fecha ?? '');
    if (d == null) continue;
    final dia = DateTime(d.year, d.month, d.day);
    if (min == null || dia.isBefore(min)) min = dia;
  }
  return min;
}

final historialProvider =
    NotifierProvider<HistorialNotifier, HistorialState>(HistorialNotifier.new);

// ── Ventas pendientes ─────────────────────────────────────────────────────────

final pendientesProvider = FutureProvider<List<VentaResponse>>((ref) {
  return ref.watch(ventasRepositoryProvider).getPendientes();
});

// ── Ventas por agradecer ──────────────────────────────────────────────────────

final porAgradecerProvider = FutureProvider<List<VentaResponse>>((ref) {
  return ref.watch(ventasRepositoryProvider).getPorAgradecer();
});

/// IDs de órdenes ocultadas optimistamente en "Agradecer" (enviadas/omitidas)
/// antes de que el API confirme. Público porque también lo lee el badge de
/// la pestaña en ventas_screen.
final agradecimientoRemovidosProvider =
    StateProvider<Set<String>>((ref) => const {});

/// Hora actual; en tests se reemplaza para fijar "hoy".
final relojProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// "Ahora", recalculado solo al pasar la medianoche: con la app abierta de un
/// día para otro, lo que ya toca agradecer aparece sin tener que refrescar.
final hoyProvider = Provider<DateTime>((ref) {
  final ahora = ref.watch(relojProvider)();
  final manana = DateTime(ahora.year, ahora.month, ahora.day + 1);
  final t = Timer(
    manana.difference(ahora) + const Duration(seconds: 1),
    ref.invalidateSelf,
  );
  ref.onDispose(t.cancel);
  return ahora;
});

/// Órdenes por agradecer ya agrupadas, sin las ocultadas optimistamente y
/// ordenadas de más reciente a más antigua, más las vencidas (para el
/// banner "omitir vencidas": [antiguedad] de 15+ días, contada desde que el
/// cliente tiene el pedido, no desde la venta; solo entre las que ya se
/// pueden agradecer, para no omitir un Shalom que el cliente aún no recoge),
/// la separación por tipo de envío (selector Motorizado/Shalom) y si cada
/// orden se puede agradecer hoy ([espera], por idCompra: Motorizado desde el
/// día siguiente a la entrega, Shalom cuando ya no está en Seguimiento de
/// Shalom Pro). Se calcula una vez por cambio de datos en vez de en cada
/// build de AgradecerScreen. Mantiene loading/error del origen.
final agradecerOrdenesProvider = Provider<
    AsyncValue<
        ({
          List<OrdenAgrupada> ordenes,
          List<OrdenAgrupada> vencidas,
          OrdenesPorEnvio porEnvio,
          Map<String, Espera> espera,
          Map<String, Antiguedad?> antiguedad,
        })>>(
  (ref) {
    final removidos = ref.watch(agradecimientoRemovidosProvider);
    final revision =
        ref.watch(revisionShalomProvider).valueOrNull ?? const RevisionShalom();
    final hoy = ref.watch(hoyProvider);
    return ref.watch(porAgradecerProvider).whenData((ventas) {
      final ordenes = agruparOrdenes(ventas)
          .where((o) => !removidos.contains(o.idCompra))
          .toList()
        ..sort((a, b) => (b.fecha ?? '').compareTo(a.fecha ?? ''));
      final antiguedad = {
        for (final o in ordenes)
          o.idCompra: antiguedadAgradecer(
            o,
            hoy: hoy,
            recogidaEl: revision.recogidaEl,
          ),
      };
      final espera = {
        for (final o in ordenes)
          o.idCompra: esperaAgradecer(
            o,
            hoy: hoy,
            recogidas: revision.recogidas,
            enCamino: revision.enCamino,
          ),
      };
      final vencidas = ordenes
          .where((o) =>
              espera[o.idCompra]!.tipo == EsperaAgradecer.listo &&
              _vencida(antiguedad[o.idCompra]))
          .toList();
      return (
        ordenes: ordenes,
        vencidas: vencidas,
        porEnvio: OrdenesPorEnvio.de(ordenes),
        espera: espera,
        antiguedad: antiguedad,
      );
    });
  },
);

bool _vencida(Antiguedad? a) =>
    a != null && a.dias >= diasAgradecimientoVencido;

/// Lo que muestra AgradecerScreen para el grupo de envío activo.
class VistaAgradecer {
  const VistaAgradecer({
    required this.vacia,
    required this.grupos,
    required this.grupo,
    required this.conteoHoy,
    required this.delGrupo,
    required this.paraHoy,
    required this.masAdelante,
    required this.vencidas,
    required this.porRevisar,
    required this.espera,
    required this.antiguedad,
    required this.ultimaRevision,
  });

  /// Ninguna orden por agradecer en ningún grupo.
  final bool vacia;

  final List<GrupoEnvio> grupos;

  /// Grupo mostrado: el elegido o, sin elección, el primero con algo para hoy.
  final GrupoEnvio grupo;

  /// Órdenes que se pueden agradecer hoy, por grupo (selector).
  final Map<GrupoEnvio, int> conteoHoy;

  /// Todas las órdenes del grupo (para podar la revisión Shalom).
  final List<OrdenAgrupada> delGrupo;

  /// Se pueden agradecer hoy: primero las más cerca de vencer; las ya
  /// vencidas al final (tienen su banner para omitirlas).
  final List<OrdenAgrupada> paraHoy;

  /// Aún no toca: primero las que tocan antes.
  final List<OrdenAgrupada> masAdelante;

  /// Vencidas del grupo (banner "Omitir todas").
  final List<OrdenAgrupada> vencidas;

  /// Shalom por revisar en Shalom Pro (Nro. de orden → código).
  final Map<String, String?> porRevisar;

  final Map<String, Espera> espera;
  final Map<String, Antiguedad?> antiguedad;

  /// Última revisión en Shalom Pro.
  final DateTime? ultimaRevision;
}

/// [agradecerOrdenesProvider] ya repartido para el grupo activo. Toda la
/// lógica de AgradecerScreen vive aquí (la pantalla solo dibuja).
final agradecerVistaProvider = Provider<AsyncValue<VistaAgradecer>>((ref) {
  final elegido = ref.watch(grupoAgradecerElegidoProvider);
  final revision = ref.watch(revisionShalomProvider).valueOrNull;
  return ref.watch(agradecerOrdenesProvider).whenData((datos) {
    final (:ordenes, :vencidas, :porEnvio, :espera, :antiguedad) = datos;
    bool listo(OrdenAgrupada o) =>
        espera[o.idCompra]!.tipo == EsperaAgradecer.listo;

    final grupos = porEnvio.grupos;
    final grupo = elegido == null
        ? grupos.firstWhere(
            (g) => porEnvio.de(g).any(listo),
            orElse: () => porEnvio.activo(null),
          )
        : porEnvio.activo(elegido);
    final delGrupo = porEnvio.de(grupo);

    // Más cerca de vencer primero; sin fecha y vencidas al final. El índice
    // desempata (List.sort no es estable): queda el orden por venta.
    int rango(OrdenAgrupada o) {
      final a = antiguedad[o.idCompra];
      if (_vencida(a)) return 2;
      return a == null ? 1 : 0;
    }

    final paraHoy = delGrupo.where(listo).indexed.toList()
      ..sort((x, y) {
        final (i, a) = x;
        final (j, b) = y;
        final r = rango(a).compareTo(rango(b));
        if (r != 0) return r;
        final d = (antiguedad[b.idCompra]?.dias ?? 0)
            .compareTo(antiguedad[a.idCompra]?.dias ?? 0);
        return d != 0 ? d : i.compareTo(j);
      });

    final lejos = DateTime(9999);
    final masAdelante = delGrupo.where((o) => !listo(o)).indexed.toList()
      ..sort((x, y) {
        final (i, a) = x;
        final (j, b) = y;
        final d = (espera[a.idCompra]!.desde ?? lejos)
            .compareTo(espera[b.idCompra]!.desde ?? lejos);
        return d != 0 ? d : i.compareTo(j);
      });

    return VistaAgradecer(
      vacia: ordenes.isEmpty,
      grupos: grupos,
      grupo: grupo,
      conteoHoy: {
        for (final g in grupos) g: porEnvio.de(g).where(listo).length,
      },
      delGrupo: delGrupo,
      paraHoy: [for (final (_, o) in paraHoy) o],
      masAdelante: [for (final (_, o) in masAdelante) o],
      vencidas: vencidas
          .where((o) => GrupoEnvio.de(o.tipoEnvio) == grupo)
          .toList(),
      porRevisar: grupo == GrupoEnvio.shalom
          ? ordenesPorRevisar(delGrupo,
              recogidas: revision?.recogidas ?? const {})
          : const {},
      espera: espera,
      antiguedad: antiguedad,
      ultimaRevision: revision?.ultima,
    );
  });
});

/// Cuántas órdenes se pueden agradecer hoy (badge de la pestaña).
final agradecerHoyConteoProvider = Provider<int>((ref) =>
    ref
        .watch(agradecerOrdenesProvider)
        .valueOrNull
        ?.espera
        .values
        .where((e) => e.tipo == EsperaAgradecer.listo)
        .length ??
    0);

/// Grupo elegido en Agradecer. Solo en memoria (a diferencia de Pendientes):
/// null = el primero con órdenes.
final grupoAgradecerElegidoProvider = StateProvider<GrupoEnvio?>((ref) => null);

class AgradecimientoNotifier extends Notifier<void> {
  @override
  void build() {}

  /// Retorna true si el API confirmó. No invalida porAgradecerProvider: la
  /// tarjeta ya se ocultó vía agradecimientoRemovidosProvider, refetchear
  /// solo agregaría un parpadeo.
  Future<bool> marcar({
    required String idVenta,
    required String valor,
    required List<int> filasSheet,
  }) async {
    try {
      await ref.read(ventasRepositoryProvider).marcarAgradecimiento(
            idVenta: idVenta,
            valor: valor,
            filasSheet: filasSheet,
          );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Marca varias órdenes con [valor]. Secuencial a propósito: cada PUT
  /// escribe en Sheets y el backend corre con 1 worker — en paralelo solo
  /// arriesga rate limit. Retorna los idCompra que fallaron.
  Future<List<String>> marcarVarias({
    required List<OrdenAgrupada> ordenes,
    required String valor,
  }) async {
    final fallidas = <String>[];
    for (final o in ordenes) {
      final ok =
          await marcar(idVenta: o.idCompra, valor: valor, filasSheet: o.filas);
      if (!ok) fallidas.add(o.idCompra);
    }
    return fallidas;
  }
}

final agradecimientoProvider =
    NotifierProvider<AgradecimientoNotifier, void>(AgradecimientoNotifier.new);

/// IDs de órdenes removidas optimísticamente (Entregado/Anulado) antes de
/// que el API confirme. Se limpia al refrescar.
final pendientesRemovidosProvider =
    StateProvider<Set<String>>((ref) => const {});

/// Órdenes separadas por tipo de envío (Pendientes y Agradecer).
class OrdenesPorEnvio {
  const OrdenesPorEnvio(this.porGrupo);

  /// Reparte [ordenes] por grupo manteniendo su orden relativo.
  factory OrdenesPorEnvio.de(Iterable<OrdenAgrupada> ordenes) {
    final porGrupo = {for (final g in GrupoEnvio.values) g: <OrdenAgrupada>[]};
    for (final o in ordenes) {
      porGrupo[GrupoEnvio.de(o.tipoEnvio)]!.add(o);
    }
    return OrdenesPorEnvio(porGrupo);
  }

  final Map<GrupoEnvio, List<OrdenAgrupada>> porGrupo;

  bool get vacio => porGrupo.values.every((l) => l.isEmpty);

  /// Motorizado y Shalom siempre; "Otros" solo si tiene órdenes.
  List<GrupoEnvio> get grupos => [
        GrupoEnvio.motorizado,
        GrupoEnvio.shalom,
        if (porGrupo[GrupoEnvio.otros]!.isNotEmpty) GrupoEnvio.otros,
      ];

  List<OrdenAgrupada> de(GrupoEnvio g) => porGrupo[g]!;

  /// Grupo a mostrar: el que eligió la usuaria si sigue disponible; si nunca
  /// eligió (o "Otros" desapareció), el primero que tenga órdenes.
  GrupoEnvio activo(GrupoEnvio? elegido) {
    final disponibles = grupos;
    if (elegido != null && disponibles.contains(elegido)) return elegido;
    return disponibles.firstWhere(
      (g) => porGrupo[g]!.isNotEmpty,
      orElse: () => GrupoEnvio.motorizado,
    );
  }
}

/// Mantiene loading/error de [pendientesProvider]; agrupa, excluye las
/// removidas optimísticamente y ordena de más antigua a más nueva.
final pendientesAgrupadosProvider =
    Provider<AsyncValue<OrdenesPorEnvio>>((ref) {
  final removidos = ref.watch(pendientesRemovidosProvider);
  return ref.watch(pendientesProvider).whenData((ventas) {
    final ordenes = agruparOrdenes(ventas)
        .where((o) => !removidos.contains(o.idCompra))
        .toList()
      ..sort((a, b) => (a.fecha ?? '').compareTo(b.fecha ?? ''));
    return OrdenesPorEnvio.de(ordenes);
  });
});

/// Último grupo elegido en Pendientes, guardado en SharedPreferences para
/// que se mantenga al salir de la pantalla o cerrar la app. null = nunca
/// eligió (se usa el primer grupo con órdenes).
class GrupoEnvioElegidoNotifier extends Notifier<GrupoEnvio?> {
  static const _key = 'pendientes_grupo_envio';
  bool _elegidoEnSesion = false;

  @override
  GrupoEnvio? build() {
    _cargar();
    return null;
  }

  Future<void> _cargar() async {
    final prefs = await SharedPreferences.getInstance();
    final guardado = prefs.getString(_key);
    // Si la usuaria ya tocó el selector mientras cargaba, gana su elección.
    if (_elegidoEnSesion || guardado == null) return;
    final g = GrupoEnvio.values.where((g) => g.name == guardado).firstOrNull;
    if (g != null) state = g;
  }

  Future<void> elegir(GrupoEnvio g) async {
    _elegidoEnSesion = true;
    state = g;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, g.name);
  }
}

final grupoEnvioElegidoProvider =
    NotifierProvider<GrupoEnvioElegidoNotifier, GrupoEnvio?>(
        GrupoEnvioElegidoNotifier.new);

// ── Actualizar estado de venta ────────────────────────────────────────────────

/// ok=false si el API falló. warning: la operación quedó pero con un aviso
/// del backend (ej. anulada sin poder reponer stock).
typedef ResultadoCambioEstado = ({bool ok, String? warning});

class EstadoVentaNotifier extends AsyncNotifier<void> {
  @override
  Future<void> build() async {}

  Future<ResultadoCambioEstado> actualizar({
    required String idVenta,
    required String nuevoEstado,
    required List<int> filasSheet,
  }) async {
    state = const AsyncLoading();
    try {
      final warning =
          await ref.read(ventasRepositoryProvider).actualizarEstadoOrden(
                idVenta: idVenta,
                nuevoEstado: nuevoEstado,
                filasSheet: filasSheet,
              );
      // Invalida cache para refrescar listas
      ref.invalidate(pendientesProvider);
      ref.invalidate(porAgradecerProvider);
      ref.invalidate(historialProvider);
      ref.invalidate(resumenBackendProvider);
      ref.invalidate(ventasDelDiaProvider);
      state = const AsyncData(null);
      return (ok: true, warning: warning);
    } catch (e) {
      state = AsyncError(e, StackTrace.current);
      return (ok: false, warning: null);
    }
  }
}

final estadoVentaProvider =
    AsyncNotifierProvider<EstadoVentaNotifier, void>(EstadoVentaNotifier.new);

// ── Cambio de estado diferido (Entregado/Anulado con Deshacer) ───────────────

/// Entregado/Anulado sin diálogo: la orden se oculta al instante y el API se
/// llama recién en [confirmar], cuando se cierra el snackbar de "Deshacer".
/// Diferir (en vez de marcar y luego revertir a "Pendiente" como en
/// Agradecer) evita depender de que el backend sepa des-anular una orden:
/// deshacer nunca toca el API.
class CambioEstadoDiferidoNotifier extends Notifier<void> {
  final Map<String, ({String estado, List<int> filas})> _enEspera = {};

  @override
  void build() {}

  /// IDs ocultos por un cambio aún no confirmado (o en vuelo) — un
  /// pull-to-refresh debe mantenerlos ocultos al limpiar los removidos.
  Set<String> get enEspera => _enEspera.keys.toSet();

  /// false si la orden ya tiene un cambio en espera (doble tap).
  bool programar(OrdenAgrupada orden, String nuevoEstado) {
    if (_enEspera.containsKey(orden.idCompra)) return false;
    _enEspera[orden.idCompra] = (estado: nuevoEstado, filas: orden.filas);
    ref
        .read(pendientesRemovidosProvider.notifier)
        .update((s) => {...s, orden.idCompra});
    return true;
  }

  void deshacer(String idCompra) {
    if (_enEspera.remove(idCompra) == null) return;
    ref
        .read(pendientesRemovidosProvider.notifier)
        .update((s) => {...s}..remove(idCompra));
  }

  /// Envía el cambio al API. Si falla, la orden reaparece con datos frescos
  /// del servidor (otro cambio pudo haberla resuelto). ok=true si no había
  /// nada en espera (ya deshecha).
  Future<ResultadoCambioEstado> confirmar(String idCompra) async {
    final p = _enEspera[idCompra];
    if (p == null) return (ok: true, warning: null);
    final resultado = await ref.read(estadoVentaProvider.notifier).actualizar(
          idVenta: idCompra,
          nuevoEstado: p.estado,
          filasSheet: p.filas,
        );
    // Se quita recién al terminar: mientras el API está en vuelo un refresh
    // no debe revivir la tarjeta.
    _enEspera.remove(idCompra);
    if (!resultado.ok) {
      ref
          .read(pendientesRemovidosProvider.notifier)
          .update((s) => {...s}..remove(idCompra));
      ref.invalidate(pendientesProvider);
    }
    return resultado;
  }
}

final cambioEstadoDiferidoProvider =
    NotifierProvider<CambioEstadoDiferidoNotifier, void>(
        CambioEstadoDiferidoNotifier.new);

// ── Corregir nombre / dirección de una venta ─────────────────────────────────

/// Nombre y dirección son lo único editable de una venta ya registrada.
/// Solo envía los campos que cambiaron (recortados); si ninguno cambió no
/// llama al API. true si se guardó (o no había nada que guardar).
class EdicionVentaNotifier extends Notifier<void> {
  @override
  void build() {}

  Future<bool> guardar({
    required OrdenAgrupada orden,
    required String comprador,
    required String direccion,
  }) async {
    final cambios = cambiosEdicionVenta(
      orden: orden,
      comprador: comprador,
      direccion: direccion,
    );
    if (cambios == null) return true;
    try {
      await ref.read(ventasRepositoryProvider).editarDatosVenta(
            idVenta: orden.idCompra,
            filasSheet: orden.filas,
            comprador: cambios.comprador,
            direccion: cambios.direccion,
          );
    } catch (_) {
      return false;
    }
    ref.invalidate(pendientesProvider);
    ref.invalidate(porAgradecerProvider);
    ref.invalidate(historialProvider);
    ref.invalidate(clientesStatsProvider);
    return true;
  }
}

final edicionVentaProvider =
    NotifierProvider<EdicionVentaNotifier, void>(EdicionVentaNotifier.new);

/// Campos a enviar al editar una orden: null el que no cambió (comparando
/// sin espacios ni mayúsculas, porque el backend guarda en Title Case).
/// null si no cambió ninguno.
({String? comprador, String? direccion})? cambiosEdicionVenta({
  required OrdenAgrupada orden,
  required String comprador,
  required String direccion,
}) {
  String norm(String? s) => (s ?? '').trim().toLowerCase();
  final c = comprador.trim();
  final d = direccion.trim();
  final nuevoComprador =
      c.isNotEmpty && norm(c) != norm(orden.comprador) ? c : null;
  final nuevaDireccion =
      d.isNotEmpty && norm(d) != norm(orden.direccion) ? d : null;
  if (nuevoComprador == null && nuevaDireccion == null) return null;
  return (comprador: nuevoComprador, direccion: nuevaDireccion);
}
