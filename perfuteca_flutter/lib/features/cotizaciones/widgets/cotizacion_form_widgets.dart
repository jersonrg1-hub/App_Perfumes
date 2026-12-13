// Widgets del formulario de conversión cotización → venta. Sin lógica de
// negocio: solo presentación; el estado vive en CotizacionConvertirCard.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

// ── Confirmación inline ───────────────────────────────────────────────────────

class ConfirmacionInline extends StatelessWidget {
  const ConfirmacionInline({
    super.key,
    required this.comprador,
    required this.celular,
    required this.tipoEnvio,
    required this.direccion,
    required this.distrito,
    required this.metodoPago,
    required this.total,
    required this.botonKey,
    required this.registrando,
    required this.error,
    required this.onEditar,
    required this.onConfirmar,
  });
  final String      comprador;
  final String      celular;
  final String      tipoEnvio;
  final String      direccion;
  final String      distrito;
  final String      metodoPago;
  final double?     total;
  final GlobalKey   botonKey;
  final bool        registrando;
  final String?     error;
  final VoidCallback onEditar;
  final VoidCallback onConfirmar;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.receipt_long_rounded,
                  size: 14, color: AppColors.primary),
              const SizedBox(width: 4),
              Text('Confirma antes de registrar',
                  style: AppTextStyles.notasLabel
                      .copyWith(color: AppColors.primary, fontSize: 12)),
            ]),
            const SizedBox(height: AppSpacing.md),
            ResumenFila('Cliente',   comprador),
            ResumenFila('Celular',   celular),
            ResumenFila('Envío',     tipoEnvio),
            ResumenFila('Dirección', direccion),
            if (distrito.isNotEmpty) ResumenFila('Distrito', distrito),
            ResumenFila('Pago',      metodoPago),
            if (total != null) ...[
              const Divider(height: 20, color: AppColors.primaryLight),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('TOTAL',
                      style: AppTextStyles.notasLabel
                          .copyWith(color: AppColors.textMuted)),
                  Text('S/ ${total!.toStringAsFixed(2)}',
                      style: AppTextStyles.price
                          .copyWith(color: AppColors.primaryDark, fontSize: 16)),
                ],
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.errorSurface,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  border:
                      Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                ),
                child: Text(error!,
                    style: AppTextStyles.bodySmall
                        .copyWith(color: AppColors.error)),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Row(key: botonKey, children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: registrando ? null : onEditar,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textMuted,
                    side:
                        const BorderSide(color: AppColors.primaryLight),
                  ),
                  child: const Text('Editar'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: registrando ? null : onConfirmar,
                  icon: registrando
                      ? const SizedBox(
                          width: 14, height: 14,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.check_circle_rounded, size: 16),
                  label:
                      Text(registrando ? 'Registrando...' : 'Confirmar venta'),
                ),
              ),
            ]),
          ],
        ),
      );
}

// ── Botón "Revisar pedido" con micro-shift de ícono en press ─────────────────

class BotonRevisarPedido extends StatefulWidget {
  const BotonRevisarPedido({
    super.key,
    required this.habilitado,
    required this.onPressed,
  });
  final bool         habilitado;
  final VoidCallback onPressed;

  @override
  State<BotonRevisarPedido> createState() => _BotonRevisarPedidoState();
}

class _BotonRevisarPedidoState extends State<BotonRevisarPedido> {
  bool _presionando = false;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: widget.habilitado ? widget.onPressed : null,
        style: FilledButton.styleFrom(padding: EdgeInsets.zero),
        child: Listener(
          onPointerDown: (_) => setState(() => _presionando = true),
          onPointerUp: (_) => setState(() => _presionando = false),
          onPointerCancel: (_) => setState(() => _presionando = false),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Revisar pedido'),
                const SizedBox(width: 6),
                AnimatedSlide(
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOutCubic,
                  offset: _presionando ? const Offset(0.3, 0) : Offset.zero,
                  child: const Icon(Icons.arrow_forward_rounded, size: 16),
                ),
              ],
            ),
          ),
        ),
      );
}

// ── Pill de estado (esperando / aceptada) ─────────────────────────────────────

class EstadoPill extends StatefulWidget {
  const EstadoPill({super.key, required this.aceptada});
  final bool aceptada;

  @override
  State<EstadoPill> createState() => _EstadoPillState();
}

class _EstadoPillState extends State<EstadoPill> {
  // Solo re-dispara el bote elástico cuando aceptada cambia de verdad — no
  // en cada rebuild del ListView (scroll/reorder), que antes lo hacía
  // rebotar sin que el estado real hubiera cambiado.
  int _bounceKey = 0;

