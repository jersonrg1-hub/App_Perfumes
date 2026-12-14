import 'package:flutter/material.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Selector Motorizado / Shalom (/ Otros) con conteo — Pendientes y Agradecer.
class SelectorGrupoEnvio extends StatelessWidget {
  const SelectorGrupoEnvio({
    super.key,
    required this.grupos,
    required this.seleccionado,
    required this.conteo,
    required this.onChanged,
  });
  final List<GrupoEnvio> grupos;
  final GrupoEnvio seleccionado;
  final Map<GrupoEnvio, int> conteo;
  final ValueChanged<GrupoEnvio> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<GrupoEnvio>(
          showSelectedIcon: false,
          segments: [
            for (final g in grupos)
              ButtonSegment(
                value: g,
                icon: Icon(
                  switch (g) {
                    GrupoEnvio.motorizado => Icons.two_wheeler_rounded,
                    GrupoEnvio.shalom => Icons.local_shipping_outlined,
                    GrupoEnvio.otros => Icons.more_horiz_rounded,
                  },
                  size: 16,
                ),
                label: Text(
                    conteo[g] == null ? g.label : '${g.label} (${conteo[g]})'),
              ),
          ],
          selected: {seleccionado},
          onSelectionChanged: (s) => onChanged(s.first),
          style: SegmentedButton.styleFrom(
            backgroundColor: AppColors.background,
            foregroundColor: AppColors.textMuted,
            selectedForegroundColor: AppColors.primaryDark,
            selectedBackgroundColor: AppColors.primaryPale,
            side: const BorderSide(color: AppColors.primaryLight),
            textStyle: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}
