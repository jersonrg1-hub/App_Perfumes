part of '../resumen_tab.dart';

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