  @override
  void didUpdateWidget(covariant EstadoPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.aceptada != widget.aceptada) {
      setState(() => _bounceKey++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final aceptada   = widget.aceptada;
    final color      = aceptada ? AppColors.stockOk : AppColors.goldDark;
    final background = aceptada ? AppColors.successSurface : AppColors.goldLight;
    final icon       = aceptada ? Icons.check_circle_rounded : Icons.schedule_rounded;
    final label       = aceptada ? 'Aceptada' : 'Esperando';

    return TweenAnimationBuilder<double>(
      key: ValueKey(_bounceKey),
      tween: Tween(begin: 0.6, end: 1.0),
      duration: const Duration(milliseconds: 350),
      curve: Curves.elasticOut,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(AppSpacing.radiusXxl),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: AppTextStyles.priceLabel.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CotizacionFieldLabel extends StatelessWidget {
  const CotizacionFieldLabel(this.text, this.icon, {super.key});
  final String   text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: 4),
        child: Row(children: [
          Icon(icon, size: 13, color: AppColors.primary),
          const SizedBox(width: 5),
          Text(text,
              style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  fontSize: 12)),
        ]),
      );
}

class CotizacionField extends StatelessWidget {
  const CotizacionField({
    super.key,
    required this.controller,
    required this.hint,
    this.capitalization = TextCapitalization.none,
    this.keyboardType,
    this.maxLength,
    this.inputFormatters,
    this.onChanged,
  });
  final TextEditingController controller;
  final String                hint;
  final TextCapitalization    capitalization;
  final ValueChanged<String>?       onChanged;
  final TextInputType?              keyboardType;
  final int?                        maxLength;
  final List<TextInputFormatter>?   inputFormatters;

  @override
  Widget build(BuildContext context) => Semantics(
        label: hint,
        textField: true,
        child: TextField(
          controller:         controller,
          textCapitalization: capitalization,
          keyboardType:       keyboardType,
          maxLength:          maxLength,
          inputFormatters:    inputFormatters,
          onChanged:          onChanged,
          decoration: InputDecoration(
            counterText: maxLength != null ? '' : null,
            hintText:  hint,
            hintStyle: AppTextStyles.bodySmall,
            filled:    true,
            fillColor: AppColors.background,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              borderSide:
                  const BorderSide(color: AppColors.primaryLight),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              borderSide:
                  const BorderSide(color: AppColors.primaryLight),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              borderSide:
                  const BorderSide(color: AppColors.primary, width: 1.5),
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
      );
}

class Chips extends StatefulWidget {
  const Chips({
    super.key,
    required this.opciones,
    required this.valor,
    required this.onSelect,
  });
  final List<String>         opciones;
  final String               valor;
  final ValueChanged<String> onSelect;

  @override
  State<Chips> createState() => _ChipsState();
}

class _ChipsState extends State<Chips> {
  String? _pulsando;

  void _onTap(String op) {
    setState(() => _pulsando = op);
    widget.onSelect(op);
    Future.delayed(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => _pulsando = null);
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: widget.opciones.map((op) {
            final sel    = widget.valor == op;
            final radius = BorderRadius.circular(AppSpacing.radiusSm);
            return Semantics(
              button: true,
              label: op,
              selected: sel,
              child: TweenAnimationBuilder<double>(
                tween: Tween(
                    begin: 1.0, end: _pulsando == op ? 1.08 : 1.0),
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                builder: (context, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    color: sel ? AppColors.primary : AppColors.surface,
                    borderRadius: radius,
                    border: Border.all(
                      color: sel ? AppColors.primary : AppColors.primaryLight,
                      width: sel ? 1.5 : 1,
                    ),
                  ),
                  child: InkWell(
                    onTap: () => _onTap(op),
                    borderRadius: radius,
                    splashColor: sel
                        ? AppColors.primaryDark.withValues(alpha: 0.25)
                        : AppColors.primaryLight,
                    highlightColor: Colors.transparent,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 10),
                      child: Text(op,
                          style: TextStyle(
                              fontSize:   12,
                              fontWeight: sel
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: sel
                                  ? AppColors.background
                                  : AppColors.textSecondary)),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      );
}

class CotizacionMiniResumen extends StatelessWidget {
  const CotizacionMiniResumen({super.key, required this.lineas, required this.total});
  final List<String> lineas;
  final double?       total;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.primaryPale,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...lineas.map((l) => Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 5),
                        child: Icon(Icons.local_florist_outlined,
                            size: 11, color: AppColors.primary),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(l,
                            style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w500)),
                      ),
                    ],
                  ),
                )),
            if (total != null) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: Text('Total · S/ ${total!.toStringAsFixed(2)}',
                    style: AppTextStyles.price.copyWith(
                        fontSize: 13, color: AppColors.primaryDark)),
              ),
            ],
          ],
        ),
      );
}

class ResumenFila extends StatelessWidget {
  const ResumenFila(this.label, this.valor, {super.key});
  final String label;
  final String valor;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 76,
              child: Text(
                label.toUpperCase(),
                style: AppTextStyles.notasLabel.copyWith(
                  color: AppColors.textFaint,
                  letterSpacing: 0.6,
                  fontSize: 10,
                ),
              ),
            ),
            Expanded(
              child: Text(
                valor.isNotEmpty ? valor : '—',
                style: AppTextStyles.body.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      );
}
