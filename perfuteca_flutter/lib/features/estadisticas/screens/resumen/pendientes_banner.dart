part of '../resumen_tab.dart';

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
