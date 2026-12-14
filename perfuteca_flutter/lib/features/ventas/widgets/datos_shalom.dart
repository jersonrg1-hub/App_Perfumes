import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:perfuteca/features/ventas/widgets/envio_shalom_sheet.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Nro. de orden, código y clave guardados de un envío Shalom, cada uno con
/// botón de copiar (para cuando la clienta vuelve a preguntar la clave).
class DatosShalomLista extends StatelessWidget {
  const DatosShalomLista({super.key, required this.orden});
  final OrdenAgrupada orden;

  @override
  Widget build(BuildContext context) {
    final filas = [
      ('Nro. de orden', Icons.tag_rounded, orden.shalomOrden),
      ('Código', Icons.qr_code_rounded, orden.shalomCodigo),
      ('Clave', Icons.key_rounded, orden.shalomClave),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (etiqueta, icono, valor) in filas)
          if (valor?.trim().isNotEmpty == true)
            _FilaCopiable(
                etiqueta: etiqueta, icono: icono, valor: valor!.trim()),
      ],
    );
  }
}

class _FilaCopiable extends StatelessWidget {
  const _FilaCopiable({
    required this.etiqueta,
    required this.icono,
    required this.valor,
  });
  final String etiqueta;
  final IconData icono;
  final String valor;

  Future<void> _copiar(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: valor));
    HapticFeedback.selectionClick();
    messenger.showSnackBar(SnackBar(
      content: Text('$etiqueta copiado: $valor'),
      duration: const Duration(seconds: 2),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => _copiar(context),
      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          children: [
            Icon(icono, size: 16, color: AppColors.primaryDark),
            const SizedBox(width: AppSpacing.sm),
            Text('$etiqueta: ', style: AppTextStyles.bodySmall),
            Expanded(
              child: Text(
                valor,
                style: AppTextStyles.body.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
            ),
            const Icon(Icons.copy_rounded,
                size: 16, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}

/// Diálogo con los datos Shalom de [orden] para copiarlos, y acceso a
/// reenviar el comprobante completo.
Future<void> mostrarDatosShalom(
    BuildContext context, OrdenAgrupada orden) async {
  final reenviar = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Shalom · #${orden.idCompra}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DatosShalomLista(orden: orden),
          const SizedBox(height: AppSpacing.sm),
          const Text('Toca un dato para copiarlo.',
              style: AppTextStyles.bodySmall),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cerrar'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(ctx, true),
          icon: const Icon(Icons.send_rounded, size: 16),
          label: const Text('Reenviar'),
        ),
      ],
    ),
  );
  if (reenviar == true && context.mounted) {
    await mostrarEnvioShalom(context, orden: orden);
  }
}
