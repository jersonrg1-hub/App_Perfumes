import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Abre el sheet para corregir nombre y dirección de una orden. Solo esos
/// dos campos son editables (decisión de producto: precios, ítems y estado
/// no se tocan desde la app).
Future<void> mostrarEditarDatosVenta(BuildContext context, OrdenAgrupada orden) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSpacing.radiusLg),
      ),
    ),
    builder: (_) => EditarDatosVentaSheet(orden: orden),
  );
}

class EditarDatosVentaSheet extends ConsumerStatefulWidget {
  const EditarDatosVentaSheet({super.key, required this.orden});
  final OrdenAgrupada orden;

  @override
  ConsumerState<EditarDatosVentaSheet> createState() =>
      _EditarDatosVentaSheetState();
}

class _EditarDatosVentaSheetState extends ConsumerState<EditarDatosVentaSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _comprador = TextEditingController(text: widget.orden.comprador ?? '');
  late final _direccion = TextEditingController(text: widget.orden.direccion ?? '');
  bool _guardando = false;

  @override
  void dispose() {
    _comprador.dispose();
    _direccion.dispose();
    super.dispose();
  }

  String? _requerido(String? v) =>
      (v == null || v.trim().isEmpty) ? 'No puede quedar vacío' : null;

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _guardando = true);

    final ok = await ref.read(edicionVentaProvider.notifier).guardar(
          orden: widget.orden,
          comprador: _comprador.text,
          direccion: _direccion.text,
        );
    if (!mounted) return;

    if (ok) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(
        content: Text('Datos de #${widget.orden.idCompra} actualizados'),
      ));
    } else {
      setState(() => _guardando = false);
      messenger.showSnackBar(const SnackBar(
        content: Text('No se pudieron guardar los cambios'),
        backgroundColor: AppColors.error,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Editar pedido #${widget.orden.idCompra}',
                style: AppTextStyles.heading2),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'Solo se pueden corregir el nombre y la dirección.',
              style: AppTextStyles.bodySmall,
            ),
            const SizedBox(height: AppSpacing.lg),
            TextFormField(
              controller: _comprador,
              enabled: !_guardando,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Nombre del cliente',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
              validator: _requerido,
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _direccion,
              enabled: !_guardando,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _guardar(),
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Dirección',
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
              validator: _requerido,
            ),
            const SizedBox(height: AppSpacing.xl),
            FilledButton.icon(
              onPressed: _guardando ? null : _guardar,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              ),
              icon: _guardando
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: AppColors.surface),
                    )
                  : const Icon(Icons.check_rounded, size: 18),
              label: Text(_guardando ? 'Guardando…' : 'Guardar cambios'),
            ),
          ],
        ),
      ),
    );
  }
}
