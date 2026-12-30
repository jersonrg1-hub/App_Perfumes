part of '../tanda_shalom_pro_screen.dart';

/// Un envío: foto, venta, orden/código, agencia y su botón (reintentar,
/// enviar, reenviar).
class _FilaEnvio extends StatelessWidget {
  const _FilaEnvio({
    required this.fila,
    required this.repetida,
    required this.ocupado,
    required this.onFoto,
    required this.onVenta,
    required this.onQuitar,
    required this.onReintentar,
    required this.onEnviar,
  });

  final FilaTandaPro fila;
  final VoidCallback onQuitar;

  /// Su venta está también en otro envío.
  final bool repetida;
  final bool ocupado;
  final VoidCallback onFoto;
  final VoidCallback onVenta;
  final VoidCallback onReintentar;
  final VoidCallback onEnviar;

  /// N° de otro comprobante que la venta elegida ya tenía (se reemplaza al
  /// guardar), o null.
  String? get _reemplaza {
    if (!fila.editable) return null;
    final otra = fila.venta?.shalomOrden?.trim() ?? '';
    return otra.isEmpty || otra == fila.orden ? null : otra;
  }

  @override
  Widget build(BuildContext context) {
    final f = fila;
    final e = f.envio;
    final v = f.venta;
    final agencia = agenciaDeShalomPro(e.destino);
    final (textoVenta, colorVenta) = switch (v) {
      null => ('Elige la venta', AppColors.warning),
      _ when repetida => (
          '#${v.idCompra} ${v.comprador ?? ''} · está en otro envío',
          AppColors.error
        ),
      _ when f.dudosa => (
          '¿#${v.idCompra} ${v.comprador ?? ''}? revisa',
          AppColors.warning
        ),
      _ => ('→ #${v.idCompra} ${v.comprador ?? ''}', AppColors.primaryDark),
    };

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _FotoChica(ruta: f.foto, onTap: ocupado ? null : onFoto),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.nombre.isEmpty ? 'Sin nombre' : e.nombre,
                        style: AppTextStyles.body
                            .copyWith(fontWeight: FontWeight.w600),
                      ),
                      InkWell(
                        onTap: f.editable && !ocupado ? onVenta : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.xs),
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  textoVenta.trim(),
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: colorVenta,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (f.editable)
                                const Icon(Icons.arrow_drop_down_rounded,
                                    size: 18, color: AppColors.textMuted),
                            ],
                          ),
                        ),
                      ),
                      Text(
                        'Orden ${e.orden} · Cód. ${e.codigo}',
                        style: AppTextStyles.bodySmall
                            .copyWith(color: AppColors.textFaint),
                      ),
                      if (agencia != null)
                        Text(
                          agencia,
                          style: AppTextStyles.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (_reemplaza case final otra?)
                        Text(
                          'Ya tenía el comprobante N° $otra: se reemplaza',
                          style: AppTextStyles.bodySmall
                              .copyWith(color: AppColors.warning),
                        ),
                    ],
                  ),
                ),
                if (f.editable)
                  IconButton(
                    tooltip: 'Quitar de esta tanda',
                    visualDensity: VisualDensity.compact,
                    onPressed: ocupado ? null : onQuitar,
                    icon: const Icon(Icons.close_rounded,
                        size: 18, color: AppColors.textMuted),
                  ),
              ],
            ),
            if (f.error case final err?) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(err,
                  style: AppTextStyles.bodySmall
                      .copyWith(color: AppColors.error)),
            ],
            const SizedBox(height: AppSpacing.sm),
            _Accion(
              fila: f,
              ocupado: ocupado,
              onReintentar: onReintentar,
              onEnviar: onEnviar,
            ),
          ],
        ),
      ),
    );
  }
}

class _Accion extends StatelessWidget {
  const _Accion({
    required this.fila,
    required this.ocupado,
    required this.onReintentar,
    required this.onEnviar,
  });

  final FilaTandaPro fila;
  final bool ocupado;
  final VoidCallback onReintentar;
  final VoidCallback onEnviar;

  @override
  Widget build(BuildContext context) {
    final f = fila;
    switch (f.estado) {
      case EstadoFilaPro.porGuardar:
        return Text(
          f.foto == null ? 'Sin foto todavía' : 'Listo para guardar',
          style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
        );
      case EstadoFilaPro.guardando:
        return const LinearProgressIndicator(color: AppColors.primary);
      case EstadoFilaPro.error:
        return Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            onPressed: ocupado ? null : onReintentar,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(f.repetida != null ? 'Guardar igual…' : 'Reintentar'),
          ),
        );
      case EstadoFilaPro.guardada:
        return Row(
          children: [
            Icon(
              f.enviada ? Icons.done_all_rounded : Icons.check_rounded,
              size: 18,
              color: AppColors.success,
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                f.enviada
                    ? 'Enviado'
                    : f.foto == null
                        ? 'Guardado · sin foto: va solo el mensaje'
                        : 'Guardado',
                style:
                    AppTextStyles.bodySmall.copyWith(color: AppColors.success),
              ),
            ),
            f.enviada
                ? OutlinedButton.icon(
                    onPressed: onEnviar,
                    icon: const Icon(Icons.share_outlined, size: 18),
                    label: const Text('Reenviar'),
                  )
                : FilledButton.icon(
                    onPressed: onEnviar,
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text('Enviar'),
                  ),
          ],
        );
    }
  }
}

