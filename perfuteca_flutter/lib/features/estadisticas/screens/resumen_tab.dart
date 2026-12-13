import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart';
import 'package:perfuteca/features/estadisticas/widgets/estadisticas_shared.dart';
import 'package:perfuteca/features/ventas/screens/pendientes_screen.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/common/app_error_widget.dart';
import 'package:shimmer/shimmer.dart';

part 'resumen/hero_mes.dart';
part 'resumen/seccion_hoy.dart';
part 'resumen/pendientes_banner.dart';
part 'resumen/seccion_comun.dart';
part 'resumen/mini_semanal.dart';
part 'resumen/top_perfumes.dart';
part 'resumen/skeleton.dart';

class ResumenTab extends ConsumerStatefulWidget {
  const ResumenTab({super.key});

  @override
  ConsumerState<ResumenTab> createState() => _ResumenTabState();
}

class _ResumenTabState extends ConsumerState<ResumenTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ref.watch(resumenStatsProvider).when(
      loading: () => const _ResumenSkeleton(),
      error:   (e, _) => AppErrorWidget(
        error: e,
        title: 'Error al cargar estadísticas',
        subtitle: appErrorMessage(e),
        icon: Icons.wifi_off_rounded,
        subtle: true,
        onRetry: () {
          ref.invalidate(resumenBackendProvider);
          ref.invalidate(perfumesMapProvider);
          ref.invalidate(resumenStatsProvider);
          ref.invalidate(ventasDelDiaProvider);
        },
      ),
      data: (stats) => RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () async {
          ref.invalidate(resumenBackendProvider);
          ref.invalidate(perfumesMapProvider);
          ref.invalidate(resumenStatsProvider);
          ref.invalidate(ventasDelDiaProvider);
          await ref.read(resumenStatsProvider.future);
        },
        child: _ResumenBody(stats: stats),
      ),
    );
  }
}

// ── Body ──────────────────────────────────────────────────────────────────────

class _ResumenBody extends ConsumerStatefulWidget {
  const _ResumenBody({required this.stats});
  final ResumenStats stats;

  @override
  ConsumerState<_ResumenBody> createState() => _ResumenBodyState();
}

class _ResumenBodyState extends ConsumerState<_ResumenBody>
    with SingleTickerProviderStateMixin {
  late final _fadeCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..forward();

  @override
  void dispose() {
    _fadeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s      = widget.stats;
    // Fecha de los datos, no del reloj (ver ResumenStats.fecha).
    final now    = s.fecha;
    final semana  = ref.watch(semanaStatsProvider);
    final tamanios = ref.watch(tamaniosStatsProvider);

    return FadeTransition(
      opacity: CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut),
      child: ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        // ── Hoy — primero, es lo que más importa ─────────────────────────────
        _SeccionLabel('Hoy · ${_diaLabel(now)}', icono: Icons.wb_sunny_rounded),
        const SizedBox(height: AppSpacing.sm),
        GestureDetector(
          onTap: s.ventasHoy > 0
              ? () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: AppColors.surface,
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(AppSpacing.radiusLg),
                      ),
                    ),
                    builder: (_) => _VentasDiaSheet(fecha: now),
                  )
              : null,
          child: _SeccionHoy(
            ventasHoy:  s.ventasHoy,
            totalHoy:   s.totalHoy,
            mlHoy:      s.mlHoy,
            ticketProm: s.ticketPromedioHoy,
            tappable:   s.ventasHoy > 0,
            promedioDiario: s.promedioDiarioMes,
            variacionVsPromedio: s.variacionHoyVsPromedio,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        // ── Pendientes ────────────────────────────────────────────────────────
        if (s.pendientesCount > 0) ...[
          _PendientesBanner(
            count: s.pendientesCount,
            porEnvio: s.pendientesPorEnvio,
            onTap: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(
                    title: const Text('Pedidos pendientes'),
                    backgroundColor: AppColors.surface,
                    foregroundColor: AppColors.textPrimary,
                    elevation: 0,
                  ),
                  backgroundColor: AppColors.background,
                  body: const PendientesScreen(),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],

        // ── Este mes ─────────────────────────────────────────────────────────
        _HeroMesCard(stats: s, now: now),
        const SizedBox(height: AppSpacing.sm),

        // ── Esta semana ───────────────────────────────────────────────────────
        const _SeccionLabel('Esta semana', icono: Icons.calendar_view_week_rounded),
        const SizedBox(height: AppSpacing.sm),
        semana.when(
          loading: () => Shimmer.fromColors(
            baseColor: AppColors.primaryLight,
            highlightColor: AppColors.surface,
            child: skeletonBox(height: 108, radius: AppSpacing.radiusMd),
          ),
          error:   (_, __) => _SeccionError(
            mensaje: 'No se pudo cargar la semana',
            onRetry: () => ref.invalidate(semanaStatsProvider),
          ),
          data:    (sem) => _MiniSemanalCard(semana: sem),
        ),
        const SizedBox(height: AppSpacing.sm),

        // ── Más vendidos del mes (decants y completos por separado) ──────────
        if (s.masVendidosDecants.isNotEmpty) ...[
          const _SeccionLabel('Decants más vendidos del mes', icono: Icons.star_rounded),
          const SizedBox(height: AppSpacing.sm),
          _TopPerfumesCard(perfumes: s.masVendidosDecants, totalMes: s.totalMes),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (s.masVendidosCompletos.isNotEmpty) ...[
          const _SeccionLabel('Perfumes completos del mes', icono: Icons.inventory_2_rounded),
          const SizedBox(height: AppSpacing.sm),
          _TopPerfumesCard(
            perfumes: s.masVendidosCompletos,
            totalMes: s.totalMes,
            completos: true,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],

        // ── Mix del mes (tamaños) ─────────────────────────────────────────────
        tamanios.when(
          loading: () => const SizedBox.shrink(),
          error:   (_, __) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: _SeccionError(
              mensaje: 'No se pudo cargar el mix del mes',
              onRetry: () => ref.invalidate(tamaniosStatsProvider),
            ),
          ),
          data: (tams) => tams.isEmpty ? const SizedBox.shrink() : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const _SeccionLabel('Mix del mes', icono: Icons.water_drop_outlined),
                  TextButton(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: AppColors.surface,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(AppSpacing.radiusLg),
                        ),
                      ),
                      builder: (_) => _TamaniosDetalle(tamanios: tams),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primaryDark,
                      textStyle: AppTextStyles.caption
                          .copyWith(fontWeight: FontWeight.w600),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Ver detalle'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              _TamaniosChips(tamanios: tams),
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),

        const SizedBox(height: AppSpacing.xl),
      ],
      ),
    );
  }
}
