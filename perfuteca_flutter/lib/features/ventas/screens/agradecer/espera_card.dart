part of '../agradecer_screen.dart';

const _diasSemana = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];

/// Texto del motivo por el que una orden aún no se agradece.
String _motivo(Espera e, DateTime hoy) {
  switch (e.tipo) {
    case EsperaAgradecer.desde:
      final d = e.desde!;
      final manana = DateTime(hoy.year, hoy.month, hoy.day + 1);
      if (d == manana) return 'Desde mañana';
      return 'Desde el ${_diasSemana[d.weekday - 1]} ${d.day}';
    case EsperaAgradecer.enCamino:
      return 'En camino';
    case EsperaAgradecer.sinRevisar:
      return 'Sin revisar';
    case EsperaAgradecer.sinOrden:
      return 'Sin N° de orden';
    case EsperaAgradecer.listo:
      return 'Listo';
  }
}

/// Shalom: botón para revisar en Shalom Pro quién ya recogió. Solo aparece
/// si hay pedidos por revisar ([cantidad]); avisa si no se revisó hoy.
class _RevisarShalom extends StatelessWidget {
  const _RevisarShalom({
    required this.cantidad,
    required this.ultima,
    required this.hoy,
    required this.revisando,
    required this.onRevisar,
  });

  final int cantidad;
  final DateTime? ultima;
  final DateTime hoy;
  final bool revisando;
  final VoidCallback onRevisar;

  @override
  Widget build(BuildContext context) {
    final u = ultima;
    final deHoy = u != null &&
        u.year == hoy.year &&
        u.month == hoy.month &&
        u.day == hoy.day;
    final nota = u == null
        ? 'Aún no revisas quién ya recogió su pedido'
        : deHoy
            ? 'Última revisión: ${cuandoConHora(u, hoy)}'
            : 'Última revisión: ${cuandoConHora(u, hoy)} · conviene revisar hoy';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: revisando ? null : onRevisar,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
            ),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: Text('Revisar $cantidad pedido${cantidad == 1 ? '' : 's'} '
                'en Shalom Pro'),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            nota,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodySmall.copyWith(
              color: deHoy ? AppColors.textMuted : AppColors.warning,
            ),
          ),
        ],
      ),
    );
  }
}

/// Grupo sin nada para hoy pero con pedidos esperando.
class _NadaHoy extends StatelessWidget {
  const _NadaHoy();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: Column(
        children: [
          const Icon(Icons.favorite_border_rounded,
              size: 32, color: AppColors.primaryLight),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Nada para agradecer hoy',
            style: AppTextStyles.body.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Los pedidos de abajo aparecerán aquí cuando toque',
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Encabezado plegable "Más adelante (N)".
class _MasAdelanteHeader extends StatelessWidget {
  const _MasAdelanteHeader({
    required this.cantidad,
    required this.abierto,
    required this.onTap,
  });

  final int cantidad;
  final bool abierto;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs, vertical: AppSpacing.md),
        child: Row(
          children: [
            const Icon(Icons.schedule_rounded,
                size: 18, color: AppColors.textMuted),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                'Más adelante ($cantidad)',
                style: AppTextStyles.body.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            AnimatedRotation(
              turns: abierto ? 0.5 : 0,
              duration: const Duration(milliseconds: 200),
              child: const Icon(Icons.expand_more_rounded,
                  color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta compacta de un pedido que aún no toca agradecer. Sin WhatsApp:
/// no se agradece antes de tiempo. "Omitir" sí; "Ya lo recogió" solo si es
/// Shalom sin N° de orden (no se puede revisar en Shalom Pro).
class _EsperaCard extends StatefulWidget {
  const _EsperaCard({
    super.key,
    required this.orden,
    required this.espera,
    required this.hoy,
    required this.onRecogido,
  });

  final OrdenAgrupada orden;
  final Espera espera;
  final DateTime hoy;
  final VoidCallback onRecogido;

  @override
  State<_EsperaCard> createState() => _EsperaCardState();
}

class _EsperaCardState extends State<_EsperaCard> with _UnaAccionALaVez {
  Future<void> _omitir() =>
      unaVez(() => _resolverAgradecimiento(context, widget.orden, 'Omitido'));

  @override
  Widget build(BuildContext context) {
    final orden = widget.orden;
    final n = orden.items.length;
    final sinOrden = widget.espera.tipo == EsperaAgradecer.sinOrden;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.sm, AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.surfaceVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  orden.comprador ?? '—',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _MotivoChip(texto: _motivo(widget.espera, widget.hoy)),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '#${orden.idCompra} · ${fechaCorta(orden.fecha)} · '
            '$n decant${n != 1 ? 's' : ''}',
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _omitir,
                style:
                    TextButton.styleFrom(foregroundColor: AppColors.textMuted),
                child: const Text('Omitir'),
              ),
              if (sinOrden)
                TextButton.icon(
                  onPressed: widget.onRecogido,
                  style: TextButton.styleFrom(
                      foregroundColor: AppColors.primaryDark),
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: const Text('Ya lo recogió'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MotivoChip extends StatelessWidget {
  const _MotivoChip({required this.texto});
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs / 2),
      decoration: BoxDecoration(
        color: AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
      ),
      child: Text(
        texto,
        style: AppTextStyles.bodySmall.copyWith(color: AppColors.primaryDark),
      ),
    );
  }
}
