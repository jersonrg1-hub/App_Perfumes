import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/cotizaciones/widgets/cotizacion_convertir_card.dart';
import 'package:perfuteca/features/ventas/providers/cotizaciones_hoy_provider.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/common/app_error_widget.dart';
import 'package:perfuteca/widgets/common/empty_state_widget.dart';
import 'package:perfuteca/widgets/common/staggered_list_item.dart';
import 'package:shimmer/shimmer.dart';

// ── Pantalla ──────────────────────────────────────────────────────────────────

class CotizacionesHoyScreen extends ConsumerStatefulWidget {
  const CotizacionesHoyScreen({super.key});

  @override
  ConsumerState<CotizacionesHoyScreen> createState() =>
      _CotizacionesHoyScreenState();
}

class _CotizacionesHoyScreenState extends ConsumerState<CotizacionesHoyScreen> {
  // Ids que ya reprodujeron su animación de entrada — persiste mientras la
  // pantalla vive, así un pull-to-refresh no repite el fade/slide en cards
  // que no cambiaron (antes se reanimaba todo en cada refresh).
  final Set<String> _yaAnimadas = {};

  /// Espera la recarga real para que el spinner del pull-to-refresh dure lo
  /// que tarda la API. El error no se relanza: ya se muestra vía AsyncError.
  Future<void> _refrescar() async {
    try {
      // También "ayer": si su primera carga falló, sin esto la comparación
      // quedaba oculta todo el día (el AsyncError se cachea en la family).
      ref.invalidate(cotizacionesDelDiaProvider);
      ref.invalidate(cotizacionesHoyProvider);
      await ref.read(cotizacionesHoyProvider.future);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(cotizacionesHoyProvider);
    // No usar async.when(loading:...) directo: cada refresh (pull-to-refresh
    // accidental, o el invalidate tras registrar otra venta/cotización) pone
    // el provider en AsyncLoading y reemplazaba el ListView completo por el
    // shimmer, destruyendo el State de las cards — incluida la que el
    // usuario tenía expandida escribiendo los datos de la venta. Con
    // valueOrNull, mientras haya datos previos, el refresh corre en el
    // fondo y el ListView (con sus keys) nunca se desmonta.
    final lista = async.valueOrNull;

    if (lista == null) {
      if (async.hasError) {
        return AppErrorWidget(
          error: async.error!,
          onRetry: () => ref.invalidate(cotizacionesHoyProvider),
        );
      }
      return const _CotizacionesShimmer();
    }

    // paddingOf en vez de MediaQuery.of(context).padding — este último
    // suscribe al objeto MediaQueryData completo, así que el teclado
    // abriéndose (cambia viewInsets, no padding) igual fuerza un rebuild de
    // toda la lista.
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    if (lista.isEmpty) {
      // Dentro de un scrollable para que el pull-to-refresh funcione también
      // sin cotizaciones (antes solo servía el botón).
      return RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _refrescar,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyStateWidget(
                icon: Icons.receipt_long_outlined,
                title: 'Sin cotizaciones hoy',
                subtitle: 'Crea una cotización en la pestaña Cotización',
                action: OutlinedButton.icon(
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Actualizar'),
                  onPressed: () => ref.invalidate(cotizacionesHoyProvider),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _refrescar,
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 80 + bottomInset),
        itemCount: lista.length + 1,
        itemBuilder: (_, i) {
          if (i == 0) {
            return StaggeredListItem(
              id:         'metricas',
              index:      0,
              yaAnimadas: _yaAnimadas,
              child:      const _MetricasHoyConectadas(),
            );
          }
          final c = lista[i - 1];
          return StaggeredListItem(
            key:        ValueKey(c.idCotizacion),
            id:         c.idCotizacion,
            index:      i,
            yaAnimadas: _yaAnimadas,
            child: CotizacionConvertirCard(
              key: ValueKey(c.idCotizacion),
              cotizacion: c,
            ),
          );
        },
      ),
    );
  }
}

/// Aislado para que solo el bloque de métricas se repinte cuando llega el
/// "ayer" (carga aparte), sin reconstruir la lista entera.
class _MetricasHoyConectadas extends ConsumerWidget {
  const _MetricasHoyConectadas();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(metricasHoyProvider);
    if (m == null) return const SizedBox.shrink();
    return MetricasHoyGrid(metricas: m);
  }
}

// ── Métricas del día ──────────────────────────────────────────────────────────

class MetricasHoyGrid extends StatelessWidget {
  const MetricasHoyGrid({super.key, required this.metricas});
  final MetricasHoy metricas;

