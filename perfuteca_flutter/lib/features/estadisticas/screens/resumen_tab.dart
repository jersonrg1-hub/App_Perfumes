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

// ── Hero card del mes ─────────────────────────────────────────────────────────

class _HeroMesCard extends StatelessWidget {
  const _HeroMesCard({required this.stats, required this.now});
  final ResumenStats stats;
  final DateTime     now;

  @override
  Widget build(BuildContext context) {
    final s          = stats;
    final variacion  = s.variacionMes;
    final comparable = s.totalMesComparable;
    final hayPrevio  = comparable > 0;
    final subiendo   = variacion >= 0;
    final adelante   = s.totalMes >= comparable;
    final mesPrevio  = mesesLargos[now.month == 1 ? 12 : now.month - 1];
    // Mismo corte que el backend: min(día de hoy, días del mes pasado).
    // DateTime(y, m, 0) = último día del mes anterior.
    final diasMesPrevio = DateTime(now.year, now.month, 0).day;
    final corte = s.diaDelMes < diasMesPrevio ? s.diaDelMes : diasMesPrevio;
    // Si el corte cubre el mes pasado entero, se compara contra el mes completo.
    final parcial = s.comparaAFecha && corte < diasMesPrevio;
    // "vs Noviembre (1–13)" cuando se compara a la misma fecha.
    final vsLabel = parcial ? 'vs $mesPrevio (1–$corte)' : 'vs $mesPrevio';

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        border: Border.all(color: AppColors.primaryLight, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Mes + variación
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '${mesesLargos[now.month].toUpperCase()} ${now.year}',
                style: AppTextStyles.eyebrow,
              ),
              const Spacer(),
              if (hayPrevio)
                _BadgeVariacion(variacion: variacion, subiendo: subiendo),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),

          // Total — tipografía limpia, sin gradiente
          Text(
            'S/ ${formatMonto(s.totalMes)}',
            style: AppTextStyles.metricHero,
          ),
          const SizedBox(height: AppSpacing.sm),

