part of '../envio_shalom_sheet.dart';

/// Caja de aviso (fondo ámbar) del sheet.
class _Aviso extends StatelessWidget {
  const _Aviso(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.warningSurface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Text(texto, style: AppTextStyles.bodySmall),
    );
  }
}

/// Foto del comprobante a pantalla completa, con zoom: para revisar letras
/// parecidas del código.
void verFotoComprobante(BuildContext context, String ruta) {
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog.fullscreen(
      backgroundColor: AppColors.textPrimary,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 6,
              child: Center(child: Image.file(File(ruta))),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: IconButton(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded, color: AppColors.surface),
                tooltip: 'Cerrar',
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Foto del comprobante; al tocarla se abre en pantalla completa con zoom.
class _Miniatura extends StatelessWidget {
  const _Miniatura({required this.ruta});
  final String ruta;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Ampliar foto del comprobante',
      child: GestureDetector(
        onTap: () => verFotoComprobante(context, ruta),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          child: Container(
            color: AppColors.surfaceVariant,
            height: 160,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.file(File(ruta), fit: BoxFit.contain),
                Positioned(
                  right: AppSpacing.sm,
                  bottom: AppSpacing.sm,
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                    ),
                    child: const Icon(Icons.zoom_in_rounded,
                        size: 18, color: AppColors.primaryDark),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lista de pendientes Shalom, la más parecida al comprobante primero.
class _SelectorVenta extends StatelessWidget {
  const _SelectorVenta({
    required this.candidatas,
    required this.elegida,
    required this.buscada,
    required this.enabled,
    required this.onChanged,
  });
  final List<CandidataShalom> candidatas;
  final OrdenAgrupada? elegida;

  /// true si la lista ya se ordenó con un comprobante leído.
  final bool buscada;
  final bool enabled;
  final ValueChanged<OrdenAgrupada?> onChanged;

  @override
  Widget build(BuildContext context) {
    if (candidatas.isEmpty) {
      return const _Aviso('No hay pedidos Shalom pendientes de entregar.');
    }
    final sinCoincidencia = buscada && !candidatas.first.esProbable;
    // Valor = idCompra, no la OrdenAgrupada: si la lista de pendientes se
    // recarga con el sheet abierto, las instancias cambian y el Dropdown
    // fallaría por no encontrar el valor elegido entre sus ítems.
    final porId = {for (final c in candidatas) c.orden.idCompra: c.orden};
    final idElegido = porId.containsKey(elegida?.idCompra) ? elegida!.idCompra : null;
    return DropdownButtonFormField<String>(
      // Key por elegida: el valor inicial del FormField se fija al crearlo,
      // y la lectura del comprobante cambia la venta elegida desde afuera.
      key: ValueKey(idElegido),
      initialValue: idElegido,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Venta',
        prefixIcon: const Icon(Icons.receipt_long_outlined),
        helperText: sinCoincidencia
            ? 'No encontré la venta: elígela de la lista'
            : buscada
                ? 'Encontrada por nombre y agencia — revisa que sea la correcta'
                : null,
        helperMaxLines: 2,
      ),
      items: [
        for (final c in candidatas)
          DropdownMenuItem(
            value: c.orden.idCompra,
            child: Text(
              '${c.esProbable ? '✓ ' : ''}#${c.orden.idCompra} · '
              '${c.orden.comprador ?? '—'} · ${c.orden.direccion ?? ''}'
              '${c.orden.tieneDatosShalom ? ' · ya tiene comprobante' : ''}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: enabled ? (id) => onChanged(porId[id]) : null,
      validator: (v) => v == null ? 'Elige la venta' : null,
    );
  }
}
