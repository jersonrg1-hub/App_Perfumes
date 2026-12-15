import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/antiguedad_venta.dart';
import 'package:perfuteca/core/utils/direccion_mapa.dart';
import 'package:perfuteca/core/utils/whatsapp_launcher.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart'
    show perfumesMapProvider;
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart'
    show nowPeru;
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/features/ventas/widgets/editar_datos_venta_sheet.dart';
import 'package:perfuteca/features/ventas/widgets/cambio_estado_snackbar.dart';
import 'package:perfuteca/features/ventas/widgets/datos_shalom.dart';
import 'package:perfuteca/features/ventas/screens/shalom_pro_screen.dart';
import 'package:perfuteca/features/ventas/widgets/envio_shalom_sheet.dart';
import 'package:perfuteca/features/ventas/widgets/selector_grupo_envio.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/common/app_error_widget.dart';
import 'package:perfuteca/widgets/common/empty_state_widget.dart';
import 'package:perfuteca/widgets/common/orden_item_row.dart';
import 'package:perfuteca/widgets/common/staggered_list_item.dart';
import 'package:shimmer/shimmer.dart';
import 'package:url_launcher/url_launcher.dart';

// Días desde la fecha de la orden hasta hoy (Perú) — null si la fecha no
// parsea. Compartido entre el borde de urgencia de la card y su badge.
int? _diasPendiente(String? fecha) => diasDesdeVenta(fecha, hoy: nowPeru());

// ── Pantalla ──────────────────────────────────────────────────────────────────

class PendientesScreen extends ConsumerStatefulWidget {
  const PendientesScreen({super.key});

  @override
  ConsumerState<PendientesScreen> createState() => _PendientesScreenState();
}

class _PendientesScreenState extends ConsumerState<PendientesScreen> {
  // Órdenes que ya reprodujeron su animación de entrada — persiste mientras
  // la pantalla vive, así una tarjeta no vuelve a animarse solo porque su
  // índice cambió al resolverse otras órdenes por encima de ella.
  final Set<String> _yaAnimadas = {};

  // Las que esperan su snackbar de "Deshacer" (o el API) siguen ocultas: si
  // no, un pull-to-refresh durante esos 6 s las revive como pendientes.
  void _limpiarRemovidos() {
    ref.read(pendientesRemovidosProvider.notifier).state =
        ref.read(cambioEstadoDiferidoProvider.notifier).enEspera;
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(pendientesAgrupadosProvider);
    final perfumesMap = ref.watch(perfumesMapProvider).valueOrNull ?? {};
    final elegido = ref.watch(grupoEnvioElegidoProvider);

    return async.when(
      loading: () => const _PendientesShimmer(),
      error: (e, _) => AppErrorWidget(
        error: e,
        title: 'Error al cargar pendientes',
        subtitle:
            'No se pudo conectar. Verifica tu conexión e intenta de nuevo.',
        onRetry: () {
          _limpiarRemovidos();
          ref.invalidate(pendientesProvider);
        },
      ),
      data: (pendientes) {
        Future<void> onRefresh() async {
          _limpiarRemovidos();
          ref.invalidate(pendientesProvider);
          await ref.read(pendientesProvider.future);
        }

        if (pendientes.vacio) {
          return RefreshIndicator(
            onRefresh: onRefresh,
            // RefreshIndicator necesita un Scrollable descendiente para
            // detectar el gesto de pull — EmptyStateWidget por sí solo
            // (Center + Column) no lo tiene y el pull-to-refresh no dispara.
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: const EmptyStateWidget(
                    icon: Icons.check_circle_outline_rounded,
                    title: '¡Todo entregado!',
                    subtitle: 'No hay órdenes pendientes',
                    // Para revisar Shalom Pro aunque no haya ventas que
                    // completar (los envíos ya guardados no se proponen).
                    action: _BotonShalomPro(),
                  ),
                ),
              ),
            ),
          );
        }

        final grupos = pendientes.grupos;
        final grupo = pendientes.activo(elegido);

        return _ListaOrdenes(
          ordenes: pendientes.de(grupo),
          perfumesMap: perfumesMap,
          onRefresh: onRefresh,
          yaAnimadas: _yaAnimadas,
          vacioTitulo: 'Sin pendientes por ${grupo.label}',
          mostrarEscaner: grupo == GrupoEnvio.shalom,
          selector: SelectorGrupoEnvio(
            grupos: grupos,
            seleccionado: grupo,
            conteo: {for (final g in grupos) g: pendientes.de(g).length},
            onChanged: (g) =>
                ref.read(grupoEnvioElegidoProvider.notifier).elegir(g),
          ),
        );
      },
    );
  }
}

