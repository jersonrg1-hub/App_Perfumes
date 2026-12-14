part of '../nueva_cotizacion_screen.dart';

// Estilos del bloque de total (fondo primaryDark) — derivados de tokens del
// design system en vez de TextStyle/Colors.white* sueltos.
final _onDarkLabel = AppTextStyles.priceLabel
    .copyWith(color: AppColors.surface.withValues(alpha: 0.55));
final _onDarkValue = AppTextStyles.body.copyWith(
    color: AppColors.surface.withValues(alpha: 0.75),
    fontWeight: FontWeight.w600,
    height: 1.2);
final _onDarkTotalLabel = AppTextStyles.notasLabel
    .copyWith(color: AppColors.surface.withValues(alpha: 0.75));
final _onDarkTotalValue =
    AppTextStyles.metricValue.copyWith(color: AppColors.surface);

class _Paso3 extends ConsumerStatefulWidget {
  const _Paso3({required this.onAnterior, required this.onGuardar});
  final VoidCallback onAnterior;
  final VoidCallback onGuardar;

  @override
  ConsumerState<_Paso3> createState() => _Paso3State();
}

class _Paso3State extends ConsumerState<_Paso3> {
  bool _modoSeleccion = false;

  @override
  Widget build(BuildContext context) {
    // select() por campo — Paso3 usa casi todo el estado, pero al menos
    // evita rebuild cuando cambia `modo`/`paso` solos (navegación) sin que
    // cambie nada de lo que esta pantalla realmente muestra.
    final celular             = ref.watch(nuevaCotizacionProvider.select((s) => s.celular));
    final alias                = ref.watch(nuevaCotizacionProvider.select((s) => s.alias));
    final cesta                = ref.watch(nuevaCotizacionProvider.select((s) => s.cesta));
    final indicesConDescuento = ref.watch(nuevaCotizacionProvider.select((s) => s.indicesConDescuento));
    final conDescuento         = ref.watch(nuevaCotizacionProvider.select((s) => s.conDescuento));
    final algunDescuento       = ref.watch(nuevaCotizacionProvider.select((s) => s.algunDescuento));
    final ahorro                = ref.watch(nuevaCotizacionProvider.select((s) => s.ahorro));
    final conDelivery          = ref.watch(nuevaCotizacionProvider.select((s) => s.conDelivery));
    final montoDelivery        = ref.watch(nuevaCotizacionProvider.select((s) => s.montoDelivery));
    final subtotalOriginal    = ref.watch(nuevaCotizacionProvider.select((s) => s.subtotalOriginal));
    final subtotal              = ref.watch(nuevaCotizacionProvider.select((s) => s.subtotal));
    final totalConDelivery    = ref.watch(nuevaCotizacionProvider.select((s) => s.totalConDelivery));
    final error                 = ref.watch(nuevaCotizacionProvider.select((s) => s.error));
    final registrando          = ref.watch(nuevaCotizacionProvider.select((s) => s.registrando));
    final cestaValida          = ref.watch(nuevaCotizacionProvider.select((s) => s.cestaValida));
    final notifier              = ref.read(nuevaCotizacionProvider.notifier);
    bool precioTieneDescuento(int i) => indicesConDescuento.contains(i);
    double precioEfectivo(int i, double precio) =>
        precioTieneDescuento(i) ? precioConDescuento(precio) : precio;

    // Quitar + snackbar con "Deshacer" — compartido entre el swipe y el
    // ícono de borrar de ItemCestaCard, antes tenían comportamiento
    // distinto (uno ofrecía deshacer, el otro no) para la misma acción
    // sobre la misma fila. `notifier` ya está resuelto (no vuelve a leer
    // `ref`) así que "Deshacer" sigue andando aunque el usuario ya haya
    // saltado a la pantalla de ticket y esta State se haya desmontado — el
    // snapshot y el chequeo de "cotización ya enviada" viven en el
    // notifier (deshacerUltimoQuitado), no acá.
    void quitarConUndo(ItemCesta item) {
      HapticFeedback.lightImpact();
      notifier.quitarItemPorId(item.perfume.idPerfume);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('${item.perfume.nombre} eliminado'),
          persist: false,
          action: SnackBarAction(
            label: 'Deshacer',
            onPressed: notifier.deshacerUltimoQuitado,
          ),
          duration: const Duration(seconds: 3),
        ));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Datos del cliente
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.primaryPale,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(color: AppColors.primaryLight),
            ),
            child: Row(
              children: [
                Icon(
                  celular.isNotEmpty
                      ? Icons.phone_outlined
                      : Icons.alternate_email_rounded,
                  size: 18, color: AppColors.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  celular.isNotEmpty
                      ? celular
                      : '@${_sinArroba(alias)}',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: AppSpacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Perfumes cotizados',
                style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
              ),
              TextButton(
                onPressed: () => setState(() => _modoSeleccion = !_modoSeleccion),
                child: Text(_modoSeleccion ? 'Listo' : 'Elegir productos'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),

          // Items de la cesta
          ...cesta.asMap().entries.map((e) {
            final seleccionado = precioTieneDescuento(e.key);
            return Dismissible(
              key: ValueKey('${e.value.perfume.idPerfume}_${e.value.ml}_${e.key}'),
              direction: DismissDirection.endToStart,
              onDismissed: (_) => quitarConUndo(e.value),
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: AppSpacing.lg),
                margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.errorSurface,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    const Icon(Icons.delete_rounded,
                        color: AppColors.error, size: 20),
                    const SizedBox(width: AppSpacing.xs),
                    Text('Eliminar',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.error,
                          fontWeight: FontWeight.w600,
                        )),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                ),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ItemCestaCard(
                          item:           e.value,
                          index:          e.key,
                          onQuitar:       () => quitarConUndo(e.value),
                          nombreFontSize: 15,
                          marcaFontSize:  12,
                        ),
                      ),
                      // Completos: precio fijo de lista, sin chip de descuento
                      // (toggleItemDescuento ya lo bloquea, pero mostrarlo
                      // tappable sin efecto confunde).
                      if (_modoSeleccion && !e.value.esCompleto) ...[
                        const SizedBox(width: AppSpacing.sm),
                        _DescuentoChip(
                          seleccionado: seleccionado,
                          onTap: () => notifier.toggleItemDescuento(e.key),
                        ),
                      ],
                    ],
                  ),
                  if (seleccionado)
                    Padding(
                      padding: const EdgeInsets.only(
                          bottom: AppSpacing.sm, right: AppSpacing.md),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            'S/ ${_fmtPrecio(e.value.precio)}',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textMuted,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '→  S/ ${_fmtPrecio(precioEfectivo(e.key, e.value.precio))}',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          }),

          const SizedBox(height: AppSpacing.sm),

          // Toggle descuento 10%
          AnimatedContainer(
            duration: _kNormal,
            decoration: BoxDecoration(
              color: conDescuento
                  ? AppColors.primaryPale
                  : AppColors.surface,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(
                color: conDescuento
                    ? AppColors.primary
                    : AppColors.primaryLight,
                width: conDescuento ? 1.5 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd - 1),
              child: InkWell(
                onTap: notifier.toggleDescuento,
                splashColor: AppColors.primaryLight,
                highlightColor: AppColors.primaryPale.withValues(alpha: 0.5),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                  child: Row(
                    children: [
                      Icon(
                        Icons.local_offer_rounded,
                        size: 20,
                        color: conDescuento
                            ? AppColors.primary
                            : AppColors.textMuted,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Descuento 10%',
                              style: AppTextStyles.body.copyWith(
                                fontWeight: FontWeight.w600,
                                color: conDescuento
                                    ? AppColors.primaryDark
                                    : AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              algunDescuento
                                  ? 'ahorras S/ ${ahorro.toStringAsFixed(2)}'
                                  : 'aplica 10% sobre cada perfume',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: algunDescuento
                                    ? AppColors.success
                                    : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: conDescuento,
                        onChanged: (_) => notifier.toggleDescuento(),
                        activeThumbColor: AppColors.primary,
                        activeTrackColor: AppColors.primaryLight,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: AppSpacing.sm),

          // Toggle delivery
          AnimatedContainer(
            duration: _kNormal,
            decoration: BoxDecoration(
              color: conDelivery
                  ? AppColors.primaryPale
                  : AppColors.surface,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(
                color: conDelivery
                    ? AppColors.primary
                    : AppColors.primaryLight,
                width: conDelivery ? 1.5 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd - 1),
              child: InkWell(
                onTap: notifier.toggleDelivery,
                splashColor: AppColors.primaryLight,
                highlightColor: AppColors.primaryPale.withValues(alpha: 0.5),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                  child: Row(
                children: [
                  Icon(
                    Icons.delivery_dining_rounded,
                    size: 20,
                    color: conDelivery
                        ? AppColors.primary
                        : AppColors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Incluir delivery',
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: conDelivery
                                ? AppColors.primaryDark
                                : AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          '+S/ ${montoDelivery.toStringAsFixed(2)} (solo en el mensaje al cliente)',
                          style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: conDelivery,
                    onChanged: (_) => notifier.toggleDelivery(),
                    activeThumbColor: AppColors.primary,
                    activeTrackColor: AppColors.primaryLight,
                  ),
                ],
                  ),     // Row
                ),       // Padding
              ),         // InkWell
            ),           // ClipRRect
          ),             // AnimatedContainer

          // Monto del delivery — solo visible con delivery activo
          AnimatedSize(
            duration: _kNormal,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: conDelivery
                ? Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Row(
                      children: [
                        for (final monto
                            in NuevaCotizacionState.opcionesDelivery) ...[
                          if (monto != NuevaCotizacionState.opcionesDelivery.first)
                            const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: ChoiceChip(
                              label: SizedBox(
                                width: double.infinity,
                                child: Text(
                                  'S/ ${monto.toStringAsFixed(0)}',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              selected: montoDelivery == monto,
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                notifier.setMontoDelivery(monto);
                              },
                              showCheckmark: false,
                              selectedColor: AppColors.primary,
                              backgroundColor: AppColors.surface,
                              labelStyle: AppTextStyles.body.copyWith(
                                fontWeight: FontWeight.w700,
                                color: montoDelivery == monto
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                              side: BorderSide(
                                color: montoDelivery == monto
                                    ? AppColors.primary
                                    : AppColors.primaryLight,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusXxl),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),

          const SizedBox(height: AppSpacing.sm),

          // Total — AnimatedSize porque el bloque DESCUENTO/DELIVERY
          // aparece o desaparece según los toggles de arriba; sin esto el
          // alto del resumen saltaba de golpe en vez de acompañar la
          // transición suave que ya tienen esos toggles.
          AnimatedSize(
            duration: _kNormal,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.primaryDark,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('SUBTOTAL', style: _onDarkLabel),
                    Text(
                      algunDescuento
                          ? 'S/ ${subtotalOriginal.toStringAsFixed(2)}'
                          : 'S/ ${subtotal.toStringAsFixed(2)}',
                      style: _onDarkValue.copyWith(
                        decoration: algunDescuento ? TextDecoration.lineThrough : null,
                        decorationColor: _onDarkLabel.color,
                      ),
                    ),
                  ],
                ),
                if (algunDescuento) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('DESCUENTO -10%', style: _onDarkLabel),
                      Text(
                        '-S/ ${ahorro.toStringAsFixed(2)}',
                        style: _onDarkValue.copyWith(
                            color: AppColors.successOnDark),
                      ),
                    ],
                  ),
                ],
                if (conDelivery) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('DELIVERY', style: _onDarkLabel),
                      Text(
                        'S/ ${montoDelivery.toStringAsFixed(2)}',
                        style: _onDarkValue,
                      ),
                    ],
                  ),
                  Divider(
                      color: AppColors.surface.withValues(alpha: 0.24),
                      height: AppSpacing.lg),
                ],
                const SizedBox(height: AppSpacing.xs),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('TOTAL COTIZACIÓN', style: _onDarkTotalLabel),
                    Text(
                      'S/ ${totalConDelivery.toStringAsFixed(2)}',
                      style: _onDarkTotalValue,
                    ),
                  ],
                ),
              ],
            ),
            ),
          ),

          if (error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.errorSurface,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                border: Border.all(
                    color: AppColors.error.withValues(alpha: 0.3)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline_rounded,
                      size: 16, color: AppColors.error),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      error,
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.error),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: AppSpacing.lg),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: registrando ? null : widget.onAnterior,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Editar'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: registrando || !cestaValida
                      ? null
                      : widget.onGuardar,
                  icon: registrando
                      ? const SizedBox(
                          width: 16, height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                  label: Text(
                      registrando ? 'Guardando...' : 'Enviar cotización'),
                  style: FilledButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Chip de descuento por item ───────────────────────────────────────────────

class _DescuentoChip extends StatelessWidget {
  const _DescuentoChip({required this.seleccionado, required this.onTap});
  final bool         seleccionado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: _kFast,
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: 6),
          decoration: BoxDecoration(
            color: seleccionado ? AppColors.primary : AppColors.surface,
            borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
            border: Border.all(
              color: seleccionado ? AppColors.primary : AppColors.primaryLight,
              width: seleccionado ? 1.5 : 1,
            ),
          ),
          child: Text(
            '10%',
            style: AppTextStyles.priceLabel.copyWith(
              color: seleccionado ? Colors.white : AppColors.textMuted,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
}

// ── Ticket de éxito ───────────────────────────────────────────────────────────
