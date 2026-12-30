part of '../agradecer_screen.dart';

/// Oculta la tarjeta, marca [valor] en el backend y ofrece Deshacer.
/// Patrón de Pendientes: container + messenger capturados ANTES del hide,
/// porque la tarjeta se desmonta en el mismo frame y su WidgetRef deja
/// de ser usable.
Future<void> _resolverAgradecimiento(
  BuildContext context,
  OrdenAgrupada orden,
  String valor, {
  bool abrirWhatsApp = false,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  final removidos = container.read(agradecimientoRemovidosProvider.notifier);
  final notifier = container.read(agradecimientoProvider.notifier);

  if (abrirWhatsApp) {
    final abierto = await abrirWhatsAppBusiness(
      celular: orden.celular,
      alias: orden.alias,
      mensaje: mensajeAgradecimiento(
        comprador: orden.comprador,
        cantidad: orden.items.length,
        recurrente: orden.esClienteRecurrente,
        tipoEnvio: orden.tipoEnvio,
      ),
    );
    // Sin WhatsApp no se mandó nada: no marcar "Enviado".
    if (!abierto) {
      messenger.showSnackBar(const SnackBar(
        content: Text('No se pudo abrir WhatsApp. No se marcó como enviado.'),
        backgroundColor: AppColors.error,
      ));
      return;
    }
  }

  removidos.update((s) => {...s, orden.idCompra});

  final ok = await notifier.marcar(
    idVenta: orden.idCompra,
    valor: valor,
    filasSheet: orden.filas,
  );

  if (!ok) {
    removidos.update((s) => {...s}..remove(orden.idCompra));
    container.invalidate(porAgradecerProvider);
    messenger.showSnackBar(const SnackBar(
      content: Text('Error al guardar el agradecimiento'),
      backgroundColor: AppColors.error,
    ));
    return;
  }

  messenger.showSnackBar(SnackBar(
    // Más largo que el default (4s): con "Enviado" el SnackBar aparece
    // mientras la usuaria está dentro de WhatsApp, y debe seguir ahí al
    // volver para poder deshacer si no llegó a enviar el mensaje.
    duration: const Duration(seconds: 8),
    persist: false,
    content: Text(valor == 'Enviado'
        ? 'Agradecimiento enviado · #${orden.idCompra}'
        : 'Omitido · #${orden.idCompra}'),
    action: SnackBarAction(
      label: 'Deshacer',
      onPressed: () async {
        removidos.update((s) => {...s}..remove(orden.idCompra));
        final okUndo = await notifier.marcar(
          idVenta: orden.idCompra,
          valor: 'Pendiente',
          filasSheet: orden.filas,
        );
        // Refetch siempre: si la lista se recargó entre el envío y el
        // deshacer, la orden ya no está en los datos en memoria y quitarla
        // de "removidos" no basta para que reaparezca.
        container.invalidate(porAgradecerProvider);
        if (!okUndo) {
          messenger.showSnackBar(const SnackBar(
            content: Text('No se pudo deshacer'),
            backgroundColor: AppColors.error,
          ));
        }
      },
    ),
  ));
}

class _AgradecerCard extends ConsumerStatefulWidget {
  const _AgradecerCard({required this.orden, this.antiguedad});
  final OrdenAgrupada orden;

  /// Desde que el cliente tiene el pedido (ver [antiguedadAgradecer]).
  final Antiguedad? antiguedad;

  @override
  ConsumerState<_AgradecerCard> createState() => _AgradecerCardState();
}

class _AgradecerCardState extends ConsumerState<_AgradecerCard>
    with _UnaAccionALaVez {
  Future<void> _resolver(String valor, {bool abrirWhatsApp = false}) =>
      unaVez(() => _resolverAgradecimiento(context, widget.orden, valor,
          abrirWhatsApp: abrirWhatsApp));

  @override
  Widget build(BuildContext context) {
    final orden = widget.orden;
    final n = orden.items.length;
    final perfumesMap = ref.watch(perfumesMapProvider).valueOrNull ?? {};

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.primaryLight),
        boxShadow: const [
          BoxShadow(
              color: AppColors.shadowColor,
              blurRadius: 4,
              offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      orden.comprador ?? '—',
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '#${orden.idCompra} · ${fechaCorta(orden.fecha)}',
                          style: AppTextStyles.bodySmall,
                        ),
                        if (orden.celular?.trim().isNotEmpty ?? false) ...[
                          const Text(' · ', style: AppTextStyles.bodySmall),
                          _CelularWhatsApp(celular: orden.celular!.trim()),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        if (widget.antiguedad case final a?)
                          _AntiguedadChip(antiguedad: a),
                      ],
                    ),
                    if (orden.esClienteRecurrente) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        children: [
                          const Icon(Icons.replay_rounded,
                              size: 12, color: AppColors.gold),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            'Cliente que vuelve',
                            style: AppTextStyles.bodySmall
                                .copyWith(color: AppColors.gold),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                decoration: BoxDecoration(
                  color: AppColors.primaryPale,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                ),
                child: Text(
                  '$n decant${n != 1 ? 's' : ''}',
                  style: AppTextStyles.priceLabel
                      .copyWith(color: AppColors.primaryDark),
                ),
              ),
            ],
          ),
          if (GrupoEnvio.de(orden.tipoEnvio) == GrupoEnvio.shalom) ...[
            const SizedBox(height: AppSpacing.sm),
            _DatosShalom(orden: orden),
          ],
          const SizedBox(height: AppSpacing.sm),
          // Qué compró — para tener contexto al escribirle o si responde.
          ...orden.itemsConNormId.map((entry) {
            final perfume = perfumeDeItem(entry, perfumesMap);
            final nombre = perfume != null
                ? '${perfume.nombre} (${perfume.marca})'
                : nombreFallbackItem(entry.item);
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Row(
                children: [
                  const Icon(Icons.circle, size: 5, color: AppColors.primary),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      '$nombre  ·  ${entry.item.mlVendido ?? '?'} ml',
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              TextButton(
                onPressed: () => _resolver('Omitido'),
                style:
                    TextButton.styleFrom(foregroundColor: AppColors.textMuted),
                child: const Text('Omitir'),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _resolver('Enviado', abrirWhatsApp: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.whatsappDark,
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  ),
                  icon: const Icon(Icons.favorite_rounded, size: 16),
                  label: const Text('Enviar agradecimiento'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Celular tocable: abre el chat en WhatsApp Business sin texto precargado.
/// No marca nada — solo para escribirle o revisar la conversación.
class _CelularWhatsApp extends StatelessWidget {
  const _CelularWhatsApp({required this.celular});
  final String celular;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        abrirWhatsAppBusiness(celular: celular, mensaje: '');
      },
      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs / 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.chat_rounded,
                size: 12, color: AppColors.whatsappDark),
            const SizedBox(width: AppSpacing.xs / 2),
            Text(
              celular,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.whatsappDark,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.underline,
                decorationColor: AppColors.whatsappDark,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Aviso arriba de la lista: N ventas con 15+ días y botón para omitirlas.
class _VencidasBanner extends StatelessWidget {
  const _VencidasBanner({
    required this.cantidad,
    required this.procesando,
    required this.onOmitir,
  });

  final int cantidad;
  final bool procesando;
  final VoidCallback onOmitir;

  @override
  Widget build(BuildContext context) {
    final plural = cantidad != 1;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.sm, AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Row(
        children: [
          const Icon(Icons.history_rounded,
              size: 18, color: AppColors.textMuted),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              '$cantidad venta${plural ? 's' : ''} con más de '
              '$diasAgradecimientoVencido días',
              style: AppTextStyles.bodySmall
                  .copyWith(color: AppColors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: procesando ? null : onOmitir,
            style: TextButton.styleFrom(foregroundColor: AppColors.primaryDark),
            child: procesando
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: AppColors.primaryDark),
                  )
                : Text(plural ? 'Omitir todas' : 'Omitir'),
          ),
        ],
      ),
    );
  }
}

/// Nro. de orden y código del envío Shalom (toca uno para copiarlo).
class _DatosShalom extends StatelessWidget {
  const _DatosShalom({required this.orden});
  final OrdenAgrupada orden;

  @override
  Widget build(BuildContext context) {
    final nroOrden = orden.shalomOrden?.trim() ?? '';
    final codigo = orden.shalomCodigo?.trim() ?? '';
    if (nroOrden.isEmpty && codigo.isEmpty) {
      return Text(
        'Sin nro. de orden ni código Shalom',
        style: AppTextStyles.bodySmall.copyWith(color: AppColors.textFaint),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      ),
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.xs,
        children: [
          if (nroOrden.isNotEmpty)
            _DatoCopiable(
                etiqueta: 'Orden', icono: Icons.tag_rounded, valor: nroOrden),
          if (codigo.isNotEmpty)
            _DatoCopiable(
                etiqueta: 'Código',
                icono: Icons.qr_code_rounded,
                valor: codigo),
        ],
      ),
    );
  }
}

class _DatoCopiable extends StatelessWidget {
  const _DatoCopiable({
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
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs / 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icono, size: 14, color: AppColors.primaryDark),
            const SizedBox(width: AppSpacing.xs),
            Text('$etiqueta: ', style: AppTextStyles.bodySmall),
            Text(
              valor,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pill "Recibió hace N días": dorado = momento ideal, apagado = ya tarde.
class _AntiguedadChip extends StatelessWidget {
  const _AntiguedadChip({required this.antiguedad});
  final Antiguedad antiguedad;

  @override
  Widget build(BuildContext context) {
    final dias = antiguedad.dias;
    final verbo = switch (antiguedad.desde) {
      DesdeCuando.recibio => 'Recibió',
      DesdeCuando.recogio => 'Recogió',
      DesdeCuando.envio => 'Llegó a Shalom',
      DesdeCuando.compro => 'Compró',
    };
    final (fondo, texto) = switch (nivelAntiguedad(dias)) {
      NivelAntiguedad.ideal => (AppColors.goldLight, AppColors.goldDark),
      NivelAntiguedad.normal => (AppColors.primaryPale, AppColors.textMuted),
      NivelAntiguedad.vencido => (
          AppColors.surfaceVariant,
          AppColors.textFaint
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs / 2),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_rounded, size: 12, color: texto),
          const SizedBox(width: AppSpacing.xs),
          Text(
            '$verbo ${textoAntiguedad(dias)}',
            style: AppTextStyles.bodySmall.copyWith(color: texto),
          ),
        ],
      ),
    );
  }
}
