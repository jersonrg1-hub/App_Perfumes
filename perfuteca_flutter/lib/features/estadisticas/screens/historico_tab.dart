import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart';
import 'package:perfuteca/features/estadisticas/widgets/estadisticas_shared.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/common/app_error_widget.dart';
import 'package:shimmer/shimmer.dart';

part 'historico/timeline_meses.dart';
part 'historico/ranking.dart';
part 'historico/detalle_periodo.dart';
part 'historico/top_perfumes.dart';
part 'historico/compara_meses.dart';
part 'historico/skeleton.dart';

// Título de cada sección del tab (un punto más chico que heading2).
final _tituloSeccion = AppTextStyles.heading2.copyWith(fontSize: 15);

class HistoricoTab extends ConsumerStatefulWidget {
  const HistoricoTab({super.key});

  @override
  ConsumerState<HistoricoTab> createState() => _HistoricoTabState();
}

class _HistoricoTabState extends ConsumerState<HistoricoTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ref.watch(historialGlobalProvider).when(
      loading: () => const _HistoricoSkeleton(),
      error:   (e, _) => AppErrorWidget(
        error: e,
        title: 'Error al cargar historial',
        subtitle: appErrorMessage(e),
        icon: Icons.wifi_off_rounded,
        subtle: true,
        onRetry: () {
          ref.invalidate(ventasDelDiaProvider);
          ref.invalidate(historicoBackendProvider);
          ref.invalidate(historialGlobalProvider);
          ref.invalidate(perfumesMapProvider);
        },
      ),
      data: (stats) => RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () async {
          ref.invalidate(ventasDelDiaProvider);
          ref.invalidate(historicoBackendProvider);
          ref.invalidate(historialGlobalProvider);
          ref.invalidate(perfumesMapProvider);
          await ref.read(historialGlobalProvider.future);
        },
        child: _HistoricoBody(stats: stats),
      ),
    );
  }
}

// ── Body ──────────────────────────────────────────────────────────────────────

class _HistoricoBody extends StatelessWidget {
  const _HistoricoBody({required this.stats});
  final HistorialGlobalStats stats;

  // Decoración del hero: no depende de los datos, así que se define una sola
  // vez en vez de reconstruir gradient/boxShadow en cada rebuild de la tab.
  static const _heroDecoration = BoxDecoration(
    gradient: LinearGradient(
      colors: [AppColors.heroGradientStart, AppColors.heroGradientEnd],
      begin: Alignment.topLeft,
      end:   Alignment.bottomRight,
    ),
    borderRadius: BorderRadius.all(Radius.circular(AppSpacing.radiusLg)),
    boxShadow: [
      BoxShadow(
        color:      AppColors.heroShadow,
        blurRadius: 12,
        offset:     Offset(0, 4),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final s = stats;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        // ── Hero: totales globales ─────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: _heroDecoration,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'DESDE EL INICIO',
                style: AppTextStyles.eyebrow.copyWith(color: AppColors.gold),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'S/ ${formatMonto(s.totalIngresos)}',
                style: AppTextStyles.metricHero
                    .copyWith(color: AppColors.heroTextPrimary),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing:    AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  StatChip(Icons.receipt_long_rounded,
                      '${s.totalVentas} ventas'),
                  StatChip(Icons.water_drop_outlined,
                      '${s.totalMl} ml'),
                  StatChip(Icons.group_outlined,
                      '${s.clientesUnicos} clientes'),
                  StatChip(Icons.calendar_today_rounded,
                      '${s.diasActivo} días activo'),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: AppSpacing.sm),

        // ── Cards: ticket promedio + promedio mensual ──────────────────────
        Row(
          children: [
            Expanded(
              child: _MiniCard(
                icono:  Icons.trending_up_rounded,
                titulo: 'Ticket promedio',
                valor:  'S/ ${s.ticketPromedio.toStringAsFixed(2)}',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _MiniCard(
                icono:  Icons.calendar_month_rounded,
                titulo: 'Promedio mensual',
                valor:  'S/ ${formatMonto(s.promedioMensual)}',
              ),
            ),
          ],
        ),

        const SizedBox(height: AppSpacing.lg),

        // ── Comparar meses — visible antes del timeline ───────────────────
        const _ComparaMesesSection(),
        const SizedBox(height: AppSpacing.lg),

        // ── Timeline de meses ─────────────────────────────────────────────
        Row(
          children: [
            const Icon(Icons.calendar_month_rounded,
                size: 16, color: AppColors.textPrimary),
            const SizedBox(width: AppSpacing.xs + AppSpacing.xxs),
            Text(
              'Evolución mensual',
              style: _tituloSeccion,
            ),
          ],
        ),
        if (s.primeraVenta != null) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Primera venta: ${fmtFechaCorta(s.primeraVenta!)}',
            style: AppTextStyles.bodySmall
                .copyWith(color: AppColors.textMuted),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),

        if (s.porMes.isEmpty)
          Center(
            child: Text(
              'Sin ventas entregadas registradas',
              style: AppTextStyles.bodySmall
                  .copyWith(color: AppColors.textMuted),
            ),
          )
        else
          _TimelineMeses(
            meses:    s.porMes,
            mejorMes: s.mejorMesClave,
          ),

        const SizedBox(height: AppSpacing.lg),
        const _DetallePeriodoSection(),
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }
}
