import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/antiguedad_venta.dart';
import 'package:perfuteca/core/utils/mensaje_agradecimiento.dart';
import 'package:perfuteca/core/utils/whatsapp_launcher.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart'
    show perfumesMapProvider;
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/features/ventas/widgets/selector_grupo_envio.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/common/app_error_widget.dart';
import 'package:perfuteca/widgets/common/app_loading_widget.dart';
import 'package:perfuteca/widgets/common/empty_state_widget.dart';
import 'package:perfuteca/widgets/common/staggered_list_item.dart';

/// 'yyyy-mm-dd...' → 'dd/mm'. Fallback: texto original.
String _fechaCorta(String? fecha) {
  final d = fecha == null ? null : DateTime.tryParse(fecha);
  if (d == null) return fecha ?? '—';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

class AgradecerScreen extends ConsumerStatefulWidget {
  const AgradecerScreen({super.key});

  @override
  ConsumerState<AgradecerScreen> createState() => _AgradecerScreenState();
}

class _AgradecerScreenState extends ConsumerState<AgradecerScreen> {
  // Órdenes que ya reprodujeron su animación de entrada (ver PendientesScreen).
  final Set<String> _yaAnimadas = {};

  // Evita doble-tap en "Omitir todas" mientras corren los PUT.
  bool _omitiendoVencidas = false;

  /// Omite en lote las órdenes con [diasAgradecimientoVencido]+ días.
  /// Mismo patrón optimista que _AgradecerCard._resolver: ocultar, marcar,
  /// revertir las fallidas, y ofrecer Deshacer.
  Future<void> _omitirVencidas(List<OrdenAgrupada> vencidas) async {
    if (_omitiendoVencidas || vencidas.isEmpty) return;
    setState(() => _omitiendoVencidas = true);

    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final removidos = container.read(agradecimientoRemovidosProvider.notifier);
    final notifier = container.read(agradecimientoProvider.notifier);
    final ids = vencidas.map((o) => o.idCompra).toSet();

    removidos.update((s) => {...s, ...ids});
    final fallidas =
        await notifier.marcarVarias(ordenes: vencidas, valor: 'Omitido');

    if (mounted) setState(() => _omitiendoVencidas = false);

    if (fallidas.isNotEmpty) {
      removidos.update((s) => {...s}..removeAll(fallidas));
      container.invalidate(porAgradecerProvider);
    }
    final ok = vencidas.where((o) => !fallidas.contains(o.idCompra)).toList();
    if (ok.isEmpty) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Error al omitir las ventas antiguas'),
        backgroundColor: AppColors.error,
      ));
      return;
    }

    messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      persist: false,
      content: Text(fallidas.isEmpty
          ? '${ok.length} venta${ok.length != 1 ? 's' : ''} omitida${ok.length != 1 ? 's' : ''}'
          : '${ok.length} omitidas · ${fallidas.length} con error'),
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () async {
          final okIds = ok.map((o) => o.idCompra).toSet();
          removidos.update((s) => {...s}..removeAll(okIds));
          final fallUndo =
              await notifier.marcarVarias(ordenes: ok, valor: 'Pendiente');
          // Refetch siempre (ver Deshacer en _AgradecerCard).
          container.invalidate(porAgradecerProvider);
          if (fallUndo.isNotEmpty) {
            messenger.showSnackBar(SnackBar(
              content: Text('No se pudieron restaurar ${fallUndo.length}'),
              backgroundColor: AppColors.error,
            ));
          }
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(agradecerOrdenesProvider);

    Future<void> onRefresh() async {
      ref.read(agradecimientoRemovidosProvider.notifier).state = const {};
      ref.invalidate(porAgradecerProvider);
      await ref.read(porAgradecerProvider.future);
    }

    return async.when(
      loading: () => const AppLoadingWidget(),
      error: (e, _) => AppErrorWidget(
        error: e,
        title: 'Error al cargar agradecimientos',
        subtitle:
            'No se pudo conectar. Verifica tu conexión e intenta de nuevo.',
        onRetry: () {
          ref.read(agradecimientoRemovidosProvider.notifier).state = const {};
          ref.invalidate(porAgradecerProvider);
        },
      ),
      data: (datos) {
        // Más recientes primero — se agradece lo último que se entregó.
        final (:ordenes, :vencidas, :porEnvio) = datos;

        if (ordenes.isEmpty) {
          return _Vacio(
            onRefresh: onRefresh,
            title: '¡Todos agradecidos!',
            subtitle: 'Las ventas que entregues aparecerán aquí',
          );
        }

        // Separadas como en Pendientes: Motorizado / Shalom (/ Otros).
        final grupos = porEnvio.grupos;
        final grupo = porEnvio.activo(ref.watch(grupoAgradecerElegidoProvider));
        final delGrupo = porEnvio.de(grupo);
        final vencidasGrupo =
            vencidas.where((o) => GrupoEnvio.de(o.tipoEnvio) == grupo).toList();
        // Banner arriba como item 0 de la lista, solo si hay vencidas.
        final offset = vencidasGrupo.isEmpty ? 0 : 1;

        return Column(
          children: [
            SelectorGrupoEnvio(
              grupos: grupos,
              seleccionado: grupo,
              conteo: {for (final g in grupos) g: porEnvio.de(g).length},
              onChanged: (g) =>
                  ref.read(grupoAgradecerElegidoProvider.notifier).state = g,
            ),
            Expanded(
              child: delGrupo.isEmpty
                  ? _Vacio(
                      onRefresh: onRefresh,
                      title: 'Nada por agradecer en ${grupo.label}',
                      subtitle: 'Las entregas de este grupo aparecerán aquí',
                    )
                  : RefreshIndicator(
                      color: AppColors.primary,
                      onRefresh: onRefresh,
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        itemCount: delGrupo.length + offset,
                        itemBuilder: (_, idx) {
                          if (idx < offset) {
                            return _VencidasBanner(
                              cantidad: vencidasGrupo.length,
                              procesando: _omitiendoVencidas,
                              onOmitir: () => _omitirVencidas(vencidasGrupo),
                            );
                          }
                          final i = idx - offset;
                          final id = delGrupo[i].idCompra;
                          return StaggeredListItem(
                            key: ValueKey(id),
                            id: id,
                            index: i,
                            yaAnimadas: _yaAnimadas,
                            child: _AgradecerCard(orden: delGrupo[i]),
                          );
                        },
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Estado vacío con pull-to-refresh (necesita un Scrollable para dispararse).
class _Vacio extends StatelessWidget {
  const _Vacio({
    required this.onRefresh,
    required this.title,
    required this.subtitle,
  });
  final Future<void> Function() onRefresh;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: onRefresh,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: EmptyStateWidget(
              icon: Icons.favorite_border_rounded,
              title: title,
              subtitle: subtitle,
            ),
          ),
        ),
      ),
    );
  }
}

class _AgradecerCard extends ConsumerStatefulWidget {
  const _AgradecerCard({required this.orden});
  final OrdenAgrupada orden;

  @override
  ConsumerState<_AgradecerCard> createState() => _AgradecerCardState();
}

class _AgradecerCardState extends ConsumerState<_AgradecerCard> {
  // Evita doble-tap mientras se abre WhatsApp / responde el API.
  bool _procesando = false;

  /// Oculta la tarjeta, marca [valor] en el backend y ofrece Deshacer.
  /// Patrón de Pendientes: container + messenger capturados ANTES del hide,
  /// porque la tarjeta se desmonta en el mismo frame y su WidgetRef deja
  /// de ser usable.
  Future<void> _resolver(String valor, {bool abrirWhatsApp = false}) async {
    if (_procesando) return;
    _procesando = true;

    final orden = widget.orden;
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final removidos = container.read(agradecimientoRemovidosProvider.notifier);
    final notifier = container.read(agradecimientoProvider.notifier);

    if (abrirWhatsApp) {
      await abrirWhatsAppBusiness(
        celular: orden.celular,
        alias: orden.alias,
        mensaje: mensajeAgradecimiento(
          comprador: orden.comprador,
          cantidad: orden.items.length,
          recurrente: orden.esClienteRecurrente,
          tipoEnvio: orden.tipoEnvio,
        ),
      );
    }

    removidos.update((s) => {...s, orden.idCompra});

    final ok = await notifier.marcar(
      idVenta: orden.idCompra,
      valor: valor,
      filasSheet: orden.filas,
    );
    _procesando = false;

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
                          '#${orden.idCompra} · ${_fechaCorta(orden.fecha)}',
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
                        // Shalom: la antigüedad cuenta desde la venta, el
                        // pedido pudo llegar días después.
                        if (diasDesdeVenta(orden.fecha) case final dias?)
                          _AntiguedadChip(dias: dias),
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

/// Pill "hace N días": dorado = momento ideal, apagado = ya tarde.
class _AntiguedadChip extends StatelessWidget {
  const _AntiguedadChip({required this.dias});
  final int dias;

  @override
  Widget build(BuildContext context) {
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
            textoAntiguedad(dias),
            style: AppTextStyles.bodySmall.copyWith(color: texto),
          ),
        ],
      ),
    );
  }
}
