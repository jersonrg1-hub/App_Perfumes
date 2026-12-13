part of '../resumen_tab.dart';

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
