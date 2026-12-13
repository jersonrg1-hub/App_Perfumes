part of '../resumen_tab.dart';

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
