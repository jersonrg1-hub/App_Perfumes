import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/agradecer_cuando.dart';
import 'package:perfuteca/core/utils/antiguedad_venta.dart';
import 'package:perfuteca/core/utils/fecha_corta.dart';
import 'package:perfuteca/core/utils/mensaje_agradecimiento.dart';
import 'package:perfuteca/core/utils/whatsapp_launcher.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart'
    show perfumesMapProvider;
import 'package:perfuteca/features/ventas/providers/agradecer_shalom_provider.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/features/ventas/screens/shalom_pro_screen.dart';
import 'package:perfuteca/features/ventas/widgets/selector_grupo_envio.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/common/app_error_widget.dart';
import 'package:perfuteca/widgets/common/app_loading_widget.dart';
import 'package:perfuteca/widgets/common/empty_state_widget.dart';
import 'package:perfuteca/widgets/common/staggered_list_item.dart';

part 'agradecer/agradecer_card.dart';
part 'agradecer/espera_card.dart';

/// Evita doble-tap mientras corre [accion] (abrir WhatsApp / responder el
/// API). Sin setState: el botón no cambia de aspecto, solo ignora toques.
mixin _UnaAccionALaVez<T extends StatefulWidget> on State<T> {
  bool _procesando = false;

  Future<void> unaVez(Future<void> Function() accion) async {
    if (_procesando) return;
    _procesando = true;
    try {
      await accion();
    } finally {
      _procesando = false;
    }
  }
}

class AgradecerScreen extends ConsumerStatefulWidget {
  const AgradecerScreen({super.key});

  @override
  ConsumerState<AgradecerScreen> createState() => _AgradecerScreenState();
}

class _AgradecerScreenState extends ConsumerState<AgradecerScreen> {
  // Órdenes que ya reprodujeron su animación de entrada (ver PendientesScreen).
  final Set<String> _yaAnimadas = {};

  // Evita doble-tap en "Omitir todas" mientras corren los PUT.
  bool _omitiendoVencidas = false;

  /// Sección "Más adelante" desplegada.
  bool _masAdelanteAbierto = false;

  /// Shalom Pro abierto para revisar (evita abrirlo dos veces).
  bool _revisandoShalom = false;

  /// Abre Shalom Pro, revisa cuáles de las Shalom aún no recogidas ya no
  /// están en Seguimiento (= recogidas) y lo guarda en el celular.
  Future<void> _revisarShalom(
    List<OrdenAgrupada> shalom,
    Map<String, String?> porRevisar,
  ) async {
    if (_revisandoShalom || porRevisar.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _revisandoShalom = true);
    final ResultadoRevisionShalom? res;
    try {
      res = await revisarEnShalomPro(context, porRevisar);
    } finally {
      // Siempre se libera: si Shalom Pro falla, el botón no queda muerto.
      if (mounted) setState(() => _revisandoShalom = false);
    }
    if (!mounted || res == null) return;
    await ref.read(revisionShalomProvider.notifier).aplicar(
      res,
      vigentes: {for (final o in shalom) claveShalom(o)},
    );
    // Solo se revisaron las que faltaban: todo lo recogido es nuevo.
    final r = res.recogidas.length;
    final c = res.enCamino.length;
    messenger.showSnackBar(SnackBar(
      content: Text(r == 0
          ? 'Nadie recogió todavía · $c en camino'
          : '$r nuevo${r == 1 ? '' : 's'} para hoy · $c en camino'),
    ));
  }

  /// "Ya lo recogió" a mano (pedido Shalom sin N° de orden).
  void _marcarRecogido(OrdenAgrupada o, List<OrdenAgrupada> shalom) {
    HapticFeedback.selectionClick();
    ref.read(revisionShalomProvider.notifier).marcarRecogido(
      claveShalom(o),
      vigentes: {for (final x in shalom) claveShalom(x)},
    );
  }