// ── Lista de órdenes ──────────────────────────────────────────────────────────

class _ListaOrdenes extends StatelessWidget {
  const _ListaOrdenes({
    required this.ordenes,
    required this.perfumesMap,
    required this.onRefresh,
    required this.yaAnimadas,
    required this.selector,
    required this.vacioTitulo,
    this.mostrarEscaner = false,
  });
  final List<OrdenAgrupada> ordenes;
  final Map<String, Perfume> perfumesMap;
  final Future<void> Function() onRefresh;
  final Set<String> yaAnimadas;
  final Widget selector;
  final String vacioTitulo;

  /// Botón "Escanear comprobante" (solo en el grupo Shalom con pedidos).
  final bool mostrarEscaner;

  @override
  Widget build(BuildContext context) {
    final totalPendiente = ordenes.fold(0.0, (s, o) => s + o.total);
    final sinComprobante = mostrarEscaner
        ? ordenes.where((o) => !o.tieneDatosShalom).length
        : 0;

    return Column(
      children: [
        selector,
        _ResumenBanner(cantidad: ordenes.length, total: totalPendiente),
        if (mostrarEscaner && ordenes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => mostrarEnvioShalom(context),
                    icon: const Icon(Icons.document_scanner_outlined, size: 18),
                    label: const Text('Escanear'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: _BotonShalomPro(faltan: sinComprobante)),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: onRefresh,
            child: ordenes.isEmpty
                ? LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: ConstrainedBox(
                        constraints:
                            BoxConstraints(minHeight: constraints.maxHeight),
                        child: EmptyStateWidget(
                          icon: Icons.check_circle_outline_rounded,
                          title: vacioTitulo,
                          subtitle: 'Todo entregado en este grupo',
                          action: mostrarEscaner ? const _BotonShalomPro() : null,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    itemCount: ordenes.length,
                    itemBuilder: (_, i) {
                      final id = ordenes[i].idCompra;
                      return StaggeredListItem(
                        key: ValueKey(id),
                        id: id,
                        index: i,
                        yaAnimadas: yaAnimadas,
                        child: OrdenAgrupadaCard(
                          orden: ordenes[i],
                          perfumesMap: perfumesMap,
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

/// Abre Shalom Pro para traer orden y código de los envíos. [faltan]:
/// pendientes Shalom sin comprobante (el camino de cada día: el contador va
/// aquí y no en "Escanear").
class _BotonShalomPro extends StatelessWidget {
  const _BotonShalomPro({this.faltan = 0});
  final int faltan;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => traerDeShalomPro(context),
      icon: const Icon(Icons.cloud_download_outlined, size: 18),
      label: Text(
        faltan == 0 ? 'Traer de Shalom Pro' : 'Shalom Pro · faltan $faltan',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

// ── Banner resumen ────────────────────────────────────────────────────────────

class _ResumenBanner extends StatefulWidget {
  const _ResumenBanner({required this.cantidad, required this.total});
  final int cantidad;
  final double total;

  @override
  State<_ResumenBanner> createState() => _ResumenBannerState();
}

class _ResumenBannerState extends State<_ResumenBanner> {
  // Arranca en 0 solo la primera vez — en refreshes posteriores anima desde
  // el valor previo, igual que MetricasHoyGrid/_MetricasRow, así el conteo
  // no vuelve a 0 en cada pull-to-refresh sin motivo.
  double _totalPrevio = 0;

  @override
  void didUpdateWidget(covariant _ResumenBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    _totalPrevio = oldWidget.total;
  }

  @override
  Widget build(BuildContext context) {
    final cantidad = widget.cantidad;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.warningSurface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.schedule_rounded,
              size: 20, color: AppColors.warning),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              '$cantidad orden${cantidad != 1 ? 'es' : ''} pendiente${cantidad != 1 ? 's' : ''}',
              style: AppTextStyles.body.copyWith(
                color: AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: _totalPrevio, end: widget.total),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => Text(
              'S/ ${v.toStringAsFixed(2)}',
              style: AppTextStyles.priceSm.copyWith(color: AppColors.warning),
            ),
          ),
        ],
      ),
    );
  }
}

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

// ── Chip de info ──────────────────────────────────────────────────────────────

class _InfoChip extends StatelessWidget {
  const _InfoChip({
    required this.icon,
    required this.label,
    this.color = AppColors.primaryPale,
    this.textColor = AppColors.primaryDark,
  });
  final IconData icon;
  final String label;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: textColor),
            const SizedBox(width: AppSpacing.xs),
            Text(
              label,
              style: AppTextStyles.chipLabel.copyWith(color: textColor),
            ),
          ],
        ),
      );
}

// ── Badge de antigüedad de orden ─────────────────────────────────────────────

class _FechaAgeBadge extends StatelessWidget {
  const _FechaAgeBadge({required this.fecha});
  final String fecha;

  @override
  Widget build(BuildContext context) {
    final days = _diasPendiente(fecha);
    if (days == null) return const SizedBox.shrink();

    final Color color;
    final String label;
    if (days == 0) {
      color = AppColors.stockOk;
      label = 'Hoy';
    } else if (days == 1) {
      color = AppColors.stockOk;
      label = 'Ayer';
    } else if (days <= 3) {
      color = AppColors.warning;
      label = 'Hace $days días';
    } else {
      color = AppColors.stockCritical;
      label = 'Hace $days días';
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.schedule_rounded, size: 11, color: color),
        const SizedBox(width: AppSpacing.xs),
        Text(
          label,
          style: AppTextStyles.chipLabel.copyWith(color: color),
        ),
      ],
    );
  }
}

// ── Celular → WhatsApp ────────────────────────────────────────────────────────

class _CelularTappable extends StatelessWidget {
  const _CelularTappable({required this.celular});
  final String celular;

