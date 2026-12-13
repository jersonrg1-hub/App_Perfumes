part of '../resumen_tab.dart';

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