  /// Omite en lote las órdenes con [diasAgradecimientoVencido]+ días.
  /// Mismo patrón optimista que _AgradecerCard._resolver: ocultar, marcar,
  /// revertir las fallidas, y ofrecer Deshacer.
  Future<void> _omitirVencidas(List<OrdenAgrupada> vencidas) async {
    if (_omitiendoVencidas || vencidas.isEmpty) return;
    setState(() => _omitiendoVencidas = true);

    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final removidos = container.read(agradecimientoRemovidosProvider.notifier);
    final notifier = container.read(agradecimientoProvider.notifier);
    final ids = vencidas.map((o) => o.idCompra).toSet();

    removidos.update((s) => {...s, ...ids});
    final fallidas =
        await notifier.marcarVarias(ordenes: vencidas, valor: 'Omitido');

    if (mounted) setState(() => _omitiendoVencidas = false);

    if (fallidas.isNotEmpty) {
      removidos.update((s) => {...s}..removeAll(fallidas));
      container.invalidate(porAgradecerProvider);
    }
    final ok = vencidas.where((o) => !fallidas.contains(o.idCompra)).toList();
    if (ok.isEmpty) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Error al omitir las ventas antiguas'),
        backgroundColor: AppColors.error,
      ));
      return;
    }

    messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      persist: false,
      content: Text(fallidas.isEmpty
          ? '${ok.length} venta${ok.length != 1 ? 's' : ''} omitida${ok.length != 1 ? 's' : ''}'
          : '${ok.length} omitidas · ${fallidas.length} con error'),
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () async {
          final okIds = ok.map((o) => o.idCompra).toSet();
          removidos.update((s) => {...s}..removeAll(okIds));
          final fallUndo =
              await notifier.marcarVarias(ordenes: ok, valor: 'Pendiente');
          // Refetch siempre (ver Deshacer en _AgradecerCard).
          container.invalidate(porAgradecerProvider);
          if (fallUndo.isNotEmpty) {
            messenger.showSnackBar(SnackBar(
              content: Text('No se pudieron restaurar ${fallUndo.length}'),
              backgroundColor: AppColors.error,
            ));
          }
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(agradecerVistaProvider);
    final hoy = ref.watch(hoyProvider);

    Future<void> onRefresh() async {
      ref.read(agradecimientoRemovidosProvider.notifier).state = const {};
      ref.invalidate(porAgradecerProvider);
      await ref.read(porAgradecerProvider.future);
    }

    return async.when(
      loading: () => const AppLoadingWidget(),
      error: (e, _) => AppErrorWidget(
        error: e,
        title: 'Error al cargar agradecimientos',
        subtitle:
            'No se pudo conectar. Verifica tu conexión e intenta de nuevo.',
        onRetry: () {
          ref.read(agradecimientoRemovidosProvider.notifier).state = const {};
          ref.invalidate(porAgradecerProvider);
        },
      ),
      data: (v) {
        if (v.vacia) {
          return _Vacio(
            onRefresh: onRefresh,
            title: '¡Todos agradecidos!',
            subtitle: 'Las ventas que entregues aparecerán aquí',
          );
        }

        // Separadas como en Pendientes: Motorizado / Shalom (/ Otros).
        final grupo = v.grupo;
        final delGrupo = v.delGrupo;
        final paraHoy = v.paraHoy;
        final masAdelante = v.masAdelante;

        final hijos = <Widget>[
          if (v.vencidas.isNotEmpty)
            _VencidasBanner(
              cantidad: v.vencidas.length,
              procesando: _omitiendoVencidas,
              onOmitir: () => _omitirVencidas(v.vencidas),
            ),
          if (v.porRevisar.isNotEmpty)
            _RevisarShalom(
              cantidad: v.porRevisar.length,
              ultima: v.ultimaRevision,
              hoy: hoy,
              revisando: _revisandoShalom,
              onRevisar: () => _revisarShalom(delGrupo, v.porRevisar),
            ),
          for (final (i, o) in paraHoy.indexed)
            StaggeredListItem(
              key: ValueKey(o.idCompra),
              id: o.idCompra,
              index: i,
              yaAnimadas: _yaAnimadas,
              child: _AgradecerCard(
                  orden: o, antiguedad: v.antiguedad[o.idCompra]),
            ),
          if (paraHoy.isEmpty && masAdelante.isNotEmpty) const _NadaHoy(),
          if (masAdelante.isNotEmpty) ...[
            _MasAdelanteHeader(
              cantidad: masAdelante.length,
              abierto: _masAdelanteAbierto,
              onTap: () =>
                  setState(() => _masAdelanteAbierto = !_masAdelanteAbierto),
            ),
            if (_masAdelanteAbierto)
              for (final o in masAdelante)
                _EsperaCard(
                  key: ValueKey('espera-${o.idCompra}'),
                  orden: o,
                  espera: v.espera[o.idCompra]!,
                  hoy: hoy,
                  onRecogido: () => _marcarRecogido(o, delGrupo),
                ),
          ],
        ];

        return Column(
          children: [
            SelectorGrupoEnvio(
              grupos: v.grupos,
              seleccionado: grupo,
              // Cuenta lo que se puede agradecer hoy en cada grupo.
              conteo: v.conteoHoy,
              onChanged: (g) =>
                  ref.read(grupoAgradecerElegidoProvider.notifier).state = g,
            ),
            Expanded(
              child: delGrupo.isEmpty
                  ? _Vacio(
                      onRefresh: onRefresh,
                      title: 'Nada por agradecer en ${grupo.label}',
                      subtitle: 'Las entregas de este grupo aparecerán aquí',
                    )
                  : RefreshIndicator(
                      color: AppColors.primary,
                      onRefresh: onRefresh,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        children: hijos,
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Estado vacío con pull-to-refresh (necesita un Scrollable para dispararse).
class _Vacio extends StatelessWidget {
  const _Vacio({
    required this.onRefresh,
    required this.title,
    required this.subtitle,
  });
  final Future<void> Function() onRefresh;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: onRefresh,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: EmptyStateWidget(
              icon: Icons.favorite_border_rounded,
              title: title,
              subtitle: subtitle,
            ),
          ),
        ),
      ),
    );
  }
}