/// Miniatura cuadrada de la foto del voucher (o un hueco para ponerla).
class _FotoChica extends StatelessWidget {
  const _FotoChica({required this.ruta, required this.onTap});
  final String? ruta;
  final VoidCallback? onTap;

  static const _lado = 64.0;

  /// Ancho al que se decodifica la miniatura (3x el lado).
  static const anchoCache = 192;

  @override
  Widget build(BuildContext context) {
    final r = ruta;
    return Semantics(
      button: true,
      label: r == null ? 'Poner foto del voucher' : 'Foto del voucher',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          child: Container(
            width: _lado,
            height: _lado,
            color: AppColors.surfaceVariant,
            child: r == null
                ? const Icon(Icons.add_a_photo_outlined,
                    color: AppColors.textMuted)
                : Image.file(
                    File(r),
                    fit: BoxFit.cover,
                    cacheWidth: anchoCache,
                    errorBuilder: (_, __, ___) => const Icon(
                        Icons.broken_image_outlined,
                        color: AppColors.textMuted),
                  ),
          ),
        ),
      ),
    );
  }
}

/// "¿De quién es este voucher?": la foto y los envíos que aún se pueden
/// cambiar. Devuelve la orden elegida, o null para descartarla.
class _DeQuienEs extends StatelessWidget {
  const _DeQuienEs({required this.ruta, required this.filas});
  final String ruta;
  final List<FilaTandaPro> filas;

  @override
  Widget build(BuildContext context) {
    final abiertas = [
      ...filas.where((f) => f.editable && f.foto == null),
      ...filas.where((f) => f.editable && f.foto != null),
    ];
    return AlertDialog(
      title: const Text('¿De quién es este voucher?'),
      contentPadding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(
          shrinkWrap: true,
          children: [
            GestureDetector(
              onTap: () => verFotoComprobante(context, ruta),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                child: Container(
                  height: 180,
                  color: AppColors.surfaceVariant,
                  child: Image.file(File(ruta), fit: BoxFit.contain),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text(
                'Su Nro. de orden no se leyó bien o no es de ninguno de estos '
                'envíos. Toca la foto para verla grande.',
                style: AppTextStyles.bodySmall),
            for (final f in abiertas)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(f.envio.nombre.isEmpty
                    ? 'Orden ${f.orden}'
                    : f.envio.nombre),
                subtitle: Text(
                  'Orden ${f.orden}'
                  '${f.foto != null ? ' · ya tiene foto' : ''}',
                  style: AppTextStyles.bodySmall,
                ),
                onTap: () => Navigator.of(context).pop(f.orden),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Descartar foto'),
        ),
      ],
    );
  }
}

/// Elegir la venta de un envío entre las pendientes de Shalom, de la más a
/// la menos parecida.
class _ElegirVenta extends StatelessWidget {
  const _ElegirVenta({
    required this.envio,
    required this.candidatas,
    required this.enOtros,
  });
  final EnvioShalomPro envio;
  final List<CandidataShalom> candidatas;

  /// idCompra ya elegidos para otros envíos de la tanda.
  final Set<String> enOtros;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Venta de ${envio.nombre.isEmpty ? envio.orden : envio.nombre}',
              style: AppTextStyles.heading2),
          const SizedBox(height: AppSpacing.md),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final c in candidatas)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      c.esProbable
                          ? Icons.check_circle_outline_rounded
                          : Icons.receipt_long_outlined,
                      color: c.esProbable
                          ? AppColors.success
                          : AppColors.textMuted,
                    ),
                    title: Text(
                        '#${c.orden.idCompra} · ${c.orden.comprador ?? '—'}'),
                    subtitle: Text(
                      [
                        if ((c.orden.direccion ?? '').isNotEmpty)
                          c.orden.direccion!,
                        if (enOtros.contains(c.orden.idCompra))
                          'en otro envío',
                        if (c.orden.tieneDatosShalom) 'ya tiene comprobante',
                      ].join(' · '),
                      style: AppTextStyles.bodySmall,
                    ),
                    onTap: () => Navigator.of(context).pop(c.orden),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