  @override
  Widget build(BuildContext context) {
    final m = metricas;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ResumenVendidoCard(metricas: m),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _MetricaCard(
                  key: const Key('metrica-pendientes'),
                  label: 'PENDIENTES',
                  value: m.pendientes,
                  activo: m.pendientes > 0,
                  background: AppColors.warningSurface,
                  accent: AppColors.warning,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _MetricaCard(
                  key: const Key('metrica-convertidas'),
                  label: 'CONVERTIDAS',
                  value: m.convertidas,
                  activo: m.convertidas > 0,
                  background: AppColors.successSurface,
                  accent: AppColors.stockOk,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _soles(double v) => 'S/ ${v.toStringAsFixed(2)}';

class _ResumenVendidoCard extends StatelessWidget {
  const _ResumenVendidoCard({required this.metricas});
  final MetricasHoy metricas;

  @override
  Widget build(BuildContext context) {
    final m = metricas;
    final pct = (m.tasaConversion * 100).round();
    return Container(
      key: const Key('metrica-vendido'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.primary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('VENDIDO HOY',
                        style: AppTextStyles.notasLabel.copyWith(
                            color: AppColors.textFaint, letterSpacing: 0.8)),
                    const SizedBox(height: AppSpacing.xs),
                    _NumeroAnimado(
                      value: m.vendido,
                      format: _soles,
                      style: AppTextStyles.metricValueLg,
                    ),
                  ],
                ),
              ),
              if (m.vendidoAyer != null)
                _ComparacionAyer(hoy: m.vendido, ayer: m.vendidoAyer!),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          const Divider(height: 1, color: AppColors.primaryLight),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _DatoSecundario(
                  key: const Key('metrica-cotizado'),
                  label: 'Cotizado',
                  valor: _soles(m.cotizado),
                ),
              ),
              Expanded(
                child: _DatoSecundario(
                  key: const Key('metrica-conversion'),
                  label: 'Conversión',
                  valor: '${m.convertidas}/${m.cantidad} · $pct%',
                ),
              ),
              Expanded(
                child: _DatoSecundario(
                  key: const Key('metrica-ticket'),
                  label: 'Ticket prom.',
                  valor: m.convertidas == 0 ? '—' : _soles(m.ticketPromedio),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Vendido hoy vs ayer. La baja va en tono neutro (no rojo): hoy es un día
/// en curso y ayer está completo, comparar en rojo alarmaría toda la mañana.
class _ComparacionAyer extends StatelessWidget {
  const _ComparacionAyer({required this.hoy, required this.ayer});
  final double hoy;
  final double ayer;

  @override
  Widget build(BuildContext context) {
    final sube = hoy > ayer;
    final igual = hoy == ayer;
    final color = sube ? AppColors.stockOk : AppColors.textMuted;
    final icon = igual
        ? Icons.trending_flat_rounded
        : (sube ? Icons.trending_up_rounded : Icons.trending_down_rounded);
    return Container(
      key: const Key('metrica-ayer'),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: sube ? AppColors.successSurface : AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: AppSpacing.xs),
          Text('Ayer ${_soles(ayer)}',
              style: AppTextStyles.bodySmall
                  .copyWith(color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _DatoSecundario extends StatelessWidget {
  const _DatoSecundario({super.key, required this.label, required this.valor});
  final String label;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: AppTextStyles.priceLabel),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(valor,
              maxLines: 1,
              style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

class _MetricaCard extends StatelessWidget {
  const _MetricaCard({
    super.key,
    required this.label,
    required this.value,
    required this.activo,
    required this.background,
    required this.accent,
  });
  final String label;
  final int    value;
  final bool   activo;
  final Color  background;
  final Color  accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.md),
      decoration: BoxDecoration(
        color: activo ? background : AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: activo ? accent : AppColors.primaryLight),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: AppTextStyles.notasLabel.copyWith(
              color: AppColors.textFaint,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          _NumeroAnimado(
            value: value.toDouble(),
            format: (v) => v.round().toString(),
            style: AppTextStyles.metricValue
                .copyWith(color: activo ? accent : AppColors.textFaint),
          ),
        ],
      ),
    );
  }
}

/// Count-up que arranca en 0 solo en el primer montaje. En cada rebuild
/// posterior (pull-to-refresh, invalidate tras registrar venta) anima desde
/// el valor previo — si siempre partiera de 0, el número saltaría a 0 y
/// volvería a subir en cada refresh aunque no hubiera cambiado.
class _NumeroAnimado extends StatefulWidget {
  const _NumeroAnimado({
    required this.value,
    required this.format,
    required this.style,
  });
  final double                  value;
  final String Function(double) format;
  final TextStyle               style;

  @override
  State<_NumeroAnimado> createState() => _NumeroAnimadoState();
}

class _NumeroAnimadoState extends State<_NumeroAnimado> {
  double _previous = 0;

  @override
  void didUpdateWidget(covariant _NumeroAnimado oldWidget) {
    super.didUpdateWidget(oldWidget);
    _previous = oldWidget.value;
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: _previous, end: widget.value),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(widget.format(v), style: widget.style, maxLines: 1),
      ),
    );
  }
}

// ── Shimmer de carga ──────────────────────────────────────────────────────────

class _CotizacionesShimmer extends StatelessWidget {
  const _CotizacionesShimmer();

  @override
  Widget build(BuildContext context) => Shimmer.fromColors(
        baseColor:      AppColors.primaryLight,
        highlightColor: AppColors.primaryPale,
        child: ListView.builder(
          // Mismo padding que la lista real (incluido el inset inferior) para
          // que no haya salto de layout al terminar de cargar.
          padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md,
              AppSpacing.lg, 80 + MediaQuery.paddingOf(context).bottom),
          itemCount: 6,
          // Alterna alto/bajo para acercarse a la variación real: resumen
          // vendido, fila de contadores y luego cards de cotización.
          itemBuilder: (_, i) => Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
            height: switch (i) {
              0 => 120,
              1 => 64,
              _ => i.isEven ? 128 : 84,
            },
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
          ),
        ),
      );
}
