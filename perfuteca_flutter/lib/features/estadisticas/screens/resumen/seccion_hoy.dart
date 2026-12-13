part of '../resumen_tab.dart';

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
