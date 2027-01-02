import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/antiguedad_venta.dart';
import 'package:perfuteca/core/utils/direccion_mapa.dart';
import 'package:perfuteca/core/utils/whatsapp_launcher.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart'
    show perfumesMapProvider;
import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:perfuteca/features/etiquetas/screens/etiquetas_screen.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart'
    show nowPeru;
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/features/ventas/widgets/editar_datos_venta_sheet.dart';
import 'package:perfuteca/features/ventas/widgets/cambio_estado_snackbar.dart';
import 'package:perfuteca/features/ventas/widgets/datos_shalom.dart';
import 'package:perfuteca/features/ventas/screens/shalom_pro_screen.dart';
import 'package:perfuteca/features/ventas/widgets/envio_shalom_sheet.dart';
import 'package:perfuteca/features/ventas/widgets/selector_grupo_envio.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/common/app_error_widget.dart';
import 'package:perfuteca/widgets/common/empty_state_widget.dart';
import 'package:perfuteca/widgets/common/orden_item_row.dart';
import 'package:perfuteca/widgets/common/staggered_list_item.dart';
import 'package:shimmer/shimmer.dart';
import 'package:url_launcher/url_launcher.dart';

part 'pendientes/orden_card.dart';
part 'pendientes/detalles_orden.dart';

// Días desde la fecha de la orden hasta hoy (Perú) — null si la fecha no
// parsea. Compartido entre el borde de urgencia de la card y su badge.
int? _diasPendiente(String? fecha) => diasDesdeVenta(fecha, hoy: nowPeru());

// ── Pantalla ──────────────────────────────────────────────────────────────────

class PendientesScreen extends ConsumerStatefulWidget {
  const PendientesScreen({super.key});

  @override
  ConsumerState<PendientesScreen> createState() => _PendientesScreenState();
}

class _PendientesScreenState extends ConsumerState<PendientesScreen> {
  // Órdenes que ya reprodujeron su animación de entrada — persiste mientras
  // la pantalla vive, así una tarjeta no vuelve a animarse solo porque su
  // índice cambió al resolverse otras órdenes por encima de ella.
  final Set<String> _yaAnimadas = {};

  @override
  void initState() {
    super.initState();
    // Los pedidos que ya no están pendientes no necesitan su marca de
    // "etiquetas impresas" (lista del API, no la filtrada por "Deshacer").
    ref.listenManual(pendientesProvider, (_, s) {
      final ventas = s.valueOrNull;
      if (ventas == null) return;
      ref
          .read(etiquetasImpresasProvider.notifier)
          .podar({for (final v in ventas) v.idCompra});
    }, fireImmediately: true);
  }

  // Las que esperan su snackbar de "Deshacer" (o el API) siguen ocultas: si
  // no, un pull-to-refresh durante esos 6 s las revive como pendientes.
  void _limpiarRemovidos() {
    ref.read(pendientesRemovidosProvider.notifier).state =
        ref.read(cambioEstadoDiferidoProvider.notifier).enEspera;
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(pendientesAgrupadosProvider);
    final perfumesMap = ref.watch(perfumesMapProvider).valueOrNull ?? {};
    final elegido = ref.watch(grupoEnvioElegidoProvider);

    return async.when(
      loading: () => const _PendientesShimmer(),
      error: (e, _) => AppErrorWidget(
        error: e,
        title: 'Error al cargar pendientes',
        subtitle:
            'No se pudo conectar. Verifica tu conexión e intenta de nuevo.',
        onRetry: () {
          _limpiarRemovidos();
          ref.invalidate(pendientesProvider);
        },
      ),
      data: (pendientes) {
        Future<void> onRefresh() async {
          _limpiarRemovidos();
          ref.invalidate(pendientesProvider);
          await ref.read(pendientesProvider.future);
        }

        if (pendientes.vacio) {
          return RefreshIndicator(
            onRefresh: onRefresh,
            // RefreshIndicator necesita un Scrollable descendiente para
            // detectar el gesto de pull — EmptyStateWidget por sí solo
            // (Center + Column) no lo tiene y el pull-to-refresh no dispara.
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: const EmptyStateWidget(
                    icon: Icons.check_circle_outline_rounded,
                    title: '¡Todo entregado!',
                    subtitle: 'No hay órdenes pendientes',
                    // Para revisar Shalom Pro aunque no haya ventas que
                    // completar (los envíos ya guardados no se proponen).
                    action: _BotonShalomPro(),
                  ),
                ),
              ),
            ),
          );
        }

        final grupos = pendientes.grupos;
        final grupo = pendientes.activo(elegido);

        return _ListaOrdenes(
          ordenes: pendientes.de(grupo),
          perfumesMap: perfumesMap,
          onRefresh: onRefresh,
          yaAnimadas: _yaAnimadas,
          vacioTitulo: 'Sin pendientes por ${grupo.label}',
          mostrarEscaner: grupo == GrupoEnvio.shalom,
          selector: SelectorGrupoEnvio(
            grupos: grupos,
            seleccionado: grupo,
            conteo: {for (final g in grupos) g: pendientes.de(g).length},
            onChanged: (g) =>
                ref.read(grupoEnvioElegidoProvider.notifier).elegir(g),
          ),
        );
      },
    );
  }
}

// ── Lista de órdenes ──────────────────────────────────────────────────────────

