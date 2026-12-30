part of '../pendientes_screen.dart';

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
