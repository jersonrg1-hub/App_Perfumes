part of '../historico_tab.dart';

// ── Detalle por período (chips + desglose + top perfumes + distritos) ─────────

class _DetallePeriodoSection extends ConsumerStatefulWidget {
  const _DetallePeriodoSection();

  @override
  ConsumerState<_DetallePeriodoSection> createState() =>
      _DetallePeriodoSectionState();
}

class _DetallePeriodoSectionState
    extends ConsumerState<_DetallePeriodoSection>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  // 'todo' | 'mes' | 'YYYY-MM'
  String _filtro = 'todo';
  // Al cambiar de chip la family arranca en loading un instante: se sigue
  // mostrando el último detalle en vez de parpadear el skeleton.
  HistoricoPeriodo? _ultimo;

  String _labelMes(String key) {
    try {
      final p = key.split('-');
      return '${mesesCortos[int.parse(p[1])]} ${p[0]}';
    } catch (_) {
      return key;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final mesActual = claveMes(nowPeru());
    final periodo   = _filtro == 'mes' ? mesActual : _filtro;
    final meses = (ref.watch(mesesDisponiblesProvider).valueOrNull ?? const <String>[])
        .where((c) => c != mesActual)
        .toList()
        .reversed
        .toList();

    final async = ref.watch(historicoPeriodoProvider(periodo));
    if (async.hasValue) _ultimo = async.value;
    final detalle = async.valueOrNull ?? _ultimo;

    final Widget contenido;
    if (async.hasError && !async.isLoading) {
      contenido = _DetalleError(
        onRetry: () => ref.invalidate(historicoBackendProvider),
      );
    } else if (detalle == null) {
      contenido = skeletonBox(height: 200, radius: AppSpacing.radiusMd);
    } else {
      contenido = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DesgloseView(
            tamanios: detalle.desgloseTamanio,
            envios:   detalle.desgloseEnvio,
          ),
          _TopPerfumesSection(
            decants:   detalle.topDecants,
            completos: detalle.topCompletos,
            todos:     detalle.topTodos,
          ),
          _RankingDistritosSection(distritos: detalle.distritos),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(color: AppColors.primaryLight),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            const Icon(Icons.filter_list_rounded,
                size: 16, color: AppColors.textPrimary),
            const SizedBox(width: AppSpacing.xs + AppSpacing.xxs),
            Text('Detalle por período',
                style: _tituloSeccion),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _FiltroChip(
                label:    'Todo el tiempo',
                selected: _filtro == 'todo',
                onTap:    () => setState(() => _filtro = 'todo'),
              ),
              const SizedBox(width: AppSpacing.xs),
              _FiltroChip(
                label:    'Este mes',
                selected: _filtro == 'mes',
                onTap:    () => setState(() => _filtro = 'mes'),
              ),
              ...meses.map((m) => Padding(
                    padding: const EdgeInsets.only(left: AppSpacing.xs),
                    child: _FiltroChip(
                      label:    _labelMes(m),
                      selected: _filtro == m,
                      onTap:    () => setState(() => _filtro = m),
                    ),
                  )),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        contenido,
      ],
    );
  }
}

class _DetalleError extends StatelessWidget {
  const _DetalleError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.errorSurface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            const Icon(Icons.wifi_off_rounded, size: 18, color: AppColors.error),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                'No se pudo cargar el detalle del período',
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.error,
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Reintentar'),
            ),
          ],
        ),
      );
}

class _SinDatosPeriodo extends StatelessWidget {
  const _SinDatosPeriodo([this.texto = 'Sin ventas en este período']);
  final String texto;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Text(
            texto,
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
          ),
        ),
      );
}

ButtonStyle _segmentStyle() => SegmentedButton.styleFrom(
      backgroundColor:         AppColors.background,
      foregroundColor:         AppColors.textMuted,
      selectedForegroundColor: AppColors.primaryDark,
      selectedBackgroundColor: AppColors.primaryPale,
      side: const BorderSide(color: AppColors.primaryLight),
      textStyle: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600),
      visualDensity: VisualDensity.compact,
    );

// ── Desglose por tamaño / tipo de envío ───────────────────────────────────────

class _DesgloseView extends StatefulWidget {
  const _DesgloseView({required this.tamanios, required this.envios});
  final List<DesgloseItem> tamanios;
  final List<DesgloseItem> envios;

  @override
  State<_DesgloseView> createState() => _DesgloseViewState();
}

class _DesgloseViewState extends State<_DesgloseView> {
  bool _porEnvio = false;

  @override
  Widget build(BuildContext context) {
    final items      = _porEnvio ? widget.envios : widget.tamanios;
    final totalCount = items.fold(0, (s, t) => s + t.cantidad);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              _porEnvio ? Icons.local_shipping_outlined : Icons.water_drop_outlined,
              size: 16, color: AppColors.textPrimary,
            ),
            const SizedBox(width: AppSpacing.xs + AppSpacing.xxs),
            Text('Ventas por ${_porEnvio ? 'tipo de envío' : 'tamaño'}',
                style: _tituloSeccion),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: false,
              icon: Icon(Icons.water_drop_outlined, size: 14),
              label: Text('Tamaño'),
            ),
            ButtonSegment(
              value: true,
              icon: Icon(Icons.local_shipping_outlined, size: 14),
              label: Text('Envío'),
            ),
          ],
          selected: {_porEnvio},
          onSelectionChanged: (s) => setState(() => _porEnvio = s.first),
          style: _segmentStyle(),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (items.isEmpty)
          const _SinDatosPeriodo()
        else
          ...items.map((it) {
            final pct = totalCount > 0 ? it.cantidad / totalCount : 0.0;
            return Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.sm),
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color:        AppColors.surface,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border:       Border.all(color: AppColors.primaryLight),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        it.label,
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                          color:      AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '${it.cantidad} venta${it.cantidad != 1 ? 's' : ''}'
                        ' — S/ ${it.total.toStringAsFixed(2)}',
                        style: AppTextStyles.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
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
                  const SizedBox(height: AppSpacing.xs),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${(pct * 100).toStringAsFixed(1)}% del total',
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.primary),
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

class _FiltroChip extends StatelessWidget {
  const _FiltroChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String       label;
  final bool         selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs + AppSpacing.xxs),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.primaryLight,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontWeight: FontWeight.w600,
            color: selected ? AppColors.background : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
