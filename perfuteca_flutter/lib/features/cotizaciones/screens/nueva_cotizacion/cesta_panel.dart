part of '../nueva_cotizacion_screen.dart';

class _CestaPanel extends StatefulWidget {
  const _CestaPanel({
    required this.cesta,
    required this.total,
    required this.onQuitar,
    this.indicesConDescuento = const {},
  });
  final List<ItemCesta>    cesta;
  final double             total;
  final void Function(int) onQuitar;
  final Set<int>           indicesConDescuento;

  @override
  State<_CestaPanel> createState() => _CestaPanelState();
}

class _CestaPanelState extends State<_CestaPanel> {
  bool _expandido = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _kNormal,
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
      decoration: BoxDecoration(
        color: _expandido ? AppColors.surface : AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: _expandido ? AppColors.primary : AppColors.primaryLight,
          width: _expandido ? 1.5 : 1,
        ),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _expandido = !_expandido),
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Row(
                children: [
                  const Icon(Icons.shopping_bag_outlined,
                      size: 16, color: AppColors.primary),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '${widget.cesta.length} ítem${widget.cesta.length != 1 ? 's' : ''} seleccionado${widget.cesta.length != 1 ? 's' : ''}',
                    style: AppTextStyles.body
                        .copyWith(color: AppColors.primaryDark),
                  ),
                  const Spacer(),
                  Text(
                    'S/ ${widget.total.toStringAsFixed(2)}',
                    style: AppTextStyles.price
                        .copyWith(fontSize: 14, color: AppColors.primaryDark),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  AnimatedRotation(
                    turns: _expandido ? 0.5 : 0,
                    duration: _kNormal,
                    child: const Icon(Icons.expand_more_rounded,
                        size: 18, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
          if (_expandido) ...[
            const Divider(height: 1),
            ...widget.cesta.asMap().entries.map((e) => Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md, AppSpacing.sm, AppSpacing.sm, 0),
                  child: Row(
                    children: [
                      Container(
                        width: 28, height: 20,
                        decoration: BoxDecoration(
                          color: AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Center(
                          child: Text(
                            '${e.value.ml}ml',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          e.value.perfume.nombre,
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Builder(builder: (context) {
                        final conDescuento =
                            widget.indicesConDescuento.contains(e.key);
                        final precioMostrado = conDescuento
                            ? precioConDescuento(e.value.precio)
                            : e.value.precio;
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (conDescuento) ...[
                              Text(
                                'S/ ${e.value.precio.toStringAsFixed(2)}',
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textMuted,
                                  decoration: TextDecoration.lineThrough,
                                  fontSize: 10,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              'S/ ${precioMostrado.toStringAsFixed(2)}',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: conDescuento
                                    ? AppColors.success
                                    : AppColors.primaryDark,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        );
                      }),
                      IconButton(
                        icon: const Icon(Icons.close_rounded,
                            size: 16, color: AppColors.error),
                        onPressed: () => widget.onQuitar(e.key),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                            minWidth: 32, minHeight: 32),
                      ),
                    ],
                  ),
                )),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}

// ── Ticket de recibo (F: más compacto, ID prominente) ────────────────────────

// bodySmall con interlineado reducido (1.4 → 1.2) — el recibo es denso a
// propósito, el 1.4 de bodySmall agregaba ~3px por fila.
final _receiptText = AppTextStyles.bodySmall.copyWith(height: 1.2);

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({
    required this.idCotizacion,
    required this.celular,
    this.alias,
    required this.cesta,
    required this.costoDelivery,
    required this.total,
    this.indicesConDescuento = const {},
  });
  final String          idCotizacion;
  final String          celular;
  final String?         alias;
  final List<ItemCesta> cesta;
  // 0 = sin delivery
  final double          costoDelivery;
  final double          total;
  final Set<int>        indicesConDescuento;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        boxShadow: [
          BoxShadow(color: AppColors.shadowColor, blurRadius: 20, offset: Offset(0, 6)),
          BoxShadow(color: AppColors.shadowColor, blurRadius: 4,  offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        children: [
          const _PerforatedEdge(),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
            child: Column(
              children: [
                // cabecera con icono + ID badge prominente con fondo primary
                Row(
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.local_florist_rounded,
                            size: 13, color: AppColors.primary),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          'PERFUTECA',
                          style: AppTextStyles.heading2.copyWith(
                            color: AppColors.primaryDark,
                            letterSpacing: 2,
                            height: 1,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    // ID badge fondo primary, texto claro — más visible
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusSm),
                      ),
                      child: Text(
                        idCotizacion,
                        style: _receiptText.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.surface,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                // Celular o alias — lo que se haya guardado
                Row(
                  children: [
                    Icon(
                      celular.isNotEmpty
                          ? Icons.phone_outlined
                          : Icons.alternate_email_rounded,
                      size: 12, color: AppColors.textMuted,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      celular.isNotEmpty
                          ? celular
                          : '@${_sinArroba(alias ?? '')}',
                      style: _receiptText.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                const _DashedDivider(),
                const SizedBox(height: AppSpacing.sm),
                // items más compactos (bottom: 5 en vez de 8)
                ...cesta.asMap().entries.map((e) {
                  final i = e.value;
                  final conDescuento = indicesConDescuento.contains(e.key);
                  final precioMostrado =
                      conDescuento ? precioConDescuento(i.precio) : i.precio;
                  return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Row(
                    children: [
                      const Icon(Icons.local_florist_outlined,
                          size: 10, color: AppColors.primary),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          '${i.perfume.nombre}  ${i.ml}ml',
                          style: _receiptText.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (conDescuento) ...[
                        Text(
                          'S/ ${i.precio.toStringAsFixed(2)}',
                          style: _receiptText.copyWith(
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                      ],
                      Text(
                        'S/ ${precioMostrado.toStringAsFixed(2)}',
                        style: _receiptText.copyWith(
                          fontWeight: FontWeight.w700,
                          color: conDescuento
                              ? AppColors.success
                              : AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  );
                }),
                if (costoDelivery > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Row(
                      children: [
                        const Icon(Icons.delivery_dining_rounded,
                            size: 10, color: AppColors.textMuted),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            'Delivery',
                            style: _receiptText.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Text(
                          '+ S/ ${costoDelivery.toStringAsFixed(2)}',
                          style: _receiptText.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                const _DashedDivider(),
                const SizedBox(height: AppSpacing.sm),
                // total más impactante con alineación clara
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'TOTAL',
                      style: AppTextStyles.notasLabel.copyWith(
                        color: AppColors.textMuted,
                        letterSpacing: 2,
                      ),
                    ),
                    Text(
                      'S/ ${total.toStringAsFixed(2)}',
                      style: AppTextStyles.metricValueLg.copyWith(height: 1),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
            ),
          ),
          const _PerforatedEdge(),
        ],
      ),
    );
  }
}

class _PerforatedEdge extends StatelessWidget {
  const _PerforatedEdge();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, constraints) {
          final count = (constraints.maxWidth / 16).floor();
          return SizedBox(
            height: 10,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                count,
                (_) => Container(
                  width: 10, height: 10,
                  decoration: const BoxDecoration(
                    color: AppColors.background,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class _DashedDivider extends StatelessWidget {
  const _DashedDivider();

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 1,
        width: double.infinity,
        child: CustomPaint(painter: _DashedLinePainter()),
      );
}

class _DashedLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.primaryLight
      ..strokeWidth = 1.2;
    double x = 0;
    const dashWidth = 5.0;
    const gapWidth  = 4.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(x + dashWidth, 0), paint);
      x += dashWidth + gapWidth;
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter _) => false;
}
