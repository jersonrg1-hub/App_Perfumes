part of '../historico_tab.dart';

// ── Top perfumes ──────────────────────────────────────────────────────────────

enum _TopTipo { decants, completos, todos }

class _TopPerfumesSection extends StatefulWidget {
  const _TopPerfumesSection({
    required this.decants,
    required this.completos,
    required this.todos,
  });
  final List<TopPerfume> decants;
  final List<TopPerfume> completos;
  final List<TopPerfume> todos;

  @override
  State<_TopPerfumesSection> createState() => _TopPerfumesSectionState();
}

class _TopPerfumesSectionState extends State<_TopPerfumesSection> {
  final _buscarCtrl = TextEditingController();
  String   _query = '';
  _TopTipo _tipo  = _TopTipo.decants;
  TopOrden _orden = TopOrden.volumen;

  @override
  void dispose() {
    _buscarCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final esCompletos = _tipo == _TopTipo.completos;
    final base = switch (_tipo) {
      _TopTipo.decants   => widget.decants,
      _TopTipo.completos => widget.completos,
      _TopTipo.todos     => widget.todos,
    };
    final ordenados = ordenarTop(base, _orden, completos: esCompletos);

    final q = _query.trim().toLowerCase();
    final filtrados = q.isEmpty
        ? ordenados
        : ordenados
            .where((p) =>
                p.nombre.toLowerCase().contains(q) ||
                p.marca.toLowerCase().contains(q))
            .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            const Icon(Icons.emoji_events_rounded,
                size: 16, color: AppColors.textPrimary),
            const SizedBox(width: AppSpacing.xs + AppSpacing.xxs),
            Expanded(
              child: Text('Perfumes más vendidos',
                  style: _tituloSeccion),
            ),
            SegmentedButton<TopOrden>(
              segments: [
                ButtonSegment(
                  value: TopOrden.volumen,
                  label: Text(esCompletos ? 'frascos' : 'ml'),
                ),
                const ButtonSegment(value: TopOrden.soles, label: Text('S/')),
              ],
              selected: {_orden},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _orden = s.first),
              style: _segmentStyle(),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        SegmentedButton<_TopTipo>(
          segments: const [
            ButtonSegment(value: _TopTipo.decants,   label: Text('Decants')),
            ButtonSegment(value: _TopTipo.completos, label: Text('Completos')),
            ButtonSegment(value: _TopTipo.todos,     label: Text('Todos')),
          ],
          selected: {_tipo},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _tipo = s.first),
          style: _segmentStyle(),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (base.isNotEmpty) ...[
          TextField(
            controller: _buscarCtrl,
            onChanged: (v) => setState(() => _query = v),
            style: AppTextStyles.bodySmall,
            decoration: InputDecoration(
              hintText: 'Buscar perfume o marca...',
              hintStyle: AppTextStyles.bodySmall
                  .copyWith(color: AppColors.textMuted),
              isDense: true,
              filled: true,
              fillColor: AppColors.background,
              prefixIcon: const Icon(Icons.search_rounded,
                  size: 18, color: AppColors.textMuted),
              suffixIcon: q.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded,
                          size: 16, color: AppColors.textMuted),
                      onPressed: () => setState(() {
                        _buscarCtrl.clear();
                        _query = '';
                      }),
                    ),
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                borderSide: const BorderSide(color: AppColors.primaryLight),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                borderSide: const BorderSide(color: AppColors.primaryLight),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                borderSide: const BorderSide(color: AppColors.primary),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (base.isEmpty)
          const _SinDatosPeriodo()
        else if (filtrados.isEmpty)
          _SinDatosPeriodo('Sin resultados para "$q"')
        else
          _ExpandableRankedList<TopPerfume>(
            // Nueva lista (tipo/orden) → vuelve a la primera página.
            key: ValueKey('$_tipo-$_orden'),
            items: filtrados,
            paso: 5,
            itemBuilder: (pos, item) =>
                _TopPerfumeRow(pos: pos, item: item, completo: esCompletos),
          ),
      ],
    );
  }
}

class _TopPerfumeRow extends StatelessWidget {
  const _TopPerfumeRow({required this.pos, required this.item, this.completo = false});
  final int        pos;
  final TopPerfume item;
  // Completos muestran frascos vendidos en vez de ml.
  final bool       completo;

  @override
  Widget build(BuildContext context) {
    // Navegable solo si sigue en el catálogo (idPerfume vacío si no).
    final navegable = item.idPerfume.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          side: const BorderSide(color: AppColors.primaryLight),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: navegable
              ? () => context.push('/catalogo/${item.idPerfume}')
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            child: Row(
        children: [
          _RankBadge(pos: pos),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.nombre,
                    style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                if (item.marca.isNotEmpty)
                  Text(item.marca, style: AppTextStyles.bodySmall),
              ],
            ),
          ),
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
                    completo
                        ? '${item.cantidad} frasco${item.cantidad != 1 ? 's' : ''}'
                        : '${item.totalMl}ml',
                    style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary)),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text('S/ ${item.totalSoles.toStringAsFixed(2)}',
                  style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDark)),
            ],
          ),
          if (navegable) ...[
            const SizedBox(width: AppSpacing.xs),
            const Icon(Icons.chevron_right_rounded,
                size: 16, color: AppColors.textFaint),
          ],
        ],
            ),
          ),
        ),
      ),
    );
  }
}
