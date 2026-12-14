import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:perfuteca/models/app_config_model.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/repositories/config_repository.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/perfume/perfume_image.dart';

class PerfumeCard extends ConsumerWidget {
  const PerfumeCard({super.key, required this.perfume});
  final Perfume perfume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config =
        ref.watch(appConfigProvider).valueOrNull ?? AppConfigModel.defaults();
    final (:esCritico, :esBajo) = perfume.stockEstado(config);
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
      clipBehavior: Clip.antiAlias,
      elevation: 3,
      shadowColor: AppColors.primary.withValues(alpha: 0.12),
      child: InkWell(
        onTap: () => context.push('/catalogo/${perfume.idPerfume}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Imagen con overlays ──────────────────────────────────────
            Expanded(
              flex: 11,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PerfumeImage(
                    imageUrl: perfume.imageUrl,
                    marca: perfume.marca,
                    width: double.infinity,
                    height: double.infinity,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(AppSpacing.radiusLg),
                    ),
                  ),
                  // Gradiente inferior para legibilidad de la marca
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(AppSpacing.radiusLg),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0.55, 1.0],
                          colors: [
                            Colors.transparent,
                            AppColors.textPrimary.withValues(alpha: 0.55),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Marca en overlay
                  Positioned(
                    bottom: AppSpacing.sm,
                    left: AppSpacing.sm,
                    right: AppSpacing.sm,
                    child: Text(
                      perfume.marca.toUpperCase(),
                      style: AppTextStyles.marca.copyWith(
                        color: Colors.white,
                        fontSize: 9,
                        letterSpacing: 1,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // Badge de stock
                  if (esCritico || esBajo)
                    Positioned(
                      top: AppSpacing.sm,
                      right: AppSpacing.sm,
                      child: _StockBadge(esCritico: esCritico),
                    ),
                ],
              ),
            ),

            // ── Info ─────────────────────────────────────────────────────
            // Toma la altura que necesita y la imagen se queda con el
            // resto: con una proporción fija (antes flex 7) un nombre de
            // 2 líneas cortaba los chips de ml.
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Nombre(perfume.nombre),
                  const SizedBox(height: AppSpacing.xs),
                  _PrecioChips(perfume: perfume),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Nombre ─────────────────────────────────────────────────────────────────────

/// Nombre del perfume, siempre con alto de 2 líneas: así todas las tarjetas
/// de una fila tienen la imagen del mismo tamaño, sea el nombre corto o
/// largo.
class _Nombre extends StatelessWidget {
  const _Nombre(this.nombre);
  final String nombre;

  @override
  Widget build(BuildContext context) {
    final estilo = AppTextStyles.perfumeName.copyWith(fontSize: 13);
    return Stack(
      children: [
        // Reserva el alto de 2 líneas con el tamaño de letra del celular.
        Opacity(opacity: 0, child: Text('A\nA', style: estilo, maxLines: 2)),
        Text(nombre,
            style: estilo, maxLines: 2, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

// ── Badge de stock ─────────────────────────────────────────────────────────────

class _StockBadge extends StatelessWidget {
  const _StockBadge({required this.esCritico});
  final bool esCritico;

  @override
  Widget build(BuildContext context) {
    final color = esCritico ? AppColors.stockCritical : AppColors.stockLow;
    final label = esCritico ? '¡Último stock!' : 'Stock bajo';
    return Container(
      padding:
          const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 8,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// ── Sección de precios ────────────────────────────────────────────────────────

class _PrecioChips extends StatelessWidget {
  const _PrecioChips({required this.perfume});
  final Perfume perfume;

  @override
  Widget build(BuildContext context) {
    final precios = perfume.precios;
    if (precios.isEmpty) {
      return const Text('Sin precio', style: AppTextStyles.bodySmall);
    }

    final minPrecio = precios.values.reduce((a, b) => a < b ? a : b);
    final tieneVarios = precios.length > 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Precio principal: se achica antes que salirse con letra grande.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              if (tieneVarios)
                Text(
                  'desde ',
                  style: AppTextStyles.priceLabel.copyWith(
                    fontSize: 9,
                    color: AppColors.textMuted,
                  ),
                ),
              Text(
                'S/ ${minPrecio.toStringAsFixed(2)}',
                style: AppTextStyles.price.copyWith(
                  fontSize: 13,
                  color: AppColors.primaryDark,
                ),
              ),
            ],
          ),
        ),
        // Chips de ml disponibles: bajan de línea si no caben.
        const SizedBox(height: 3),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: precios.entries
              .map((e) => Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.primaryPale,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                      border: Border.all(color: AppColors.primaryLight),
                    ),
                    child: Text(
                      '${e.key}ml',
                      style: AppTextStyles.priceLabel.copyWith(fontSize: 8),
                    ),
                  ))
              .toList(),
        ),
      ],
    );
  }
}
