import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart';
import 'package:perfuteca/features/estadisticas/widgets/estadisticas_shared.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/common/app_error_widget.dart';
import 'package:shimmer/shimmer.dart';

// Título de cada sección del tab (un punto más chico que heading2).
final _tituloSeccion = AppTextStyles.heading2.copyWith(fontSize: 15);

class HistoricoTab extends ConsumerStatefulWidget {
  const HistoricoTab({super.key});

  @override
  ConsumerState<HistoricoTab> createState() => _HistoricoTabState();
}

class _HistoricoTabState extends ConsumerState<HistoricoTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ref.watch(historialGlobalProvider).when(
      loading: () => const _HistoricoSkeleton(),
      error:   (e, _) => AppErrorWidget(
        error: e,
        title: 'Error al cargar historial',
        subtitle: appErrorMessage(e),
        icon: Icons.wifi_off_rounded,
        subtle: true,
        onRetry: () {
          ref.invalidate(ventasDelDiaProvider);
          ref.invalidate(historicoBackendProvider);
          ref.invalidate(historialGlobalProvider);
          ref.invalidate(perfumesMapProvider);
        },
      ),
      data: (stats) => RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () async {
          ref.invalidate(ventasDelDiaProvider);
          ref.invalidate(historicoBackendProvider);
          ref.invalidate(historialGlobalProvider);
          ref.invalidate(perfumesMapProvider);
          await ref.read(historialGlobalProvider.future);
        },
        child: _HistoricoBody(stats: stats),
      ),
    );
  }
}

// ── Body ──────────────────────────────────────────────────────────────────────

class _HistoricoBody extends StatelessWidget {
  const _HistoricoBody({required this.stats});
  final HistorialGlobalStats stats;

  // Decoración del hero: no depende de los datos, así que se define una sola
  // vez en vez de reconstruir gradient/boxShadow en cada rebuild de la tab.
  static const _heroDecoration = BoxDecoration(
    gradient: LinearGradient(
      colors: [AppColors.heroGradientStart, AppColors.heroGradientEnd],
      begin: Alignment.topLeft,
      end:   Alignment.bottomRight,
    ),
    borderRadius: BorderRadius.all(Radius.circular(AppSpacing.radiusLg)),
    boxShadow: [
      BoxShadow(
        color:      AppColors.heroShadow,
        blurRadius: 12,
        offset:     Offset(0, 4),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final s = stats;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        // ── Hero: totales globales ─────────────────────────────────────────
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: _heroDecoration,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'DESDE EL INICIO',
                style: AppTextStyles.eyebrow.copyWith(color: AppColors.gold),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'S/ ${formatMonto(s.totalIngresos)}',
                style: AppTextStyles.metricHero
                    .copyWith(color: AppColors.heroTextPrimary),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing:    AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  StatChip(Icons.receipt_long_rounded,
                      '${s.totalVentas} ventas'),
                  StatChip(Icons.water_drop_outlined,
                      '${s.totalMl} ml'),
                  StatChip(Icons.group_outlined,
                      '${s.clientesUnicos} clientes'),
                  StatChip(Icons.calendar_today_rounded,
                      '${s.diasActivo} días activo'),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: AppSpacing.sm),

        // ── Cards: ticket promedio + promedio mensual ──────────────────────
        Row(
          children: [
            Expanded(
              child: _MiniCard(
                icono:  Icons.trending_up_rounded,
                titulo: 'Ticket promedio',
                valor:  'S/ ${s.ticketPromedio.toStringAsFixed(2)}',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _MiniCard(
                icono:  Icons.calendar_month_rounded,
                titulo: 'Promedio mensual',
                valor:  'S/ ${formatMonto(s.promedioMensual)}',
              ),
            ),
          ],
        ),

        const SizedBox(height: AppSpacing.lg),

        // ── Comparar meses — visible antes del timeline ───────────────────
        const _ComparaMesesSection(),
        const SizedBox(height: AppSpacing.lg),

        // ── Timeline de meses ─────────────────────────────────────────────
        Row(
          children: [
            const Icon(Icons.calendar_month_rounded,
                size: 16, color: AppColors.textPrimary),
            const SizedBox(width: AppSpacing.xs + AppSpacing.xxs),
            Text(
              'Evolución mensual',
              style: _tituloSeccion,
            ),
          ],
        ),
        if (s.primeraVenta != null) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Primera venta: ${fmtFechaCorta(s.primeraVenta!)}',
            style: AppTextStyles.bodySmall
                .copyWith(color: AppColors.textMuted),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),

        if (s.porMes.isEmpty)
          Center(
            child: Text(
              'Sin ventas entregadas registradas',
              style: AppTextStyles.bodySmall
                  .copyWith(color: AppColors.textMuted),
            ),
          )
        else
          _TimelineMeses(
            meses:    s.porMes,
            mejorMes: s.mejorMesClave,
          ),

        const SizedBox(height: AppSpacing.lg),
        const _DetallePeriodoSection(),
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }
}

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

// ── Comparar meses ────────────────────────────────────────────────────────────

class _ComparaMesesSection extends ConsumerStatefulWidget {
  const _ComparaMesesSection();

