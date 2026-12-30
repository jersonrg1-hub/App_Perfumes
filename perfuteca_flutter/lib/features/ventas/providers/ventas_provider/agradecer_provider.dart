part of '../ventas_provider.dart';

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