class _ListaOrdenes extends StatelessWidget {
  const _ListaOrdenes({
    required this.ordenes,
    required this.perfumesMap,
    required this.onRefresh,
    required this.yaAnimadas,
    required this.selector,
    required this.vacioTitulo,
    this.mostrarEscaner = false,
  });
  final List<OrdenAgrupada> ordenes;
  final Map<String, Perfume> perfumesMap;
  final Future<void> Function() onRefresh;
  final Set<String> yaAnimadas;
  final Widget selector;
  final String vacioTitulo;

  /// Botón "Escanear comprobante" (solo en el grupo Shalom con pedidos).
  final bool mostrarEscaner;

  @override
  Widget build(BuildContext context) {
    final totalPendiente = ordenes.fold(0.0, (s, o) => s + o.total);
    final sinComprobante = mostrarEscaner
        ? ordenes.where((o) => !o.tieneDatosShalom).length
        : 0;

    return Column(
      children: [
        selector,
        _ResumenBanner(cantidad: ordenes.length, total: totalPendiente),
        _BotonEtiquetasGrupo(ordenes: ordenes, perfumesMap: perfumesMap),
        if (mostrarEscaner && ordenes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => mostrarEnvioShalom(context),
                    icon: const Icon(Icons.document_scanner_outlined, size: 18),
                    label: const Text('Escanear'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: _BotonShalomPro(faltan: sinComprobante)),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: onRefresh,
            child: ordenes.isEmpty
                ? LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: ConstrainedBox(
                        constraints:
                            BoxConstraints(minHeight: constraints.maxHeight),
                        child: EmptyStateWidget(
                          icon: Icons.check_circle_outline_rounded,
                          title: vacioTitulo,
                          subtitle: 'Todo entregado en este grupo',
                          action: mostrarEscaner ? const _BotonShalomPro() : null,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    itemCount: ordenes.length,
                    itemBuilder: (_, i) {
                      final id = ordenes[i].idCompra;
                      return StaggeredListItem(
                        key: ValueKey(id),
                        id: id,
                        index: i,
                        yaAnimadas: yaAnimadas,
                        child: OrdenAgrupadaCard(
                          orden: ordenes[i],
                          perfumesMap: perfumesMap,
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

/// Abre Shalom Pro para traer orden y código de los envíos. [faltan]:
/// pendientes Shalom sin comprobante (el camino de cada día: el contador va
/// aquí y no en "Escanear").
class _BotonShalomPro extends StatelessWidget {
  const _BotonShalomPro({this.faltan = 0});
  final int faltan;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => traerDeShalomPro(context),
      icon: const Icon(Icons.cloud_download_outlined, size: 18),
      label: Text(
        faltan == 0 ? 'Traer de Shalom Pro' : 'Shalom Pro · faltan $faltan',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// "Etiquetas de N pedidos": todos los pedidos del grupo en un lote, con
/// pausa entre pedidos. Solo con 2 o más (para uno está el botón de la tarjeta).
class _BotonEtiquetasGrupo extends ConsumerWidget {
  const _BotonEtiquetasGrupo({required this.ordenes, required this.perfumesMap});
  final List<OrdenAgrupada> ordenes;
  final Map<String, Perfume> perfumesMap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pedidos = pedidosConEtiquetas(ordenes, perfumesMap);
    if (pedidos.length < 2) return const SizedBox.shrink();
    final impresos =
        ref.watch(etiquetasImpresasProvider).valueOrNull ?? const <String>{};
    final faltan =
        pedidos.where((p) => !impresos.contains(p.idCompra)).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => EtiquetasScreen(pedidos: pedidos))),
          icon: const Icon(Icons.label_outline_rounded, size: 18),
          label: Text(faltan == pedidos.length
              ? 'Etiquetas de ${pedidos.length} pedidos'
              : 'Etiquetas · faltan $faltan de ${pedidos.length}'),
        ),
      ),
    );
  }
}

// ── Banner resumen ────────────────────────────────────────────────────────────

class _ResumenBanner extends StatefulWidget {
  const _ResumenBanner({required this.cantidad, required this.total});
  final int cantidad;
  final double total;

  @override
  State<_ResumenBanner> createState() => _ResumenBannerState();
}

class _ResumenBannerState extends State<_ResumenBanner> {
  // Arranca en 0 solo la primera vez — en refreshes posteriores anima desde
  // el valor previo, igual que MetricasHoyGrid/_MetricasRow, así el conteo
  // no vuelve a 0 en cada pull-to-refresh sin motivo.
  double _totalPrevio = 0;

  @override
  void didUpdateWidget(covariant _ResumenBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    _totalPrevio = oldWidget.total;
  }

  @override
  Widget build(BuildContext context) {
    final cantidad = widget.cantidad;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.warningSurface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.schedule_rounded,
              size: 20, color: AppColors.warning),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              '$cantidad orden${cantidad != 1 ? 'es' : ''} pendiente${cantidad != 1 ? 's' : ''}',
              style: AppTextStyles.body.copyWith(
                color: AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: _totalPrevio, end: widget.total),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => Text(
              'S/ ${v.toStringAsFixed(2)}',
              style: AppTextStyles.priceSm.copyWith(color: AppColors.warning),
            ),
          ),
        ],
      ),
    );
  }
}
