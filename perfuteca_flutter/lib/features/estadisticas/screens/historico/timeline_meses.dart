part of '../historico_tab.dart';

// ── Timeline de meses ─────────────────────────────────────────────────────────

class _TimelineMeses extends StatefulWidget {
  const _TimelineMeses({
    required this.meses,
    required this.mejorMes,
  });
  final List<MesStatHistorico> meses;
  final String?                mejorMes;

  @override
  State<_TimelineMeses> createState() => _TimelineMesesState();
}

// KeepAlive (aquí y en Comparar/Detalle): el ListView padre destruye hijos
// fuera de pantalla y se perdería la selección al volver a scrollear.
class _TimelineMesesState extends State<_TimelineMeses>
    with AutomaticKeepAliveClientMixin {
  final _expanded = <String>{};

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final maxTotal = widget.meses.fold(0.0, (m, e) => e.total > m ? e.total : m);
    final hoy       = nowPeru();
    final mesActual = claveMes(hoy);
    final totalPorClave = {for (final m in widget.meses) m.clave: m.total};

    return Column(
      children: widget.meses.reversed.map((m) {
        final esMejor  = m.clave == widget.mejorMes;
        final barPct   = maxTotal > 0 ? (m.total / maxTotal).clamp(0.0, 1.0) : 0.0;
        final isOpen   = _expanded.contains(m.clave);
        final hasTop   = m.topDecants.isNotEmpty || m.topCompletos.isNotEmpty;
        final enCurso  = m.clave == mesActual;
        final totalAnt = totalPorClave[mesAnteriorClave(m.clave)];
        final pct      = enCurso || totalAnt == null
            ? null
            : variacionPct(m.total, totalAnt);
        final proyeccion = enCurso ? proyeccionMes(m.total, hoy) : null;

        return Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
          decoration: BoxDecoration(
            color: esMejor ? AppColors.trophyBg : AppColors.surface,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(
              color: esMejor ? AppColors.trophy : AppColors.primaryLight,
              width: esMejor ? 1.5 : 1,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd - 1),
            child: InkWell(
              onTap: hasTop
                  ? () => setState(() {
                        if (isOpen) { _expanded.remove(m.clave); }
                        else { _expanded.add(m.clave); }
                      })
                  : null,
              splashColor: AppColors.primaryLight,
              highlightColor: AppColors.primaryPale.withValues(alpha: 0.5),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md, vertical: AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 60,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m.label,
                                style: AppTextStyles.chipLabel.copyWith(
                                  letterSpacing: 0,
                                  color: esMejor ? AppColors.trophyDark : AppColors.textPrimary,
                                ),
                              ),
                              if (esMejor)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.emoji_events_rounded, size: 9, color: AppColors.trophyDark),
                                    const SizedBox(width: AppSpacing.xxs),
                                    Text('mejor', style: AppTextStyles.micro.copyWith(color: AppColors.trophyDark, fontWeight: FontWeight.w700)),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
                            child: SizedBox(
                              height: 8,
                              child: Stack(
                                children: [
                                  Container(color: esMejor ? AppColors.trophyBarBg : AppColors.primaryPale),
                                  FractionallySizedBox(
                                    widthFactor: barPct,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: esMejor
                                              ? [AppColors.trophy, AppColors.trophyLight]
                                              : [AppColors.primary, AppColors.primaryDark],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          'S/ ${formatMonto(m.total)}',
                          style: AppTextStyles.bodySmall.copyWith(
                            fontWeight: FontWeight.w700,
                            color: esMejor ? AppColors.trophyDark : AppColors.primaryDark,
                          ),
                        ),
                        if (hasTop) ...[
                          const SizedBox(width: AppSpacing.xs),
                          Icon(
                            isOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                            size: 16,
                            color: AppColors.textMuted,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      children: [
                        if (enCurso)
                          const _EnCursoBadge()
                        else if (pct != null)
                          _VariacionBadge(pct: pct),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            '${m.numOrdenes} venta${m.numOrdenes != 1 ? 's' : ''}'
                            '  ·  ${m.totalMl} ml'
                            '  ·  ticket S/ ${m.ticketPromedio.toStringAsFixed(2)}',
                            style: AppTextStyles.caption,
                            textAlign: TextAlign.end,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (proyeccion != null) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          '≈ S/ ${formatMonto(proyeccion)} a fin de mes',
                          style: AppTextStyles.caption
                              .copyWith(fontStyle: FontStyle.italic),
                        ),
                      ),
                    ],
                    if (hasTop)
                      AnimatedCrossFade(
                        duration: const Duration(milliseconds: 200),
                        sizeCurve: Curves.easeOut,
                        crossFadeState: isOpen
                            ? CrossFadeState.showSecond
                            : CrossFadeState.showFirst,
                        firstChild: const SizedBox(width: double.infinity),
                        secondChild: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: AppSpacing.sm),
                            const Divider(color: AppColors.primaryLight, height: 1),
                            const SizedBox(height: AppSpacing.sm),
                            if (m.topDecants.isNotEmpty) ...[
                              const _TopMesSubtitulo('Decants'),
                              ...m.topDecants.take(10).toList().asMap().entries.map((e) => _TopPerfumeMesRow(
                                    pos:  e.key + 1,
                                    item: e.value,
                                  )),
                            ],
                            if (m.topCompletos.isNotEmpty) ...[
                              if (m.topDecants.isNotEmpty)
                                const SizedBox(height: AppSpacing.sm),
                              const _TopMesSubtitulo('Perfumes completos'),
                              ...m.topCompletos.take(10).toList().asMap().entries.map((e) => _TopPerfumeMesRow(
                                    pos:      e.key + 1,
                                    item:     e.value,
                                    completo: true,
                                  )),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _VariacionBadge extends StatelessWidget {
  const _VariacionBadge({required this.pct});
  final double pct;

  @override
  Widget build(BuildContext context) {
    // Se decide con el valor redondeado que se muestra: -0.3% no debe salir
    // como "▼ 0%" en rojo.
    final redondeado = pct.round();
    final sube  = redondeado > 0;
    final plano = redondeado == 0;
    final color = plano
        ? AppColors.textMuted
        : sube ? AppColors.stockOk : AppColors.error;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
      decoration: BoxDecoration(
        color: plano
            ? AppColors.primaryPale
            : sube ? AppColors.successSurface : AppColors.errorSurface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!plano)
            Icon(
              sube ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded,
              size: 14,
              color: color,
            ),
          Text(
            '${redondeado.abs()}%',
            style: AppTextStyles.micro.copyWith(fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

class _EnCursoBadge extends StatelessWidget {
  const _EnCursoBadge();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
        decoration: BoxDecoration(
          color: AppColors.primaryPale,
          borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
        ),
        child: Text(
          'en curso',
          style: AppTextStyles.micro.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.primaryDark,
          ),
        ),
      );
}

class _TopMesSubtitulo extends StatelessWidget {
  const _TopMesSubtitulo(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
        child: Text(
          texto.toUpperCase(),
          style: AppTextStyles.priceLabel.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
      );
}

class _TopPerfumeMesRow extends StatelessWidget {
  const _TopPerfumeMesRow({required this.pos, required this.item, this.completo = false});
  final int        pos;
  final TopPerfume item;
  // Completos muestran frascos vendidos en vez de ml.
  final bool       completo;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
        child: Row(
          children: [
            Container(
              width: 18, height: 18,
              decoration: BoxDecoration(
                color:  pos == 1 ? AppColors.primary : AppColors.primaryPale,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                '$pos',
                style: AppTextStyles.micro.copyWith(
                  fontSize:   9,
                  fontWeight: FontWeight.w700,
                  color: pos == 1 ? AppColors.surface : AppColors.textMuted,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                item.nombre,
                style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textPrimary, fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              completo
                  ? '${item.cantidad} frasco${item.cantidad != 1 ? 's' : ''}'
                  : '${item.totalMl}ml',
              style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textMuted, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
}
