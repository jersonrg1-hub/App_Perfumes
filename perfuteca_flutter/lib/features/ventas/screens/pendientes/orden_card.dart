part of '../pendientes_screen.dart';

// ── Tarjeta de orden agrupada ─────────────────────────────────────────────────

class OrdenAgrupadaCard extends ConsumerStatefulWidget {
  const OrdenAgrupadaCard({
    super.key,
    required this.orden,
    required this.perfumesMap,
  });
  final OrdenAgrupada orden;
  final Map<String, Perfume> perfumesMap;

  @override
  ConsumerState<OrdenAgrupadaCard> createState() => _OrdenAgrupadaCardState();
}

class _OrdenAgrupadaCardState extends ConsumerState<OrdenAgrupadaCard> {
  void _cambiarEstado(String nuevoEstado) => cambiarEstadoConDeshacer(
        container: ProviderScope.containerOf(context, listen: false),
        messenger: ScaffoldMessenger.of(context),
        orden: widget.orden,
        nuevoEstado: nuevoEstado,
      );

  /// Anular repone stock y saca la orden de las métricas: con un toque
  /// suelto al lado de "Marcar entregado" era fácil equivocarse.
  Future<void> _anular() async {
    final orden = widget.orden;
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Anular #${orden.idCompra}?'),
        content: Text(
          '${orden.comprador ?? 'Esta orden'} · '
          'S/ ${orden.total.toStringAsFixed(2)}\n\n'
          'Se repone el stock de los decants. Podrás deshacerlo unos '
          'segundos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Anular'),
          ),
        ],
      ),
    );
    if (!mounted || confirmado != true) return;
    _cambiarEstado('Anulado');
  }

  /// Pedido Shalom sin comprobante: antes de marcarlo entregado pregunta si
  /// falta escanearlo — una vez entregado el escáner ya no lo encuentra
  /// (solo busca entre pendientes); queda el botón del Historial.
  /// Devuelve true si quedó marcada (el deslizar la deja salir solo así).
  Future<bool> _marcarEntregado() async {
    final orden = widget.orden;
    final esShalom = GrupoEnvio.de(orden.tipoEnvio) == GrupoEnvio.shalom;
    if (!esShalom || orden.tieneDatosShalom) {
      _cambiarEstado('Entregado');
      return true;
    }
    final eleccion = await showDialog<_EleccionEntrega>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Escaneaste el comprobante?'),
        content: Text(
          '#${orden.idCompra} ${orden.comprador ?? ''} va por Shalom y aún no '
                  'tiene comprobante. Después de marcarlo entregado solo podrás '
                  'agregarlo desde el Historial.'
              .replaceAll('  ', ' '),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _EleccionEntrega.entregar),
            child: const Text('Marcar entregado igual'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, _EleccionEntrega.comprobante),
            icon: const Icon(Icons.document_scanner_outlined, size: 18),
            label: const Text('Agregar comprobante'),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    switch (eleccion) {
      case _EleccionEntrega.entregar:
        _cambiarEstado('Entregado');
        return true;
      case _EleccionEntrega.comprobante:
        // Sin await: el sheet puede marcarla entregada al guardar, y para
        // entonces la tarjeta (y su Dismissible) ya volvió a su sitio.
        mostrarEnvioShalom(context, orden: orden);
        return false;
      case null:
        return false; // cerró el diálogo: no hace nada
    }
  }

  Future<void> _enviarComunidad() async {
    final orden = widget.orden;
    const sep = '────────────────────';

    final itemsLineas = orden.itemsConNormId.asMap().entries.map((entry) {
      final idx = entry.key + 1;
      final item = entry.value.item;
      final perfume = perfumeDeItem(entry.value, widget.perfumesMap);
      final nombre = perfume != null
          ? '${perfume.marca} — ${perfume.nombre}'
          : nombreFallbackItem(item);
      return '  *$idx.* *$nombre* ${item.mlVendido ?? '?'}ml — S/ ${(item.precioCobrado ?? 0).toStringAsFixed(2)}';
    }).join('\n');

    final dirLinea = (orden.direccion?.trim().isNotEmpty == true)
        ? '\n📍 *Dirección:* ${orden.direccion}'
        : '';
    final distLinea = (orden.distrito?.trim().isNotEmpty == true)
        ? '\n🗺️ *Distrito:* ${orden.distrito}'
        : '';

    final msg = '📦 *Perfuteca — Pedido ${orden.idCompra}*\n$sep\n'
        '👤 *Cliente:* ${orden.comprador ?? '—'}\n'
        '📱 *Celular:* ${orden.celular ?? '—'}\n'
        '🚚 *Envío:* ${orden.tipoEnvio ?? '—'}$dirLinea$distLinea\n'
        '$sep\n'
        '🌸 *Perfumes:*\n$itemsLineas\n'
        '$sep\n'
        '💰 *Total: S/ ${orden.total.toStringAsFixed(2)}*\n'
        '💳 *Pago:* ${orden.metodoPago ?? '—'}';
    await abrirWhatsAppBusiness(mensaje: msg);
  }

  @override
  Widget build(BuildContext context) {
    final orden = widget.orden;
    // Refuerza visualmente la antigüedad más allá del texto chico del
    // badge — una orden atrasada 4+ días es la que más urge resolver y
    // antes se perdía entre las demás en una lista larga.
    final diasAtraso = _diasPendiente(orden.fecha);
    final Color bordeUrgencia = diasAtraso == null
        ? AppColors.primaryLight
        : diasAtraso >= 4
            ? AppColors.error
            : diasAtraso >= 2
                ? AppColors.warning
                : AppColors.primaryLight;

    // Deslizar a la derecha = "Marcar entregado" (mismo camino que el botón,
    // con su diálogo Shalom y su "Deshacer").
    return Dismissible(
      key: ValueKey('entregar-${orden.idCompra}'),
      direction: DismissDirection.startToEnd,
      confirmDismiss: (_) => _marcarEntregado(),
      background: const _FondoEntregar(),
      child: _tarjeta(orden, bordeUrgencia, diasAtraso),
    );
  }

  Widget _tarjeta(OrdenAgrupada orden, Color bordeUrgencia, int? diasAtraso) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: bordeUrgencia,
          width: diasAtraso != null && diasAtraso >= 4 ? 1.5 : 1,
        ),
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
          // ── Header ──────────────────────────────────────────
          Container(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            decoration: const BoxDecoration(
              color: AppColors.primaryPale,
              borderRadius: BorderRadius.vertical(
                  top: Radius.circular(AppSpacing.radiusMd)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '#${orden.idCompra}',
                            style: AppTextStyles.priceLabel.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.xs + AppSpacing.xxs,
                                vertical: AppSpacing.xxs),
                            decoration: BoxDecoration(
                              color: AppColors.primaryLight,
                              borderRadius:
                                  BorderRadius.circular(AppSpacing.radiusXs),
                            ),
                            child: Text(
                              '${orden.items.length} ítem${orden.items.length != 1 ? 's' : ''}',
                              style: AppTextStyles.priceLabel
                                  .copyWith(color: AppColors.primaryDark),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        orden.comprador ?? '—',
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (orden.celular?.trim().isNotEmpty == true)
                        _CelularTappable(celular: orden.celular!.trim()),
                      if (orden.fecha != null) ...[
                        const SizedBox(height: AppSpacing.xxs + 1),
                        _FechaAgeBadge(fecha: orden.fecha!),
                      ],
                    ],
                  ),
                ),
                Text(
                  'S/ ${orden.total.toStringAsFixed(2)}',
                  style: AppTextStyles.priceLg
                      .copyWith(color: AppColors.primaryDark),
                ),
                IconButton(
                  onPressed: () => mostrarEditarDatosVenta(context, orden),
                  tooltip: 'Editar nombre y dirección',
                  icon: const Icon(Icons.edit_outlined,
                      size: 18, color: AppColors.primaryDark),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),

          // ── Lista de ítems ────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
            child: Column(
              children: orden.itemsConNormId.map((entry) {
                final item = entry.item;
                final perfume = perfumeDeItem(entry, widget.perfumesMap);
                final nombre = perfume != null
                    ? '${perfume.nombre} (${perfume.marca})'
                    : nombreFallbackItem(item);
                return OrdenItemRow(
                  content: Text(
                    '$nombre  ·  ${item.mlVendido ?? '?'} ml',
                    style: AppTextStyles.body
                        .copyWith(color: AppColors.textSecondary),
                  ),
                  precio: item.precioCobrado ?? 0,
                );
              }).toList(),
            ),
          ),

          const Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Divider(height: AppSpacing.md),
          ),

          // ── Info logística ────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Column(
              children: [
                Row(
                  children: [
                    _InfoChip(
                      icon: Icons.local_shipping_outlined,
                      label: orden.tipoEnvio ?? '—',
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _InfoChip(
                      icon: Icons.payment_outlined,
                      label: orden.metodoPago ?? '—',
                      color: AppColors.goldLight,
                      textColor: AppColors.gold,
                    ),
                    if (orden.tieneDatosShalom) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        // Toca para ver y copiar orden, código y clave.
                        child: InkWell(
                          onTap: () => mostrarDatosShalom(context, orden),
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusSm),
                          child: _InfoChip(
                            icon: Icons.tag_rounded,
                            label: orden.shalomOrden!,
                            color: AppColors.successSurface,
                            textColor: AppColors.success,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: AppSpacing.xs + AppSpacing.xxs),
                if (GrupoEnvio.de(orden.tipoEnvio) == GrupoEnvio.motorizado &&
                    orden.direccion?.trim().isNotEmpty == true)
                  _DireccionMaps(
                    direccion: orden.direccion!.trim(),
                    distrito: orden.distrito,
                  )
                else
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined,
                          size: 13, color: AppColors.textMuted),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          orden.direccion ?? '—',
                          style: AppTextStyles.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                if (orden.distrito?.trim().isNotEmpty == true) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      const Icon(Icons.map_outlined,
                          size: 13, color: AppColors.textMuted),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          orden.distrito!,
                          style: AppTextStyles.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          // ── Acciones ───────────────────────────────────────
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              children: [
                if (GrupoEnvio.de(orden.tipoEnvio) == GrupoEnvio.shalom) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          mostrarEnvioShalom(context, orden: orden),
                      icon: Icon(
                        orden.tieneDatosShalom
                            ? Icons.mark_chat_read_outlined
                            : Icons.document_scanner_outlined,
                        size: 16,
                      ),
                      label: Text(orden.tieneDatosShalom
                          ? 'Comprobante Shalom · reenviar'
                          : 'Agregar comprobante Shalom'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primaryDark,
                        side: const BorderSide(color: AppColors.primaryLight),
                        padding:
                            const EdgeInsets.symmetric(vertical: AppSpacing.md),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                Builder(builder: (context) {
                  final e = perfumesParaEtiquetas(orden, widget.perfumesMap);
                  if (e.perfumes.isEmpty) {
                    // Catálogo aún cargando (mapa vacío) o pedido sin ítems: nada.
                    if (e.sinCatalogo == 0 || widget.perfumesMap.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Text(
                        'Sin etiquetas: ningún perfume de este pedido está en el catálogo.',
                        style: AppTextStyles.bodySmall
                            .copyWith(color: AppColors.textMuted),
                      ),
                    );
                  }
                  final impresa = ref
                          .watch(etiquetasImpresasProvider)
                          .valueOrNull
                          ?.contains(orden.idCompra) ??
                      false;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (impresa)
                          Padding(
                            padding:
                                const EdgeInsets.only(bottom: AppSpacing.xs),
                            child: Row(
                              children: [
                                const Icon(Icons.check_circle_rounded,
                                    size: AppSpacing.lg,
                                    color: AppColors.success),
                                const SizedBox(width: AppSpacing.xs),
                                Text('Etiquetas impresas',
                                    style: AppTextStyles.bodySmall
                                        .copyWith(color: AppColors.success)),
                              ],
                            ),
                          ),
                        SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => EtiquetasScreen(pedidos: [
                              PedidoEtiquetas.deOrden(orden, widget.perfumesMap)
                            ]),
                          ),
                        ),
                        icon: const Icon(Icons.label_outline_rounded, size: 16),
                        label: Text(impresa
                            ? 'Reimprimir etiquetas (${e.perfumes.length})'
                            : 'Etiquetas (${e.perfumes.length})'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primaryDark,
                          side: const BorderSide(color: AppColors.primaryLight),
                          padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.md),
                        ),
                      ),
                    ),
                      ],
                    ),
                  );
                }),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _enviarComunidad,
                    icon: const Icon(Icons.groups_rounded, size: 16),
                    label: const Text('Enviar pedido a comunidad'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.whatsappDark,
                      side: const BorderSide(color: AppColors.whatsappDark),
                      padding:
                          const EdgeInsets.symmetric(vertical: AppSpacing.md),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _anular,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.error,
                          side: const BorderSide(color: AppColors.error),
                          padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.md),
                        ),
                        icon: const Icon(Icons.cancel_outlined, size: 16),
                        label: const Text('Anular'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: _marcarEntregado,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.success,
                          padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.md),
                        ),
                        icon: const Icon(Icons.check_circle_outline_rounded,
                            size: 16),
                        label: const Text('Marcar entregado'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _EleccionEntrega { entregar, comprobante }

/// Fondo verde que asoma al deslizar una tarjeta para entregarla.
class _FondoEntregar extends StatelessWidget {
  const _FondoEntregar();

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: AppColors.success,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle_outline_rounded,
                color: AppColors.surface),
            const SizedBox(width: AppSpacing.sm),
            Text(
              'Entregado',
              style: AppTextStyles.button.copyWith(color: AppColors.surface),
            ),
          ],
        ),
      );
}