          // Sub-métricas como fila de texto sutil
          DefaultTextStyle(
            style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w500),
            child: Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                StatChip(Icons.receipt_long_rounded,
                    '${s.ventasMes} venta${s.ventasMes != 1 ? 's' : ''}'),
                StatChip(Icons.water_drop_outlined, '${s.mlMes} ml'),
                StatChip(Icons.trending_up_rounded,
                    'S/ ${s.ticketPromedioMes.toStringAsFixed(0)} prom.'),
              ],
            ),
          ),

          if (hayPrevio) ...[
            const SizedBox(height: AppSpacing.sm),
            const Divider(color: AppColors.primaryLight, height: 1),
            const SizedBox(height: AppSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(vsLabel, style: AppTextStyles.bodySmall),
                Text(
                  'S/ ${formatMonto(comparable)}  ·  ${s.ventasMesComparable} venta${s.ventasMesComparable != 1 ? 's' : ''}',
                  style: AppTextStyles.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.xs),
              child: LinearProgressIndicator(
                value: (s.totalMes / comparable).clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: AppColors.primaryPale,
                valueColor: AlwaysStoppedAnimation<Color>(
                  adelante ? AppColors.stockOk : AppColors.gold,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                // Contexto: cuánto cerró el mes pasado completo.
                Expanded(
                  child: parcial && s.totalMesPasado > 0
                      ? Text(
                          '$mesPrevio completo: S/ ${formatMonto(s.totalMesPasado)}',
                          style: AppTextStyles.micro
                              .copyWith(color: AppColors.textFaint),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : const SizedBox.shrink(),
                ),
                if (adelante) ...[
                  const Icon(Icons.check_circle_rounded,
                      size: 11, color: AppColors.stockOk),
                  const SizedBox(width: AppSpacing.xxs),
                  Text(
                    parcial ? 'Vas por delante' : 'Objetivo superado',
                    style: AppTextStyles.micro.copyWith(
                      color: AppColors.stockOk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ── Badge de variación ────────────────────────────────────────────────────────

class _BadgeVariacion extends StatelessWidget {
  const _BadgeVariacion({required this.variacion, required this.subiendo});
  final double variacion;
  final bool   subiendo;

  @override
  Widget build(BuildContext context) {
    final color = subiendo ? AppColors.success : AppColors.error;
    final signo = subiendo ? '+' : '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
      decoration: BoxDecoration(
        color:        color.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
        border:       Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            subiendo ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
            size: 11,
            color: color,
          ),
          const SizedBox(width: AppSpacing.xxs),
          Text(
            '$signo${variacion.toStringAsFixed(1)}%',
            style: AppTextStyles.caption.copyWith(
              color:      color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sección Hoy ───────────────────────────────────────────────────────────────

class _SeccionHoy extends StatelessWidget {
  const _SeccionHoy({
    required this.ventasHoy,
    required this.totalHoy,
    required this.mlHoy,
    required this.ticketProm,
    this.tappable = false,
    this.promedioDiario,
    this.variacionVsPromedio,
  });
  final int    ventasHoy;
  final double totalHoy;
  final int    mlHoy;
  final double ticketProm;
  final bool   tappable;
  final double? promedioDiario;
  final double? variacionVsPromedio;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: tappable ? AppColors.primary.withValues(alpha: 0.4) : AppColors.primaryLight,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: _ColStat(
                    label: 'Ingresos',
                    valor: 'S/ ${formatMonto(totalHoy)}',
                    sub: mlHoy > 0 ? '$mlHoy ml' : null,
                    destacado: true,
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1, color: AppColors.primaryLight),
                Expanded(
                  child: _ColStat(
                    label: 'Ventas',
                    valor: '$ventasHoy',
                    sub: 'orden${ventasHoy != 1 ? 'es' : ''}',
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1, color: AppColors.primaryLight),
                Expanded(
                  child: _ColStat(
                    label: 'Ticket prom.',
                    valor: ventasHoy > 0 ? 'S/ ${ticketProm.toStringAsFixed(0)}' : '—',
                  ),
                ),
              ],
            ),
          ),
          if (promedioDiario != null && promedioDiario! > 0) ...[
            const Divider(height: 1, color: AppColors.primaryLight),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs + AppSpacing.xxs),
              child: _VsPromedio(
                promedio:  promedioDiario!,
                // Sin ventas aún: solo la referencia, sin un "↓100%" diario.
                variacion: ventasHoy > 0 ? variacionVsPromedio : null,
              ),
            ),
          ],
          if (tappable) ...[
            const Divider(height: 1, color: AppColors.primaryLight),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.touch_app_rounded,
                      size: 11, color: AppColors.primary),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    'Toca para ver el detalle de hoy',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "↑ 35% vs prom. diario (S/ 120.00)" — hoy contra días cerrados del mes.
class _VsPromedio extends StatelessWidget {
  const _VsPromedio({required this.promedio, required this.variacion});
  final double  promedio;
  final double? variacion;

  @override
  Widget build(BuildContext context) {
    final v = variacion;
    if (v == null) {
      return Text(
        'Prom. diario del mes: S/ ${formatMonto(promedio)}',
        style: AppTextStyles.caption,
        textAlign: TextAlign.center,
      );
    }
    final subiendo = v >= 0;
    final color    = subiendo ? AppColors.success : AppColors.textMuted;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          subiendo ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
          size: 11,
          color: color,
        ),
        const SizedBox(width: AppSpacing.xxs),
        Text(
          '${v.abs().toStringAsFixed(0)}%',
          style: AppTextStyles.caption
              .copyWith(color: color, fontWeight: FontWeight.w700),
        ),
        Flexible(
          child: Text(
            '  vs prom. diario del mes (S/ ${formatMonto(promedio)})',
            style: AppTextStyles.caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _ColStat extends StatelessWidget {
  const _ColStat({
    required this.label,
    required this.valor,
    this.sub,
    this.destacado = false,
  });
  final String  label;
  final String  valor;
  final String? sub;
  final bool    destacado;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm, horizontal: AppSpacing.xs),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: AppTextStyles.priceLabel.copyWith(
              color: destacado ? AppColors.primary : AppColors.textMuted,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            valor,
            style: destacado
                ? AppTextStyles.metricValue
                    .copyWith(color: AppColors.primaryDark, height: 1.1)
                : AppTextStyles.metricValueSm,
            textAlign: TextAlign.center,
          ),
          if (sub != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              sub!,
              style: AppTextStyles.micro,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

// ── Banner de pendientes ──────────────────────────────────────────────────────

class _PendientesBanner extends StatefulWidget {
  const _PendientesBanner({
    required this.count,
    required this.onTap,
    this.porEnvio = const {},
  });
  final int              count;
  final VoidCallback     onTap;
  final Map<String, int> porEnvio;

  @override
  State<_PendientesBanner> createState() => _PendientesBannerState();
}

class _PendientesBannerState extends State<_PendientesBanner> {
  double _opacity = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _opacity = 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _opacity,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      child: _PendientesBannerContent(
        count: widget.count,
        porEnvio: widget.porEnvio,
        onTap: widget.onTap,
      ),
    );
  }
}

class _PendientesBannerContent extends StatelessWidget {
  const _PendientesBannerContent({
    required this.count,
    required this.porEnvio,
    required this.onTap,
  });
  final int              count;
  final Map<String, int> porEnvio;
  final VoidCallback     onTap;

  @override
  Widget build(BuildContext context) {
    // "2 Motorizado · 1 Shalom" — mayor primero.
    final desglose = (porEnvio.entries.where((e) => e.value > 0).toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
        .map((e) => '${e.value} ${e.key}')
        .join('  ·  ');
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        splashColor: AppColors.gold.withValues(alpha: 0.15),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: AppColors.gold.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              const Icon(Icons.pending_actions_rounded,
                  size: 18, color: AppColors.gold),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$count pedido${count != 1 ? 's' : ''} pendiente${count != 1 ? 's' : ''} de entregar',
                      style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (desglose.isNotEmpty)
                      Text(
                        desglose,
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.goldDark,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  size: 16, color: AppColors.gold),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Etiqueta de sección ───────────────────────────────────────────────────────

class _SeccionLabel extends StatelessWidget {
  const _SeccionLabel(this.label, {this.icono});
  final String   label;
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    const style = AppTextStyles.sectionLabel;
    if (icono == null) return Text(label, style: style);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icono, size: 13, color: AppColors.textMuted),
        const SizedBox(width: AppSpacing.xs),
        Text(label, style: style),
      ],
    );
  }
}

// ── Error discreto de una sección ─────────────────────────────────────────────

class _SeccionError extends StatelessWidget {
  const _SeccionError({required this.mensaje, required this.onRetry});
  final String       mensaje;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded,
              size: 16, color: AppColors.textFaint),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(mensaje, style: AppTextStyles.bodySmall)),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primaryDark,
              textStyle: AppTextStyles.caption
                  .copyWith(fontWeight: FontWeight.w600),
            ),
            child: const Text('Reintentar'),
          ),
        ],
      ),
    );
  }
}

// ── Helpers ───────────────────────────────────────────────────────────────────

String _diaLabel(DateTime d) =>
    '${diasCortos[d.weekday]} ${d.day} ${mesesLargos[d.month].toLowerCase()}';

// ── Mini semanal card ─────────────────────────────────────────────────────────

class _MiniSemanalCard extends ConsumerWidget {
  const _MiniSemanalCard({required this.semana});
  final SemanaStat semana;

  static const _dias = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s      = semana;
    final maxBar = s.porDia.fold(0.0, (m, d) => d.total > m ? d.total : m);
    // Fecha de los datos, no del reloj (ver SemanaStat.hoy).
    final hoy    = s.hoy;
    final subiendo = s.variacionSemana >= 0;
    final mejorIdx = s.mejorDiaIdx;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Totales fila
          Row(
            children: [
              Text(
                'S/ ${formatMonto(s.total)}',
                style: AppTextStyles.metricValue,
              ),
              const SizedBox(width: AppSpacing.sm),
              if (s.totalSemanaAnterior > 0)
                _BadgeVariacion(variacion: s.variacionSemana, subiendo: subiendo),
              const Spacer(),
              Text(
                '${s.numOrdenes} venta${s.numOrdenes != 1 ? 's' : ''}  ·  ${s.totalMl} ml',
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          // Mini barras por día — tapeables si tienen ventas
          SizedBox(
            height: 68,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: s.porDia.asMap().entries.map((e) {
                final idx       = e.key;
                final dia       = e.value;
                final esHoy     = dia.fecha.year == hoy.year &&
                    dia.fecha.month == hoy.month &&
                    dia.fecha.day == hoy.day;
                // Días que aún no llegan: barra fantasma, distinta de "sin ventas".
                final esFuturo  = dia.fecha.isAfter(hoy);
                final esMejor   = idx == mejorIdx;
                final tieneVentas = dia.total > 0;
                final barPct    = maxBar > 0 ? (dia.total / maxBar).clamp(0.0, 1.0) : 0.0;
                final Color barColor;
                if (esFuturo) {
                  barColor = Colors.transparent;
                } else if (!tieneVentas) {
                  barColor = AppColors.primaryLight;
                } else if (esMejor) {
                  // Gana a "hoy": la leyenda promete dorado = mejor día; hoy
                  // ya se distingue por el color de su etiqueta.
                  barColor = AppColors.gold;
                } else if (esHoy) {
                  barColor = AppColors.primary;
                } else {
                  barColor = AppColors.primaryDark.withValues(alpha: 0.5);
                }
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: idx < 6 ? 3 : 0),
                    child: GestureDetector(
                      onTap: tieneVentas
                          ? () => showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: AppColors.surface,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(AppSpacing.radiusLg),
                                ),
                              ),
                              builder: (_) => _VentasDiaSheet(fecha: dia.fecha),
                            )
                          : null,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          // Monto sobre el mejor día de la semana.
                          if (esMejor)
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'S/${dia.total.toStringAsFixed(0)}',
                                style: AppTextStyles.micro.copyWith(
                                  color: AppColors.goldDark,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          if (esMejor) const SizedBox(height: AppSpacing.xxs),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOut,
                            height: esFuturo ? 6 : 32 * barPct + 4,
                            decoration: BoxDecoration(
                              color: barColor,
                              border: esFuturo
                                  ? Border.all(color: AppColors.primaryLight)
                                  : null,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(3),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            _dias[idx],
                            style: AppTextStyles.micro.copyWith(
                              fontWeight: FontWeight.w700,
                              color: esHoy
                                  ? AppColors.primary
                                  : esFuturo
                                      ? AppColors.textFaint
                                      : AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            mejorIdx != null
                ? 'Dorado = mejor día · toca un día con ventas para ver el detalle'
                : 'Toca un día con ventas para ver el detalle',
            style: AppTextStyles.caption.copyWith(color: AppColors.textFaint),
          ),
        ],
      ),
    );
  }
}

// ── Detalle de ventas de un día ───────────────────────────────────────────────

class _VentasDiaSheet extends ConsumerWidget {
  const _VentasDiaSheet({required this.fecha});
  final DateTime fecha;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ventasAsync      = ref.watch(
        ventasDelDiaProvider(DateTime(fecha.year, fecha.month, fecha.day)));
    final perfumesMapAsync = ref.watch(perfumesMapProvider);
    final diaLabel =
        '${diasCortos[fecha.weekday]} ${fecha.day} ${mesesCortos[fecha.month]}';

    // Alto máximo + lista con scroll: un día con muchas ventas desbordaba
    // la pantalla (franjas amarillas, últimas filas inaccesibles).
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      child: Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg, AppSpacing.lg, AppSpacing.lg,
        AppSpacing.lg + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.calendar_today_rounded,
                size: 15, color: AppColors.primary),
            const SizedBox(width: AppSpacing.sm),
            Text(
              'Ventas del $diaLabel',
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
            ),
          ]),
          const SizedBox(height: AppSpacing.md),
          Flexible(
            child: ventasAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, __) => const Text('Error al cargar ventas'),
            data: (delDia) {
              final perfumesMap = perfumesMapAsync.value ?? {};

              if (delDia.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Center(child: Text('Sin ventas este día')),
                );
              }

              final totalDia = delDia.fold(0.0, (s, v) => s + (v.precioCobrado ?? 0));
              final ordenes  = delDia.map((v) => v.idCompra).toSet().length;

              return ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.primaryPale,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '$ordenes orden${ordenes != 1 ? 'es' : ''}  ·  ${delDia.length} item${delDia.length != 1 ? 's' : ''}',
                          style: AppTextStyles.bodySmall
                              .copyWith(color: AppColors.textMuted),
                        ),
                        Text(
                          'S/ ${formatMonto(totalDia)}',
                          style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ...delDia.map((v) {
                    final rawId = v.idPerfume ?? '';
                    final nombre = perfumesMap[normalizeId(rawId)]?.nombre ??
                        'Perfume #${rawId.isEmpty ? '?' : rawId}';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Row(children: [
                        const Icon(Icons.local_florist_outlined,
                            size: 12, color: AppColors.primary),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            nombre,
                            style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          '${v.mlVendido ?? 0}ml',
                          style: AppTextStyles.bodySmall
                              .copyWith(color: AppColors.textMuted),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          'S/ ${formatMonto(v.precioCobrado ?? 0)}',
                          style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.w700),
                        ),
                      ]),
                    );
                  }),
                ],
              );
            },
            ),
          ),
        ],
      ),
      ),
    );
  }
}

