part of '../nueva_cotizacion_screen.dart';

class _TicketExito extends StatefulWidget {
  const _TicketExito({
    required this.idCotizacion,
    required this.celular,
    required this.alias,
    required this.total,
    required this.cesta,
    required this.costoDelivery,
    required this.indicesConDescuento,
    required this.onNueva,
  });
  final String          idCotizacion;
  final String          celular;
  final String?         alias;
  final double          total;
  final List<ItemCesta> cesta;
  // 0 = sin delivery
  final double          costoDelivery;
  final Set<int>        indicesConDescuento;
  final VoidCallback    onNueva;

  @override
  State<_TicketExito> createState() => _TicketExitoState();
}

class _TicketExitoState extends State<_TicketExito>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double>   _scale;
  late final Animation<double>   _fade;

  @override
  void initState() {
    super.initState();
    _ctrl  = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
    _scale = CurvedAnimation(parent: _ctrl, curve: Curves.elasticOut);
    _fade  = CurvedAnimation(parent: _ctrl, curve: Curves.easeIn);
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _abrirWhatsApp() async {
    const sep = '────────────────────';
    const numeros = ['1️⃣', '2️⃣', '3️⃣', '4️⃣', '5️⃣', '6️⃣', '7️⃣', '8️⃣', '9️⃣', '🔟'];
    final bloques = <String>[];
    var ahorroTotal = 0.0;
    for (var idx = 0; idx < widget.cesta.length; idx++) {
      final i = widget.cesta[idx];
      final nombreCompleto = '${i.perfume.marca} ${i.perfume.nombre}'.trim();
      final tieneDescuento = widget.indicesConDescuento.contains(idx);
      final precioMostrado =
          tieneDescuento ? precioConDescuento(i.precio) : i.precio;
      if (tieneDescuento) ahorroTotal += i.precio - precioMostrado;
      final precioLine = tieneDescuento
          ? '~S/ ${i.precio.toStringAsFixed(2)}~  ➡️ *S/ ${precioMostrado.toStringAsFixed(2)}*'
          : '*S/ ${precioMostrado.toStringAsFixed(2)}*';
      final numero = idx < numeros.length ? numeros[idx] : '*${idx + 1}.*';
      bloques.add(
        '$numero 🌸 *$nombreCompleto*\n'
        '     📏 ${i.ml}ml  ·  💰 $precioLine',
      );
    }
    final descuentoLine = widget.indicesConDescuento.isNotEmpty
        ? '🎉 *Descuento 10%* — ahorras S/ ${ahorroTotal.toStringAsFixed(2)}\n'
        : '';
    final deliveryLine = widget.costoDelivery > 0
        ? '🛵 Delivery: +S/ ${widget.costoDelivery.toStringAsFixed(2)}\n'
        : '';
    final texto =
        '✨ *Tu cotización — Perfuteca* ✨\n$sep\n\n'
        '${bloques.join('\n\n')}\n\n'
        '$sep\n$descuentoLine$deliveryLine'
        '💰 *Total: S/ ${widget.total.toStringAsFixed(2)}*\n$sep\n\n'
        '_Si confirmas, te envío los datos de Yape para que puedas apartar 💛_';
    final numero = widget.celular.replaceAll(RegExp(r'\D'), '');
    try {
      await abrirWhatsAppBusiness(celular: numero, alias: widget.alias, mensaje: texto);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo abrir WhatsApp'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: FadeTransition(
        opacity: _fade,
        child: Column(
          children: [
            const SizedBox(height: AppSpacing.xl),
            ScaleTransition(
              scale: _scale,
              child: Container(
                width: 80, height: 80,
                decoration: BoxDecoration(
                  color: AppColors.success,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.success.withValues(alpha: 0.35),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(Icons.check_rounded,
                    color: Colors.white, size: 44),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              '¡Cotización enviada!',
              style: AppTextStyles.heading2,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            _ReceiptCard(
              idCotizacion: widget.idCotizacion,
              celular:      widget.celular,
              alias:        widget.alias,
              cesta:        widget.cesta,
              costoDelivery: widget.costoDelivery,
              total:        widget.total,
              indicesConDescuento: widget.indicesConDescuento,
            ),
            const SizedBox(height: AppSpacing.lg),
            // Enviar es lo siguiente que se hace casi siempre tras guardar —
            // acción primaria (rellena). "Nueva cotización" queda secundaria.
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _abrirWhatsApp,
                icon: const Icon(Icons.send_rounded, size: 18),
                label: const Text('Enviar por WhatsApp'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.whatsappDark,
                  foregroundColor: AppColors.surface,
                  padding:
                      const EdgeInsets.symmetric(vertical: AppSpacing.md),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: widget.onNueva,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Nueva cotización'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primaryDark,
                  side: const BorderSide(color: AppColors.primary),
                  padding:
                      const EdgeInsets.symmetric(vertical: AppSpacing.md),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Panel expandible de cesta ─────────────────────────────────────────────────
