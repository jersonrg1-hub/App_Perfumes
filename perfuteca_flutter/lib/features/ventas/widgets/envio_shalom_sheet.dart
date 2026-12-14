import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/features/ventas/providers/shalom_provider.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Comprobante Shalom de una venta pendiente. Con [orden] la venta ya está
/// elegida (botón de la tarjeta); sin [orden] se escanea primero y la venta
/// se busca entre las pendientes de Shalom por nombre y agencia.
Future<void> mostrarEnvioShalom(BuildContext context, {OrdenAgrupada? orden}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSpacing.radiusLg),
      ),
    ),
    builder: (_) => EnvioShalomSheet(orden: orden),
  );
}

class EnvioShalomSheet extends ConsumerStatefulWidget {
  const EnvioShalomSheet({super.key, this.orden});
  final OrdenAgrupada? orden;

  @override
  ConsumerState<EnvioShalomSheet> createState() => _EnvioShalomSheetState();
}

class _EnvioShalomSheetState extends ConsumerState<EnvioShalomSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _nroOrden = TextEditingController(text: widget.orden?.shalomOrden ?? '');
  late final _codigo = TextEditingController(text: widget.orden?.shalomCodigo ?? '');
  late final _clave = TextEditingController(text: widget.orden?.shalomClave ?? '');

  /// Foto recién tomada/elegida (aún no guardada en la carpeta de la app).
  String? _fotoNueva;
  bool _leyendo = false;
  bool _guardando = false;

  /// Resultado de la última lectura: avisos de "revisa" y orden de la lista.
  ComprobanteShalom? _leido;
  List<CandidataShalom>? _candidatas;
  OrdenAgrupada? _elegida;

  /// Con la venta ya elegida (desde la tarjeta): el comprobante leído no se
  /// parece a esa venta. Evita mandarle a una clienta el paquete de otra.
  bool _noCoincide = false;

  @override
  void initState() {
    super.initState();
    _elegida = widget.orden;
  }

  @override
  void dispose() {
    _nroOrden.dispose();
    _codigo.dispose();
    _clave.dispose();
    super.dispose();
  }

  List<OrdenAgrupada> get _pendientesShalom =>
      ref.read(pendientesAgrupadosProvider).valueOrNull?.de(GrupoEnvio.shalom) ??
      const [];

  Future<void> _escanear(ImageSource fuente) async {
    final XFile? foto;
    try {
      foto = await ImagePicker().pickImage(
        source: fuente,
        maxWidth: 2000, // de sobra para leer el texto, sin fotos de 10 MB
        imageQuality: 85,
      );
    } catch (_) {
      _aviso('No se pudo abrir la ${fuente == ImageSource.camera ? 'cámara' : 'galería'}');
      return;
    }
    if (foto == null || !mounted) return;
    setState(() {
      _fotoNueva = foto!.path;
      _leyendo = true;
    });

    ComprobanteShalom? leido;
    try {
      leido = await leerComprobanteShalom(foto.path);
    } catch (_) {
      leido = null;
    }
    if (!mounted) return;

    setState(() {
      _leyendo = false;
      _leido = leido;
      if (leido == null) return;
      // Solo se pisa lo que se pudo leer: un campo no encontrado conserva lo
      // que ya había escrito la usuaria.
      if (leido.orden.isNotEmpty) _nroOrden.text = leido.orden;
      if (leido.codigo.isNotEmpty) _codigo.text = leido.codigo;
      if (widget.orden == null) {
        _candidatas = candidatasShalom(leido, _pendientesShalom);
        _elegida = eleccionAutomatica(_candidatas!);
      } else {
        // Solo por nombre: si la agencia se guardó distinta no es motivo de alarma.
        _noCoincide = !nombreCoincide(leido, widget.orden!);
      }
    });
    if (leido == null || (leido.orden.isEmpty && leido.codigo.isEmpty)) {
      _aviso('No pude leer el comprobante. Escribe los datos a mano o toma otra foto.');
    }
  }

  Future<void> _guardar({required bool enviar}) async {
    if (!_formKey.currentState!.validate()) return;
    final orden = _elegida!;
    final nroOrden = _nroOrden.text.trim();
    final codigo = _codigo.text.trim().toUpperCase();
    final clave = _clave.text.trim();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _guardando = true);

    final String? foto;
    try {
      foto = await ref.read(envioShalomProvider.notifier).guardar(
            orden: orden,
            nroOrden: nroOrden,
            codigo: codigo,
            clave: clave,
            fotoNueva: _fotoNueva,
          );
    } catch (_) {
      if (!mounted) return;
      setState(() => _guardando = false);
      _aviso('No se pudieron guardar los datos. Intenta de nuevo.', error: true);
      return;
    }
    if (!mounted) return;

    if (enviar) {
      try {
        await compartirEnvioShalom(
          mensaje: mensajeShalom(
            orden: orden,
            nroOrden: nroOrden,
            codigo: codigo,
            clave: clave,
          ),
          rutaFoto: foto,
        );
      } catch (_) {
        messenger.showSnackBar(const SnackBar(
          content: Text('Datos guardados, pero no se pudo abrir Compartir. '
              'El mensaje quedó copiado.'),
          backgroundColor: AppColors.warning,
        ));
        navigator.pop();
        return;
      }
    }
    if (!mounted) return;
    navigator.pop();
    messenger.showSnackBar(SnackBar(
      content: Text(enviar
          ? 'Datos de #${orden.idCompra} guardados · mensaje copiado'
          : 'Datos Shalom de #${orden.idCompra} guardados'),
    ));
  }

  /// El pedido elegido ya tiene otro Nro. de orden guardado (¿segundo envío
  /// o comprobante equivocado?).
  bool get _reemplazaOtro {
    final guardado = _elegida?.shalomOrden?.trim() ?? '';
    final nuevo = _nroOrden.text.trim();
    return guardado.isNotEmpty && nuevo.isNotEmpty && guardado != nuevo;
  }

  void _aviso(String texto, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(texto),
      backgroundColor: error ? AppColors.error : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final fotoGuardada = widget.orden == null
        ? null
        : ref.watch(fotoComprobanteProvider(widget.orden!.idCompra)).valueOrNull;
    final foto = _fotoNueva ?? fotoGuardada;
    final ocupado = _leyendo || _guardando;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Comprobante Shalom', style: AppTextStyles.heading2),
              if (widget.orden != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '#${widget.orden!.idCompra} · ${widget.orden!.comprador ?? '—'}',
                  style: AppTextStyles.bodySmall,
                ),
              ],
              const SizedBox(height: AppSpacing.lg),

              // ── Foto ─────────────────────────────────────────
              if (foto != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  child: Container(
                    color: AppColors.surfaceVariant,
                    height: 160,
                    child: Image.file(File(foto), fit: BoxFit.contain),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: ocupado ? null : () => _escanear(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: Text(foto == null ? 'Tomar foto' : 'Otra foto'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: ocupado ? null : () => _escanear(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Galería'),
                    ),
                  ),
                ],
              ),
              if (_leyendo) ...[
                const SizedBox(height: AppSpacing.md),
                const LinearProgressIndicator(color: AppColors.primary),
                const SizedBox(height: AppSpacing.xs),
                const Text('Leyendo comprobante…', style: AppTextStyles.bodySmall),
              ],
              const SizedBox(height: AppSpacing.lg),

              if (_noCoincide) ...[
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.warningSurface,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: Text(
                    'Ojo: el comprobante parece ser de ${_leido!.destinatario}, '
                    'no de ${widget.orden!.comprador ?? 'esta clienta'}. '
                    'Revisa antes de guardar.',
                    style: AppTextStyles.bodySmall,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],

              // ── Venta ────────────────────────────────────────
              if (widget.orden == null) ...[
                _SelectorVenta(
                  candidatas: _candidatas ??
                      [for (final o in _pendientesShalom) CandidataShalom(o, 0)],
                  elegida: _elegida,
                  buscada: _candidatas != null,
                  enabled: !ocupado,
                  onChanged: (o) => setState(() => _elegida = o),
                ),
                const SizedBox(height: AppSpacing.md),
              ],

              // ── Datos ────────────────────────────────────────
              if (_reemplazaOtro) ...[
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.warningSurface,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: Text(
                    'Este pedido ya tenía el comprobante N° ${_elegida!.shalomOrden}. '
                    'Si guardas, se reemplaza.',
                    style: AppTextStyles.bodySmall,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              TextFormField(
                controller: _nroOrden,
                onChanged: (_) => setState(() {}),
                enabled: !ocupado,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Nro. de orden',
                  prefixIcon: const Icon(Icons.tag_rounded),
                  helperText: _leido != null &&
                          _leido!.orden.isNotEmpty &&
                          !_leido!.ordenConfirmada
                      ? 'Revisa que coincida con el comprobante'
                      : null,
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Falta el Nro. de orden' : null,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _codigo,
                enabled: !ocupado,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Código',
                  prefixIcon: Icon(Icons.qr_code_rounded),
                  helperText: 'Revisa letras parecidas: 0/O · 1/I · 5/S',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Falta el código' : null,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _clave,
                enabled: !ocupado,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(largoClaveShalom),
                ],
                textInputAction: TextInputAction.done,
                style: AppTextStyles.priceLg.copyWith(letterSpacing: 4),
                decoration: const InputDecoration(
                  labelText: 'Clave (4 números)',
                  prefixIcon: Icon(Icons.key_rounded),
                  helperText: 'La clave secreta para recoger: no sale en el comprobante',
                ),
                validator: validarClaveShalom,
              ),
              const SizedBox(height: AppSpacing.xl),

              // ── Acciones ─────────────────────────────────────
              FilledButton.icon(
                onPressed: ocupado || _elegida == null
                    ? null
                    : () => _guardar(enviar: true),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.whatsappDark,
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                ),
                icon: _guardando
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: AppColors.surface),
                      )
                    : const Icon(Icons.send_rounded, size: 18),
                label: Text(_guardando ? 'Guardando…' : 'Guardar y enviar a la clienta'),
              ),
              const SizedBox(height: AppSpacing.xs),
              TextButton(
                onPressed: ocupado || _elegida == null
                    ? null
                    : () => _guardar(enviar: false),
                child: const Text('Solo guardar'),
              ),
            ],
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
      return Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.warningSurface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
        child: const Text(
          'No hay pedidos Shalom pendientes de entregar.',
          style: AppTextStyles.bodySmall,
        ),
      );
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