  @override
  ConsumerState<_ComparaMesesSection> createState() =>
      _ComparaMesesSectionState();
}

class _ComparaMesesSectionState extends ConsumerState<_ComparaMesesSection>
    with AutomaticKeepAliveClientMixin {
  String? _mes1;
  String? _mes2;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final meses    = ref.watch(mesesDisponiblesProvider).valueOrNull ?? [];
    final statsMap = ref.watch(mesStatsMapProvider).valueOrNull ?? {};

    // Re-validar contra la lista actual, no solo inicializar una vez: si
    // 'meses' cambia tras un refresh y el valor guardado ya no está en la
    // lista, DropdownButton lanza un assertion error (value no en items).
    // Por defecto: los dos últimos meses cerrados. El mes en curso va por
    // la mitad y contra uno completo casi siempre salía negativo.
    final mesEnCurso = claveMes(nowPeru());
    if (meses.isNotEmpty) {
      final cerrados = meses.where((m) => m != mesEnCurso).toList();
      final base     = cerrados.length >= 2 ? cerrados : meses;
      if (_mes1 == null || !meses.contains(_mes1)) _mes1 = base.last;
      if (_mes2 == null || !meses.contains(_mes2)) {
        _mes2 = base.length >= 2 ? base[base.length - 2] : base.last;
      }
    }

    String label(String clave) {
      final l    = statsMap[clave]?.label ?? '';
      final base = l.isEmpty ? clave : l;
      return clave == mesEnCurso ? '$base (en curso)' : base;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.lg),
        const Divider(color: AppColors.primaryLight),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            const Icon(Icons.date_range_rounded,
                size: 16, color: AppColors.textPrimary),
            const SizedBox(width: AppSpacing.xs + AppSpacing.xxs),
            Text('Comparar meses',
                style: _tituloSeccion),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),

        if (meses.length < 2)
          Text(
            'Se necesitan al menos 2 meses de datos para comparar',
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: _MesDropdown(
                  label: 'Mes 1',
                  value: _mes1,
                  meses: meses,
                  labelDe: label,
                  onChanged: (v) => setState(() => _mes1 = v),
                ),
              ),
              IconButton(
                tooltip: 'Intercambiar meses',
                icon: const Icon(Icons.swap_horiz_rounded,
                    color: AppColors.primary),
                onPressed: () => setState(() {
                  final t = _mes1;
                  _mes1 = _mes2;
                  _mes2 = t;
                }),
              ),
              Expanded(
                child: _MesDropdown(
                  label: 'Mes 2',
                  value: _mes2,
                  meses: meses,
                  labelDe: label,
                  onChanged: (v) => setState(() => _mes2 = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_mes1 != null && _mes2 != null) ...[
            Row(
              children: [
                Expanded(child: _MesCard(mes: label(_mes1!), stats: statsMap[_mes1])),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: _MesCard(mes: label(_mes2!), stats: statsMap[_mes2])),
              ],
            ),
            if (statsMap[_mes1] != null && statsMap[_mes2] != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _DiferenciaBanner(
                mes1:  label(_mes1!),
                mes2:  label(_mes2!),
                stat1: statsMap[_mes1]!,
                stat2: statsMap[_mes2]!,
              ),
            ],
          ],
        ],
      ],
    );
  }
}

