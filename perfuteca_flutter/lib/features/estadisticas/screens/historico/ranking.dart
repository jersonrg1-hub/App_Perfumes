part of '../historico_tab.dart';

// ── Widgets auxiliares ────────────────────────────────────────────────────────

class _MiniCard extends StatelessWidget {
  const _MiniCard({
    required this.icono,
    required this.titulo,
    required this.valor,
  });
  final IconData icono;
  final String   titulo;
  final String   valor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color:        AppColors.surface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border:       Border.all(color: AppColors.primaryLight),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icono, size: 14, color: AppColors.primary),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    titulo,
                    style: AppTextStyles.bodySmall
                        .copyWith(color: AppColors.textMuted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              valor,
              style: AppTextStyles.price.copyWith(color: AppColors.primaryDark),
            ),
          ],
        ),
      );
}

// ── Ranking de distritos ──────────────────────────────────────────────────────

class _RankingDistritosSection extends StatelessWidget {
  const _RankingDistritosSection({required this.distritos});
  final List<DistritoStat> distritos;

  @override
  Widget build(BuildContext context) {
    final list = distritos;
    final maxPedidos = list.isEmpty ? 0 : list.first.pedidos;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.lg),
        const Divider(color: AppColors.primaryLight),
        const SizedBox(height: AppSpacing.sm),
        Row(children: [
          const Icon(Icons.location_on_rounded,
              size: 16, color: AppColors.textPrimary),
          const SizedBox(width: AppSpacing.xs + AppSpacing.xxs),
          Text('Ranking por distrito',
              style: _tituloSeccion),
          const SizedBox(width: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
            decoration: BoxDecoration(
              color: AppColors.primaryPale,
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
            ),
            child: Text('${list.length}',
                style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDark)),
          ),
        ]),
        const SizedBox(height: AppSpacing.sm),
        if (list.isEmpty)
          const _SinDatosPeriodo()
        else
          _ExpandableRankedList<DistritoStat>(
            items: list,
            paso: 8,
            itemBuilder: (pos, stat) =>
                _DistritoRow(pos: pos, stat: stat, maxPedidos: maxPedidos),
          ),
      ],
    );
  }
}

class _DistritoRow extends StatelessWidget {
  const _DistritoRow({
    required this.pos,
    required this.stat,
    required this.maxPedidos,
  });
  final int          pos;
  final DistritoStat stat;
  final int          maxPedidos;

  @override
  Widget build(BuildContext context) {
    final barPct = maxPedidos > 0 ? (stat.pedidos / maxPedidos).clamp(0.0, 1.0) : 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: Row(
        children: [
          _RankBadge(pos: pos),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(stat.nombre,
                    style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: AppSpacing.xs),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
                  child: SizedBox(
                    height: 5,
                    child: Stack(children: [
                      Container(color: AppColors.primaryPale),
                      FractionallySizedBox(
                        widthFactor: barPct,
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [AppColors.primary, AppColors.primaryDark],
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
                decoration: BoxDecoration(
                  color: AppColors.primaryPale,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  border: Border.all(color: AppColors.primaryLight),
                ),
                child: Text(
                    '${stat.pedidos} pedido${stat.pedidos != 1 ? 's' : ''}',
                    style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary)),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text('S/ ${stat.totalSoles.toStringAsFixed(2)}',
                  style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDark)),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Badge de ranking compartido (posición 1/2/otro) ───────────────────────────

class _RankBadge extends StatelessWidget {
  const _RankBadge({required this.pos});
  final int pos;

  static const double size = 26;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    if (pos == 1) {
      bg = AppColors.primary;
      fg = AppColors.surface;
    } else if (pos == 2) {
      bg = AppColors.textMuted;
      fg = AppColors.surface;
    } else {
      bg = AppColors.primaryPale;
      fg = AppColors.textMuted;
    }

    return Container(
      width: size, height: size,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Text('$pos',
          style: AppTextStyles.caption.copyWith(color: fg, fontWeight: FontWeight.w700)),
    );
  }
}

// ── Lista con paginación "ver más/ver menos" compartida ───────────────────────

class _ExpandableRankedList<T> extends StatefulWidget {
  const _ExpandableRankedList({
    super.key,
    required this.items,
    required this.itemBuilder,
    this.paso = 5,
  });
  final List<T>                    items;
  final Widget Function(int pos, T item) itemBuilder;
  final int                        paso;

  @override
  State<_ExpandableRankedList<T>> createState() =>
      _ExpandableRankedListState<T>();
}

class _ExpandableRankedListState<T> extends State<_ExpandableRankedList<T>> {
  late int _visible = widget.paso;

  @override
  Widget build(BuildContext context) {
    final mostrados = widget.items.take(_visible).toList();
    final quedan    = widget.items.length - _visible;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...mostrados.asMap().entries.map((e) {
          final item = widget.itemBuilder(e.key + 1, e.value);
          final esNuevo = e.key >= _visible - widget.paso;
          return esNuevo
              ? FadeSlideListItem(index: e.key - (_visible - widget.paso), child: item)
              : item;
        }),
        if (quedan > 0)
          Center(
            child: TextButton.icon(
              onPressed: () => setState(() => _visible += widget.paso),
              icon: const Icon(Icons.expand_more_rounded, size: 16),
              label: Text(
                'Ver ${quedan > widget.paso ? widget.paso : quedan} más'
                '${quedan > widget.paso ? ' ($quedan restantes)' : ''}',
              ),
              style: TextButton.styleFrom(foregroundColor: AppColors.primary),
            ),
          ),
        if (_visible > widget.paso)
          Center(
            child: TextButton.icon(
              onPressed: () => setState(() => _visible = widget.paso),
              icon: const Icon(Icons.expand_less_rounded, size: 16),
              label: const Text('Ver menos'),
              style: TextButton.styleFrom(foregroundColor: AppColors.textMuted),
            ),
          ),
      ],
    );
  }
}

// ── Helpers ───────────────────────────────────────────────────────────────────
