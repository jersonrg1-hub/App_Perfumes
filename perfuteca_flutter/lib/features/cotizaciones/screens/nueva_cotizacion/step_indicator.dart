part of '../nueva_cotizacion_screen.dart';

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({
    required this.paso,
    required this.onTapPaso,
    required this.identificador,
    required this.cestaCount,
    this.bloqueado = false,
  });
  final int                paso;
  final void Function(int) onTapPaso;
  final String             identificador; // celular o alias, lo que se haya llenado
  final int                cestaCount;
  final bool                bloqueado;

  @override
  Widget build(BuildContext context) {
    final esNumerico = RegExp(r'^\d+$').hasMatch(identificador);
    final step1Sub = paso > 1 && identificador.length >= 4
        ? (esNumerico
            ? '···${identificador.substring(identificador.length - 4)}'
            : '@${_sinArroba(identificador)}')
        : null;
    final step2Sub = paso > 2 && cestaCount > 0
        ? '$cestaCount ítem${cestaCount != 1 ? 's' : ''}'
        : null;

    return Container(
      padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.sm, horizontal: AppSpacing.lg),
      color: AppColors.surface,
      child: Row(
        children: [
          _Dot(n: 1, label: 'Celular',   sublabel: step1Sub,
              activo: paso >= 1, actual: paso == 1,
              onTap: paso > 1 && !bloqueado ? () => onTapPaso(1) : null),
          _Linea(activa: paso >= 2),
          _Dot(n: 2, label: 'Perfumes',  sublabel: step2Sub,
              activo: paso >= 2, actual: paso == 2,
              onTap: paso > 2 && !bloqueado ? () => onTapPaso(2) : null),
          _Linea(activa: paso >= 3),
          _Dot(n: 3, label: 'Confirmar', sublabel: null,
              activo: paso >= 3, actual: paso == 3,
              onTap: null),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({
    required this.n,
    required this.label,
    this.sublabel,
    required this.activo,
    required this.actual,
    this.onTap,
  });
  final int           n;
  final String        label;
  final String?       sublabel;
  final bool          activo;
  final bool          actual;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final estado = actual
        ? 'en edición'
        : activo
            ? 'completado'
            : 'pendiente';
    return Expanded(
        child: Semantics(
          button: onTap != null,
          label: 'Paso $n: $label, $estado'
              '${sublabel != null ? ' — $sublabel' : ''}'
              '${onTap != null ? '. Toca para editar' : ''}',
          child: GestureDetector(
          onTap: onTap,
          // opaque: la zona tappeable pasa a ser todo el ancho/alto de la
          // columna (icono + label + sublabel), no solo el círculo de
          // 24-30px — ese solo era menor al mínimo táctil recomendado (48dp).
          behavior: HitTestBehavior.opaque,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: _kNormal,
                width:  actual ? 30 : 24,
                height: actual ? 30 : 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: activo ? AppColors.primary : AppColors.primaryLight,
                  boxShadow: onTap != null
                      ? [BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.3),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        )]
                      : null,
                ),
                child: Center(
                  child: actual
                      ? const Icon(Icons.edit_rounded, size: 14, color: Colors.white)
                      : activo
                          ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                          : Text('$n', style: AppTextStyles.priceLabel.copyWith(
                              fontSize: 11, fontWeight: FontWeight.w700,
                              color: AppColors.textMuted)),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: AppTextStyles.priceLabel.copyWith(
                  color: activo ? AppColors.primaryDark : AppColors.textFaint,
                  fontWeight: actual ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              // sublabel con info de paso completado
              AnimatedSwitcher(
                duration: _kNormal,
                child: sublabel != null
                    ? Text(
                        sublabel!,
                        key: ValueKey(sublabel),
                        style: AppTextStyles.priceLabel.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                        overflow: TextOverflow.ellipsis,
                      )
                    : const SizedBox.shrink(key: ValueKey('empty')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Linea extends StatelessWidget {
  const _Linea({required this.activa});
  final bool activa;

  @override
  Widget build(BuildContext context) => Expanded(
        flex: 2,
        child: AnimatedContainer(
          duration: _kNormal,
          height: 2,
          color: activa ? AppColors.primary : AppColors.primaryLight,
        ),
      );
}

// ── Toggle celular / alias (mutuamente excluyentes) ───────────────────────────