class _MesDropdown extends StatelessWidget {
  const _MesDropdown({
    required this.label,
    required this.value,
    required this.meses,
    required this.labelDe,
    required this.onChanged,
  });
  final String              label;
  final String?             value;
  final List<String>        meses;
  final String Function(String clave) labelDe;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          filled: true,
          fillColor: AppColors.background,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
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
        child: DropdownButton<String>(
          value:      value,
          isExpanded: true,
          isDense:    true,
          underline:  const SizedBox.shrink(),
          items: meses
              .map((m) => DropdownMenuItem(
                    value: m,
                    child: Text(labelDe(m), style: AppTextStyles.bodySmall),
                  ))
              .toList(),
          onChanged: onChanged,
        ),
      );
}

class _MesCard extends StatelessWidget {
  const _MesCard({required this.mes, required this.stats});
  final String   mes;
  final MesStat? stats;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border: Border.all(color: AppColors.primaryLight),
        ),
        child: Column(
          children: [
            Text(mes,
                style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textMuted, fontWeight: FontWeight.w600),
                textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.xs),
            Text('${stats?.numOrdenes ?? 0} ventas',
                style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                textAlign: TextAlign.center),
            Text('S/ ${(stats?.total ?? 0).toStringAsFixed(2)}',
                style: AppTextStyles.price
                    .copyWith(color: AppColors.primaryDark),
                textAlign: TextAlign.center),
          ],
        ),
      );
}

class _DiferenciaBanner extends StatelessWidget {
  const _DiferenciaBanner({
    required this.mes1,
    required this.mes2,
    required this.stat1,
    required this.stat2,
  });
  final String  mes1;
  final String  mes2;
  final MesStat stat1;
  final MesStat stat2;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: Column(
        children: [
          Text('Diferencia · $mes1 vs $mes2',
              style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8)),
          const SizedBox(height: AppSpacing.sm),
          _DiferenciaFila(
            etiqueta:  'Ingresos',
            actual:    stat1.total,
            anterior:  stat2.total,
            formato:   (v) => 'S/ ${v.toStringAsFixed(2)}',
            destacada: true,
          ),
          _DiferenciaFila(
            etiqueta: 'Ventas',
            actual:   stat1.numOrdenes.toDouble(),
            anterior: stat2.numOrdenes.toDouble(),
            formato:  (v) => v.toStringAsFixed(0),
          ),
          _DiferenciaFila(
            etiqueta: 'Ticket promedio',
            actual:   stat1.ticketPromedio,
            anterior: stat2.ticketPromedio,
            formato:  (v) => 'S/ ${v.toStringAsFixed(2)}',
          ),
        ],
      ),
    );
  }
}

class _DiferenciaFila extends StatelessWidget {
  const _DiferenciaFila({
    required this.etiqueta,
    required this.actual,
    required this.anterior,
    required this.formato,
    this.destacada = false,
  });
  final String etiqueta;
  final double actual;
  final double anterior;
  final String Function(double) formato;
  final bool   destacada;

  @override
  Widget build(BuildContext context) {
    final diff  = actual - anterior;
    // % sobre el Mes 2; sin base (0) solo se muestra la diferencia absoluta.
    final pct   = variacionPct(actual, anterior);
    final igual = diff == 0;
    final color = igual
        ? AppColors.textMuted
        : diff > 0 ? AppColors.stockOk : AppColors.error;
    final valorStyle = destacada
        ? AppTextStyles.price.copyWith(color: color)
        : AppTextStyles.bodySmall.copyWith(color: color, fontWeight: FontWeight.w700);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(etiqueta,
                style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary)),
          ),
          if (!igual)
            Icon(
              diff > 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
              size: destacada ? 18 : 14,
              color: color,
            ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            '${diff > 0 ? '+' : diff < 0 ? '−' : ''}${formato(diff.abs())}'
            '${pct != null ? ' (${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(1)}%)' : ''}',
            style: valorStyle,
          ),
        ],
      ),
    );
  }
}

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
