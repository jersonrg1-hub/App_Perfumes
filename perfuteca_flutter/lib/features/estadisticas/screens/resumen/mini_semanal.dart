part of '../resumen_tab.dart';

// ── Mini semanal card ─────────────────────────────────────────────────────────

class _MiniSemanalCard extends ConsumerWidget {
  const _MiniSemanalCard({required this.semana});
  final SemanaStat semana;

  static const _dias = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s      = semana;
    final maxBar = s.porDia.fold(0.0, (m, d) => d.total > m ? d.total : m);
    // Fecha de los datos, no del reloj (ver SemanaStat.hoy).
    final hoy    = s.hoy;
    final subiendo = s.variacionSemana >= 0;
    final mejorIdx = s.mejorDiaIdx;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Totales fila
          Row(
            children: [
              Text(
                'S/ ${formatMonto(s.total)}',
                style: AppTextStyles.metricValue,
              ),
              const SizedBox(width: AppSpacing.sm),
              if (s.totalSemanaAnterior > 0)
                _BadgeVariacion(variacion: s.variacionSemana, subiendo: subiendo),
              const Spacer(),
              Text(
                '${s.numOrdenes} venta${s.numOrdenes != 1 ? 's' : ''}  ·  ${s.totalMl} ml',
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          // Mini barras por día — tapeables si tienen ventas
          SizedBox(
            height: 68,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: s.porDia.asMap().entries.map((e) {
                final idx       = e.key;
                final dia       = e.value;
                final esHoy     = dia.fecha.year == hoy.year &&
                    dia.fecha.month == hoy.month &&
                    dia.fecha.day == hoy.day;
                // Días que aún no llegan: barra fantasma, distinta de "sin ventas".
                final esFuturo  = dia.fecha.isAfter(hoy);
                final esMejor   = idx == mejorIdx;
                final tieneVentas = dia.total > 0;
                final barPct    = maxBar > 0 ? (dia.total / maxBar).clamp(0.0, 1.0) : 0.0;
                final Color barColor;
                if (esFuturo) {
                  barColor = Colors.transparent;
                } else if (!tieneVentas) {
                  barColor = AppColors.primaryLight;
                } else if (esMejor) {
                  // Gana a "hoy": la leyenda promete dorado = mejor día; hoy
                  // ya se distingue por el color de su etiqueta.
                  barColor = AppColors.gold;
                } else if (esHoy) {
                  barColor = AppColors.primary;
                } else {
                  barColor = AppColors.primaryDark.withValues(alpha: 0.5);
                }
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: idx < 6 ? 3 : 0),
                    child: GestureDetector(
                      onTap: tieneVentas
                          ? () => showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: AppColors.surface,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(AppSpacing.radiusLg),
                                ),
                              ),
                              builder: (_) => _VentasDiaSheet(fecha: dia.fecha),
                            )
                          : null,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          // Monto sobre el mejor día de la semana.
                          if (esMejor)
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'S/${dia.total.toStringAsFixed(0)}',
                                style: AppTextStyles.micro.copyWith(
                                  color: AppColors.goldDark,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          if (esMejor) const SizedBox(height: AppSpacing.xxs),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOut,
                            height: esFuturo ? 6 : 32 * barPct + 4,
                            decoration: BoxDecoration(
                              color: barColor,
                              border: esFuturo
                                  ? Border.all(color: AppColors.primaryLight)
                                  : null,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(3),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            _dias[idx],
                            style: AppTextStyles.micro.copyWith(
                              fontWeight: FontWeight.w700,
                              color: esHoy
                                  ? AppColors.primary
                                  : esFuturo
                                      ? AppColors.textFaint
                                      : AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            mejorIdx != null
                ? 'Dorado = mejor día · toca un día con ventas para ver el detalle'
                : 'Toca un día con ventas para ver el detalle',
            style: AppTextStyles.caption.copyWith(color: AppColors.textFaint),
          ),
        ],
      ),
    );
  }
}

// ── Detalle de ventas de un día ───────────────────────────────────────────────

class _VentasDiaSheet extends ConsumerWidget {
  const _VentasDiaSheet({required this.fecha});
  final DateTime fecha;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ventasAsync      = ref.watch(
        ventasDelDiaProvider(DateTime(fecha.year, fecha.month, fecha.day)));
    final perfumesMapAsync = ref.watch(perfumesMapProvider);
    final diaLabel =
        '${diasCortos[fecha.weekday]} ${fecha.day} ${mesesCortos[fecha.month]}';

    // Alto máximo + lista con scroll: un día con muchas ventas desbordaba
    // la pantalla (franjas amarillas, últimas filas inaccesibles).
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      child: Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg, AppSpacing.lg, AppSpacing.lg,
        AppSpacing.lg + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.calendar_today_rounded,
                size: 15, color: AppColors.primary),
            const SizedBox(width: AppSpacing.sm),
            Text(
              'Ventas del $diaLabel',
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
            ),
          ]),
          const SizedBox(height: AppSpacing.md),
          Flexible(
            child: ventasAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, __) => const Text('Error al cargar ventas'),
            data: (delDia) {
              final perfumesMap = perfumesMapAsync.value ?? {};

              if (delDia.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Center(child: Text('Sin ventas este día')),
                );
              }

              final totalDia = delDia.fold(0.0, (s, v) => s + (v.precioCobrado ?? 0));
              final ordenes  = delDia.map((v) => v.idCompra).toSet().length;

              return ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.primaryPale,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '$ordenes orden${ordenes != 1 ? 'es' : ''}  ·  ${delDia.length} item${delDia.length != 1 ? 's' : ''}',
                          style: AppTextStyles.bodySmall
                              .copyWith(color: AppColors.textMuted),
                        ),
                        Text(
                          'S/ ${formatMonto(totalDia)}',
                          style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ...delDia.map((v) {
                    final rawId = v.idPerfume ?? '';
                    final nombre = perfumesMap[normalizeId(rawId)]?.nombre ??
                        'Perfume #${rawId.isEmpty ? '?' : rawId}';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Row(children: [
                        const Icon(Icons.local_florist_outlined,
                            size: 12, color: AppColors.primary),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            nombre,
                            style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          '${v.mlVendido ?? 0}ml',
                          style: AppTextStyles.bodySmall
                              .copyWith(color: AppColors.textMuted),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          'S/ ${formatMonto(v.precioCobrado ?? 0)}',
                          style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.w700),
                        ),
                      ]),
                    );
                  }),
                ],
              );
            },
            ),
          ),
        ],
      ),
      ),
    );
  }
}
