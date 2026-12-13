part of '../historico_tab.dart';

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
