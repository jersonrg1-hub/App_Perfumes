// Diálogo de éxito tras convertir una cotización en venta, con el botón
// "Enviar pedido a comunidad". Deliberadamente fuera del árbol de la card:
// usa el context del Navigator del tab, no el de la card, para no depender de
// que la card siga montada ni de que ListView.builder haya conservado su
// posición/estado tras el reorden de la lista al invalidar los providers.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/whatsapp_launcher.dart';
import 'package:perfuteca/features/cotizaciones/providers/convertir_cotizacion_provider.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

void mostrarDialogoExitoVenta(
  BuildContext dialogContext, {
  required ProviderContainer container,
  required String idVenta,
  required String idCotizacion,
  required List<ItemCesta> cesta,
  required String comprador,
  required String celular,
  required String tipoEnvio,
  required String direccion,
  required String distrito,
  required String metodoPago,
  required String itemsStr,
  required double total,
  required bool estadoSincOkInicial,
}) {
  showDialog<void>(
    context: dialogContext,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            tooltip: 'Cerrar',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          _ExitoDialogContent(
            container:    container,
            idVenta:      idVenta,
            idCotizacion: idCotizacion,
            comprador:    comprador,
            celular:      celular,
            tipoEnvio:    tipoEnvio,
            direccion:    direccion,
            distrito:     distrito,
            metodoPago:   metodoPago,
            itemsStr:     itemsStr,
            cesta:        cesta,
            total:        total,
            estadoSincOkInicial: estadoSincOkInicial,
          ),
        ],
      ),
    ),
  );
}

// ── Contenido del diálogo de éxito ─────────────────────────────────────────────
// State propio, independiente de CotizacionConvertirCard — así "Reintentar"
// sincronizar el estado funciona incluso si la card de la lista ya no existe.

class _ExitoDialogContent extends StatefulWidget {
  const _ExitoDialogContent({
    required this.container,
    required this.idVenta,
    required this.idCotizacion,
    required this.comprador,
    required this.celular,
    required this.tipoEnvio,
    required this.direccion,
    required this.distrito,
    required this.metodoPago,
    required this.itemsStr,
    required this.cesta,
    required this.total,
    required this.estadoSincOkInicial,
  });
  final ProviderContainer container;
  final String            idVenta;
  final String            idCotizacion;
  final String            comprador;
  final String            celular;
  final String            tipoEnvio;
  final String            direccion;
  final String            distrito;
  final String            metodoPago;
  final String            itemsStr;
  final List<ItemCesta>   cesta;
  final double            total;
  final bool              estadoSincOkInicial;

  @override
  State<_ExitoDialogContent> createState() => _ExitoDialogContentState();
}

class _ExitoDialogContentState extends State<_ExitoDialogContent> {
  late bool _estadoSincOk  = widget.estadoSincOkInicial;
  bool      _sincronizando = false;

  Future<void> _reintentar() async {
    setState(() => _sincronizando = true);
    final ok = await marcarCotizacionAceptada(
        widget.container, widget.idCotizacion);
    if (!mounted) return;
    setState(() { _sincronizando = false; _estadoSincOk = ok; });
  }

  @override
  Widget build(BuildContext context) => _CartaExito(
        idVenta:      widget.idVenta,
        idCotizacion: widget.idCotizacion,
        comprador:    widget.comprador,
        celular:      widget.celular,
        tipoEnvio:    widget.tipoEnvio,
        direccion:    widget.direccion,
        distrito:     widget.distrito,
        metodoPago:   widget.metodoPago,
        itemsStr:     widget.itemsStr,
        cesta:        widget.cesta,
        total:        widget.total,
        sincronizando: _sincronizando,
        estadoSincOk:  _estadoSincOk,
        onReintentarSinc: _reintentar,
      );
}

// ── Carta de éxito ────────────────────────────────────────────────────────────

class _CartaExito extends StatelessWidget {
  const _CartaExito({
    required this.idVenta,
    required this.idCotizacion,
    required this.comprador,
    required this.celular,
    required this.tipoEnvio,
    required this.direccion,
    required this.distrito,
    required this.metodoPago,
    required this.itemsStr,
    required this.cesta,
    required this.total,
    required this.sincronizando,
    required this.estadoSincOk,
    required this.onReintentarSinc,
  });
  final String         idVenta;
  final String         idCotizacion;
  final String         comprador;
  final String         celular;
  final String         tipoEnvio;
  final String         direccion;
  final String         distrito;
  final String         metodoPago;
  final String         itemsStr;
  final List<ItemCesta> cesta;
  final double         total;
  final bool           sincronizando;
  final bool           estadoSincOk;
  final Future<void> Function() onReintentarSinc;

  Future<void> _enviarComunidad() => abrirWhatsAppBusiness(
        mensaje: mensajePedidoComunidad(
          idVenta:    idVenta,
          comprador:  comprador,
          celular:    celular,
          tipoEnvio:  tipoEnvio,
          direccion:  direccion,
          distrito:   distrito,
          metodoPago: metodoPago,
          cesta:      cesta,
          total:      total,
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.successSurface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border:
              Border.all(color: AppColors.stockOk.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.check_circle_rounded,
                  color: AppColors.stockOk, size: 22),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('¡Venta registrada! · $idVenta',
                        style: AppTextStyles.bodySmall.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.stockOk)),
                    Text('Cotización $idCotizacion convertida',
                        style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textMuted, fontSize: 11)),
                  ],
                ),
              ),
            ]),
            if (sincronizando) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(children: [
                const SizedBox(
                  width: 13, height: 13,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: AppColors.textMuted),
                ),
                const SizedBox(width: 6),
                Text('Marcando cotización como aceptada...',
                    style: AppTextStyles.bodySmall
                        .copyWith(color: AppColors.textMuted, fontSize: 11)),
              ]),
            ] else if (!estadoSincOk) ...[
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.errorSurface,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                ),
                child: Row(children: [
                  const Icon(Icons.warning_amber_rounded,
                      size: 14, color: AppColors.error),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Venta OK, pero no se pudo marcar $idCotizacion como aceptada.',
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.error, fontSize: 11),
                    ),
                  ),
                  TextButton(
                    onPressed: onReintentarSinc,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 0),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Reintentar', style: TextStyle(fontSize: 11)),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _enviarComunidad,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.whatsappDark,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                icon: const Icon(Icons.send_rounded, size: 16),
                label: const Text('Enviar pedido a comunidad',
                    style: TextStyle(fontSize: 13)),
              ),
            ),
          ],
        ),
      );
}