// ── Top perfumes del mes ──────────────────────────────────────────────────────

class _TopPerfumesCard extends StatelessWidget {
  const _TopPerfumesCard({
    required this.perfumes,
    required this.totalMes,
    this.completos = false,
  });
  final List<TopPerfume> perfumes;
  // Base del % de participación de cada perfume.
  final double totalMes;
  // Completos muestran frascos vendidos en vez de ml.
  final bool completos;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: Column(
        children: perfumes.asMap().entries.map((e) {
          final pos    = e.key + 1;
          final p      = e.value;
          final esTop1 = pos == 1;
          final pct    = totalMes > 0
              ? (p.totalSoles / totalMes).clamp(0.0, 1.0)
              : 0.0;
          final navegable = p.idPerfume.isNotEmpty;
          return Padding(
            padding: EdgeInsets.only(
                bottom: pos < perfumes.length ? AppSpacing.xs : 0),
            child: Material(
              color: esTop1
                  ? AppColors.gold.withValues(alpha: 0.08)
                  : Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                side: esTop1
                    ? BorderSide(color: AppColors.gold.withValues(alpha: 0.3))
                    : BorderSide.none,
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                onTap: navegable
                    ? () => context.push('/catalogo/${p.idPerfume}')
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                  child: Row(
                    children: [
                      _PosBadge(pos: pos),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.nombre,
                              style: AppTextStyles.bodySmall.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (p.marca.isNotEmpty)
                              Text(
                                p.marca.toUpperCase(),
                                style: AppTextStyles.marca.copyWith(
                                  color: esTop1
                                      ? AppColors.goldDark
                                      : AppColors.primary,
                                ),
                              ),
                            const SizedBox(height: AppSpacing.xs),
                            // Participación en los ingresos del mes.
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius:
                                        BorderRadius.circular(AppSpacing.xs),
                                    child: LinearProgressIndicator(
                                      value: pct,
                                      minHeight: 4,
                                      backgroundColor: AppColors.primaryPale,
                                      valueColor:
                                          AlwaysStoppedAnimation<Color>(
                                        esTop1
                                            ? AppColors.gold
                                            : AppColors.primary,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Text(
                                  '${(pct * 100).toStringAsFixed(0)}% del mes',
                                  style: AppTextStyles.micro,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            completos
                                ? '${p.cantidad} frasco${p.cantidad != 1 ? 's' : ''}'
                                : '${p.totalMl} ml',
                            style: AppTextStyles.bodySmall
                                .copyWith(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'S/ ${formatMonto(p.totalSoles)}',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      if (navegable)
                        const Icon(Icons.chevron_right_rounded,
                            size: 16, color: AppColors.textFaint),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _PosBadge extends StatelessWidget {
  const _PosBadge({required this.pos});
  final int pos;

  @override
  Widget build(BuildContext context) {
    final esTop1 = pos == 1;
    return Container(
      width: esTop1 ? 26 : 22,
      height: esTop1 ? 26 : 22,
      decoration: BoxDecoration(
        color: esTop1
            ? AppColors.gold.withValues(alpha: 0.25)
            : AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      ),
      child: Center(
        child: esTop1
            ? const Icon(Icons.emoji_events_rounded,
                size: 14, color: AppColors.gold)
            : Text(
                '$pos',
                style: AppTextStyles.caption.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryDark,
                ),
              ),
      ),
    );
  }
}

// ── Detalle de tamaños en bottom sheet ───────────────────────────────────────

class _TamaniosDetalle extends StatelessWidget {
  const _TamaniosDetalle({required this.tamanios});
  final List<TamanioStat> tamanios;

  @override
  Widget build(BuildContext context) {
    final total = tamanios.fold(0, (s, t) => s + t.cantidad);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.water_drop_outlined,
                size: 16, color: AppColors.primary),
            const SizedBox(width: AppSpacing.sm),
            Text('Ventas por tamaño — este mes',
                style: AppTextStyles.body
                    .copyWith(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: AppSpacing.md),
          ...tamanios.map((t) {
            final pct = total > 0 ? t.cantidad / total : 0.0;
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.water_drop_outlined,
                            size: 13, color: AppColors.primary),
                        const SizedBox(width: AppSpacing.xs),
                        Text('${t.ml} ml',
                            style: AppTextStyles.body.copyWith(
                                fontWeight: FontWeight.w700)),
                      ]),
                      Text(
                        '${t.cantidad} ventas  ·  S/ ${formatMonto(t.total)}',
                        style: AppTextStyles.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
                    child: SizedBox(
                      height: 8,
                      child: Stack(children: [
                        Container(color: AppColors.primaryPale),
                        FractionallySizedBox(
                          widthFactor: pct,
                          child: Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(colors: [
                                AppColors.primary,
                                AppColors.primaryDark,
                              ]),
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${(pct * 100).toStringAsFixed(1)}%',
                      style: AppTextStyles.micro
                          .copyWith(color: AppColors.primary),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

// ── Tamaños chips compactos ───────────────────────────────────────────────────

class _TamaniosChips extends StatelessWidget {
  const _TamaniosChips({required this.tamanios});
  final List<TamanioStat> tamanios;

  @override
  Widget build(BuildContext context) {
    final total = tamanios.fold(0, (s, t) => s + t.cantidad);
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: tamanios.map((t) {
        final pct = total > 0 ? (t.cantidad / total * 100) : 0.0;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
          decoration: BoxDecoration(
            color: AppColors.primaryPale,
            borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
            border: Border.all(color: AppColors.primaryLight),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.water_drop_outlined, size: 11, color: AppColors.primary),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '${t.ml}ml',
                style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryDark,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '${t.cantidad} · ${pct.toStringAsFixed(0)}%',
                style: AppTextStyles.micro,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '· S/ ${formatMonto(t.total)}',
                style: AppTextStyles.micro.copyWith(
                  color: AppColors.primaryDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

// ── Skeleton de carga ─────────────────────────────────────────────────────────

class _ResumenSkeleton extends StatelessWidget {
  const _ResumenSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: AppColors.primaryLight,
      highlightColor: AppColors.surface,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        physics: const NeverScrollableScrollPhysics(),
        children: [
          // Hoy
          skeletonBox(width: 90, height: 11),
          const SizedBox(height: AppSpacing.sm),
          skeletonBox(height: 76, radius: AppSpacing.radiusMd),
          const SizedBox(height: AppSpacing.sm),
          // Este mes (hero)
          skeletonBox(height: 148, radius: AppSpacing.radiusLg),
          const SizedBox(height: AppSpacing.sm),
          // Esta semana
          skeletonBox(width: 90, height: 11),
          const SizedBox(height: AppSpacing.sm),
          skeletonBox(height: 108, radius: AppSpacing.radiusMd),
          const SizedBox(height: AppSpacing.sm),
          // Más vendidos del mes
          skeletonBox(width: 140, height: 11),
          const SizedBox(height: AppSpacing.sm),
          skeletonBox(height: 140, radius: AppSpacing.radiusMd),
        ],
      ),
    );
  }
}
