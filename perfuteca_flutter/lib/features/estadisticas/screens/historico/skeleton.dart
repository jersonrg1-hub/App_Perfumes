part of '../historico_tab.dart';

// ── Skeleton de carga ─────────────────────────────────────────────────────────

class _HistoricoSkeleton extends StatelessWidget {
  const _HistoricoSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: AppColors.primaryLight,
      highlightColor: AppColors.surface,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        physics: const NeverScrollableScrollPhysics(),
        children: [
          skeletonBox(height: 130, radius: AppSpacing.radiusLg),
          const SizedBox(height: AppSpacing.sm),
          Row(children: [
            Expanded(child: skeletonBox(height: 72, radius: AppSpacing.radiusMd)),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: skeletonBox(height: 72, radius: AppSpacing.radiusMd)),
          ]),
          const SizedBox(height: AppSpacing.lg),
          skeletonBox(width: 140, height: 14),
          const SizedBox(height: AppSpacing.sm),
          skeletonBox(height: 60, radius: AppSpacing.radiusMd),
          const SizedBox(height: AppSpacing.xs),
          skeletonBox(height: 60, radius: AppSpacing.radiusMd),
          const SizedBox(height: AppSpacing.xs),
          skeletonBox(height: 60, radius: AppSpacing.radiusMd),
          const SizedBox(height: AppSpacing.xs),
          skeletonBox(height: 60, radius: AppSpacing.radiusMd),
        ],
      ),
    );
  }
}
