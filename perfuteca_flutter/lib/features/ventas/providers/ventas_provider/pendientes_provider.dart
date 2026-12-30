part of '../ventas_provider.dart';

// ── Ventas pendientes ─────────────────────────────────────────────────────────

final pendientesProvider = FutureProvider<List<VentaResponse>>((ref) {
  return ref.watch(ventasRepositoryProvider).getPendientes();
});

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
    _sinAvisar.remove(orden.idCompra); // de un envío anterior: ya no aplica
    _enEspera[orden.idCompra] = (estado: nuevoEstado, filas: orden.filas);
    ref
        .read(pendientesRemovidosProvider.notifier)
        .update((s) => {...s, orden.idCompra});
    return true;
  }

  /// Llamadas al API ya en curso, por idCompra: un segundo [confirmar] (el
  /// snackbar que se cierra después de [confirmarTodas]) reusa la misma en
  /// vez de repetir el PUT.
  final Map<String, Future<ResultadoCambioEstado>> _enVuelo = {};

  /// Resultado de lo que [confirmarTodas] envió sin snackbar que lo
  /// muestre (la app estaba en segundo plano): lo recibe el [confirmar]
  /// del snackbar al cerrarse, para que un error o un aviso (anulada sin
  /// reponer stock) no se pierda.
  final Map<String, ResultadoCambioEstado> _sinAvisar = {};

  /// Con el API ya en vuelo no hace nada: el cambio ya se está guardando.
  void deshacer(String idCompra) {
    if (_enVuelo.containsKey(idCompra)) return;
    if (_enEspera.remove(idCompra) == null) return;
    ref
        .read(pendientesRemovidosProvider.notifier)
        .update((s) => {...s}..remove(idCompra));
  }

  /// Envía el cambio al API. Si falla, la orden reaparece con datos frescos
  /// del servidor (otro cambio pudo haberla resuelto). ok=true si no había
  /// nada en espera (ya deshecha).
  Future<ResultadoCambioEstado> confirmar(String idCompra) {
    final enCurso = _enVuelo[idCompra];
    if (enCurso != null) return enCurso;
    final yaEnviado = _sinAvisar.remove(idCompra);
    if (yaEnviado != null) return Future.value(yaEnviado);
    final p = _enEspera[idCompra];
    if (p == null) return Future.value((ok: true, warning: null));
    return _enVuelo[idCompra] = _enviar(idCompra, p);
  }

  /// Envía ya todo lo que espera su "Deshacer" — al pasar la app a segundo
  /// plano: si Android la cierra con el snackbar abierto, el cambio se
  /// perdía sin llegar al API. Secuencial (backend con 1 worker).
  Future<void> confirmarTodas() async {
    for (final id in _enEspera.keys.toList()) {
      _sinAvisar[id] = await confirmar(id);
    }
  }

  Future<ResultadoCambioEstado> _enviar(
    String idCompra,
    ({String estado, List<int> filas}) p,
  ) async {
    final resultado = await ref.read(estadoVentaProvider.notifier).actualizar(
          idVenta: idCompra,
          nuevoEstado: p.estado,
          filasSheet: p.filas,
        );
    // Se quita recién al terminar: mientras el API está en vuelo un refresh
    // no debe revivir la tarjeta.
    _enEspera.remove(idCompra);
    _enVuelo.remove(idCompra);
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