  @override
  Widget build(BuildContext context) => InkWell(
        // resolverDestinoWhatsApp ya reduce el celular a dígitos.
        onTap: () => abrirWhatsAppBusiness(celular: celular, mensaje: ''),
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.chat_rounded,
                  size: 12, color: AppColors.whatsappDark),
              const SizedBox(width: AppSpacing.xs),
              Text(
                celular,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                  decorationColor: AppColors.primary,
                ),
              ),
            ],
          ),
        ),
      );
}

// ── Dirección → Google Maps (solo Motorizado) ────────────────────────────────

class _DireccionMaps extends StatelessWidget {
  const _DireccionMaps({required this.direccion, this.distrito});
  final String direccion;
  final String? distrito;

  Future<void> _abrir(BuildContext context) async {
    final partes = [
      direccionParaMapa(direccion),
      if (distrito?.trim().isNotEmpty == true) distrito!.trim(),
      'Perú',
    ];
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': partes.join(', '),
    });
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo abrir Google Maps'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => _abrir(context),
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
          child: Row(
            children: [
              const Icon(Icons.location_on_outlined,
                  size: 13, color: AppColors.primary),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  direccion,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.primary,
                    decoration: TextDecoration.underline,
                    decorationColor: AppColors.primary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              const Icon(Icons.map_rounded, size: 14, color: AppColors.primary),
            ],
          ),
        ),
      );
}

// ── Shimmer de carga ──────────────────────────────────────────────────────────

class _PendientesShimmer extends ConsumerWidget {
  const _PendientesShimmer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Selector real (sin conteos) arriba, así no aparece de golpe al terminar
    // de cargar y ya se puede elegir el grupo mientras llegan los datos.
    final elegido = ref.watch(grupoEnvioElegidoProvider);
    const grupos = [GrupoEnvio.motorizado, GrupoEnvio.shalom];
    return Column(
      children: [
        SelectorGrupoEnvio(
          grupos: grupos,
          seleccionado: grupos.contains(elegido) ? elegido! : grupos.first,
          conteo: const {},
          onChanged: (g) =>
              ref.read(grupoEnvioElegidoProvider.notifier).elegir(g),
        ),
        Expanded(child: _shimmer()),
      ],
    );
  }

  Widget _shimmer() => Shimmer.fromColors(
        baseColor: AppColors.primaryLight,
        highlightColor: AppColors.primaryPale,
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          itemCount: 5,
          itemBuilder: (_, i) => Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
            // Alterna alto/bajo para acercarse a la variación real de las
            // cards (1 ítem vs 5+) — antes un alto fijo daba un salto de
            // layout brusco al terminar de cargar.
            // Primer bloque imita el banner de resumen.
            height: i == 0 ? 40 : (i.isEven ? 200 : 150),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
          ),
        ),
      );
}
