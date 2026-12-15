// Tanda Shalom Pro: los envíos elegidos en Shalom Pro en una sola pantalla.
// Una clave para todos, las fotos de los vouchers juntas (cada una va sola
// con su envío), "Guardar todos" y luego "Enviar" por clienta. Lógica en
// providers/tanda_shalom_pro_provider.dart: aquí solo UI.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/core/utils/tanda_shalom_pro.dart';
import 'package:perfuteca/features/ventas/providers/shalom_provider.dart';
import 'package:perfuteca/features/ventas/providers/tanda_shalom_pro_provider.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/features/ventas/widgets/cambio_estado_snackbar.dart';
import 'package:perfuteca/features/ventas/widgets/envio_shalom_sheet.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// De dónde sacar fotos de vouchers.
enum _Fuente { galeria, escaner, camara }

class TandaShalomProScreen extends ConsumerStatefulWidget {
  const TandaShalomProScreen({super.key, required this.propuestas});

  /// Envíos elegidos en Shalom Pro, cada uno con su venta propuesta.
  final List<PropuestaShalomPro> propuestas;

  @override
  ConsumerState<TandaShalomProScreen> createState() =>
      _TandaShalomProScreenState();
}

class _TandaShalomProScreenState extends ConsumerState<TandaShalomProScreen> {
  final _clave = TextEditingController();

  /// Compartir abierto: un doble toque en "Enviar" no abre dos paneles.
  bool _compartiendo = false;

  TandaShalomProNotifier get _tanda =>
      ref.read(tandaShalomProProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Tras el primer frame: Riverpod no deja cambiar un provider mientras se
    // construye la pantalla.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _tanda.iniciar(widget.propuestas, clave: '');
      await _tanda.cargarClaveSugerida();
      if (!mounted) return;
      _clave.text = ref.read(tandaShalomProProvider).clave;
    });
  }

  @override
  void dispose() {
    _clave.dispose();
    super.dispose();
  }

  void _aviso(String texto, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(texto),
      backgroundColor: error ? AppColors.error : null,
    ));
  }

  // ── Fotos ─────────────────────────────────────────────────────────────────

  /// Fotos de [fuente]: varias (galería, escáner) o una (cámara, o si
  /// [una]). Vacía si se cancela o falla (con aviso).
  Future<List<String>> _fotos(_Fuente fuente, {bool una = false}) async {
    try {
      switch (fuente) {
        case _Fuente.escaner:
          return await escanearDocumentoShalom(
              maxPaginas: una ? 1 : maxVouchersTanda);
        case _Fuente.galeria when !una:
          final fotos = await ImagePicker().pickMultiImage(
            maxWidth: 2000,
            imageQuality: 85,
            limit: maxVouchersTanda,
          );
          return [for (final f in fotos.take(maxVouchersTanda)) f.path];
        case _Fuente.galeria:
        case _Fuente.camara:
          final f = await ImagePicker().pickImage(
            source: fuente == _Fuente.camara
                ? ImageSource.camera
                : ImageSource.gallery,
            maxWidth: 2000,
            imageQuality: 85,
          );
          return [if (f != null) f.path];
      }
    } catch (_) {
      _aviso(switch (fuente) {
        _Fuente.escaner => 'El escáner no está disponible',
        _Fuente.camara => 'No se pudo abrir la cámara',
        _Fuente.galeria => 'No se pudo abrir la galería',
      });
      return const [];
    }
  }

  Future<_Fuente?> _elegirFuente({required bool varias}) {
    return showModalBottomSheet<_Fuente>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(varias ? 'Galería (elige varias)' : 'Galería'),
              onTap: () => Navigator.pop(ctx, _Fuente.galeria),
            ),
            ListTile(
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('Escanear'),
              onTap: () => Navigator.pop(ctx, _Fuente.escaner),
            ),
            if (!varias)
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Cámara'),
                onTap: () => Navigator.pop(ctx, _Fuente.camara),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _agregarFotos() async {
    final fuente = await _elegirFuente(varias: true);
    if (fuente == null || !mounted) return;
    final rutas = await _fotos(fuente);
    if (rutas.isEmpty || !mounted) return;
    await _tanda.agregarFotos(rutas);
    if (!mounted) return;
    await _ubicarSueltas();
  }

  /// Pregunta de quién es cada foto que no se pudo ubicar sola.
  Future<void> _ubicarSueltas() async {
    while (mounted) {
      final s = ref.read(tandaShalomProProvider);
      if (s.sinUbicar.isEmpty) return;
      final ruta = s.sinUbicar.first;
      final orden = await showDialog<String>(
        context: context,
        // Un toque fuera no debe tirar la foto sin querer.
        barrierDismissible: false,
        builder: (_) => _DeQuienEs(ruta: ruta, filas: s.filas),
      );
      if (!mounted) return;
      if (orden == null) {
        _tanda.descartarFoto(ruta);
      } else {
        _tanda.asignarFoto(ruta, orden);
      }
    }
  }

  Future<void> _fotoDeFila(FilaTandaPro f) async {
    final accion = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (f.foto != null)
              ListTile(
                leading: const Icon(Icons.zoom_in_rounded),
                title: const Text('Ver foto'),
                onTap: () => Navigator.pop(ctx, 'ver'),
              ),
            if (f.editable || f.guardada)
              ListTile(
                leading: const Icon(Icons.add_a_photo_outlined),
                title: Text(f.foto == null ? 'Poner foto' : 'Cambiar foto'),
                onTap: () => Navigator.pop(ctx, 'cambiar'),
              ),
            if (f.editable) ...[
              if (f.foto != null)
                ListTile(
                  leading: const Icon(Icons.hide_image_outlined),
                  title: const Text('Quitar foto'),
                  onTap: () => Navigator.pop(ctx, 'quitar'),
                ),
            ],
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (accion) {
      case 'ver':
        if (f.foto case final r?) verFotoComprobante(context, r);
      case 'quitar':
        _tanda.quitarFoto(f.orden);
      case 'cambiar':
        final fuente = await _elegirFuente(varias: false);
        if (fuente == null || !mounted) return;
        final rutas = await _fotos(fuente, una: true);
        if (rutas.isEmpty || !mounted) return;
        await _tanda.cambiarFoto(f.orden, rutas.first);
        // Ya guardada queda en la misma ruta: sin esto la miniatura seguiría
        // mostrando la foto anterior.
        if (ref.read(tandaShalomProProvider).filas
                .where((x) => x.orden == f.orden)
                .firstOrNull
                ?.foto
            case final r?) {
          await ResizeImage(FileImage(File(r)), width: _FotoChica.anchoCache)
              .evict();
          if (mounted) setState(() {});
        }
    }
  }

  Future<void> _quitarEnvio(FilaTandaPro f) async {
    final quitar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Quitar a ${f.envio.nombre.isEmpty ? f.orden : f.envio.nombre} '
            'de esta tanda?'),
        content: const Text('No se guarda ni se envía. Vuelve a salir la '
            'próxima vez que traigas de Shalom Pro.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (quitar == true && mounted) _tanda.quitarEnvio(f.orden);
  }

  // ── Venta ─────────────────────────────────────────────────────────────────

  Future<void> _elegirVenta(FilaTandaPro f) async {
    final pendientes =
        ref.read(pendientesAgrupadosProvider).valueOrNull?.de(GrupoEnvio.shalom) ??
            const <OrdenAgrupada>[];
    if (pendientes.isEmpty) {
      _aviso('No pude cargar tus ventas pendientes de Shalom.', error: true);
      return;
    }
    final enOtros = {
      for (final o in ref.read(tandaShalomProProvider).filas)
        if (o.orden != f.orden && o.venta != null) o.venta!.idCompra,
    };
    final venta = await showModalBottomSheet<OrdenAgrupada>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      builder: (_) => _ElegirVenta(
        envio: f.envio,
        candidatas: candidatasShalom(f.envio.comoComprobante, pendientes),
        enOtros: enOtros,
      ),
    );
    if (venta != null && mounted) _tanda.elegirVenta(f.orden, venta);
  }

  // ── Guardar y enviar ──────────────────────────────────────────────────────

  void _entregar(List<OrdenAgrupada> ventas) {
    if (ventas.isEmpty || !ref.read(tandaShalomProProvider).entregar) return;
    entregarVariasConDeshacer(
      container: ProviderScope.containerOf(context, listen: false),
      messenger: ScaffoldMessenger.of(context),
      ordenes: ventas,
    );
  }

  Future<void> _guardarTodos() async {
    FocusScope.of(context).unfocus();
    final hechas = await _tanda.guardarTodos();
    if (!mounted) return;
    _entregar(hechas);
    final fallidas = ref
        .read(tandaShalomProProvider)
        .filas
        .where((f) => f.estado == EstadoFilaPro.error)
        .length;
    if (fallidas > 0) {
      _aviso(
        fallidas == 1
            ? '1 envío no se guardó: revísalo en rojo.'
            : '$fallidas envíos no se guardaron: revísalos en rojo.',
        error: true,
      );
    }
  }

  Future<void> _reintentar(FilaTandaPro f) async {
    var permitir = false;
    if (f.repetida case final e?) {
      permitir = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Nro. de orden repetido'),
              content: Text(
                'El Nro. ${f.orden} ya está en la venta #${e.idVenta}'
                '${e.comprador.isEmpty ? '' : ' (${e.comprador})'}. '
                '¿Guardar igual?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Guardar igual'),
                ),
              ],
            ),
          ) ??
          false;
      if (!permitir || !mounted) return;
    }
    final v = await _tanda.reintentar(f.orden, permitirRepetida: permitir);
    if (!mounted) return;
    if (v != null) _entregar([v]);
  }

  Future<void> _enviar(FilaTandaPro f) async {
    if (_compartiendo) return;
    _compartiendo = true;
    final bool elegido;
    try {
      elegido = await compartirEnvioShalom(
        mensaje: _tanda.mensajeDe(f.orden),
        rutaFoto: f.foto,
      );
    } catch (_) {
      _aviso('No se pudo abrir Compartir. El mensaje quedó copiado.',
          error: true);
      return;
    } finally {
      _compartiendo = false;
    }
    // Cerró Compartir sin elegir chat: sigue pendiente de enviar.
    if (elegido && mounted) _tanda.marcarEnviada(f.orden);
  }

  // ── Salir ─────────────────────────────────────────────────────────────────

  Future<void> _salir() async {
    final s = ref.read(tandaShalomProProvider);
    if (s.guardando || s.leyendoFotos) {
      _aviso(s.guardando
          ? 'Espera a que termine de guardar.'
          : 'Espera a que termine de leer las fotos.');
      return;
    }
    final faltan = s.faltanEnviar;
    if (faltan > 0) {
      final salir = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(faltan == 1
              ? 'Falta 1 por enviar'
              : 'Faltan $faltan por enviar'),
          content: const Text(
            'Lo guardado queda guardado. Lo que no guardaste vuelve a salir la '
            'próxima vez que traigas de Shalom Pro.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Seguir aquí'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Salir'),
            ),
          ],
        ),
      );
      if (salir != true) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(tandaShalomProProvider);
    final algunaGuardada = s.filas.any((f) => f.guardada);
    final ocupado = s.guardando || s.leyendoFotos;
    final porGuardar = s.porGuardar.length;
    final conFoto = s.filas.where((f) => f.foto != null).length;

    // Primer frame: los envíos se cargan justo después (ver initState).
    if (!s.iniciada) {
      return Scaffold(
        appBar: AppBar(title: const Text('Envíos de Shalom Pro')),
        body: const Center(
            child: CircularProgressIndicator(color: AppColors.primary)),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _salir();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.filas.length == 1
              ? '1 envío de Shalom Pro'
              : '${s.filas.length} envíos de Shalom Pro'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            // ── Clave ──
            TextField(
              controller: _clave,
              // Ya guardada con una clave, no se cambia: el mensaje
              // diría otra.
              enabled: !algunaGuardada && !s.guardando,
              onChanged: _tanda.cambiarClave,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(largoClaveShalom),
              ],
              style: AppTextStyles.priceLg.copyWith(letterSpacing: 4),
              decoration: InputDecoration(
                labelText: 'Clave del día (4 números)',
                prefixIcon: const Icon(Icons.key_rounded),
                helperText: 'La misma para todas las clientas de hoy',
                errorText: s.clave.isEmpty || s.claveValida
                    ? null
                    : validarClaveShalom(s.clave),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            // ── Fotos ──
            FilledButton.tonalIcon(
              onPressed: ocupado || porGuardar == 0 ? null : _agregarFotos,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: Text(conFoto == 0
                  ? 'Agregar fotos de vouchers'
                  : 'Agregar más fotos ($conFoto de ${s.filas.length})'),
            ),
            const SizedBox(height: AppSpacing.xs),
            if (s.leyendoFotos) ...[
              const LinearProgressIndicator(color: AppColors.primary),
              const SizedBox(height: AppSpacing.xs),
              const Text('Ubicando cada foto con su clienta…',
                  style: AppTextStyles.bodySmall),
            ] else
              const Text(
                'Elige todas juntas: cada foto va sola con su clienta por el '
                'Nro. de orden.',
                style: AppTextStyles.bodySmall,
              ),
            CheckboxListTile(
              value: s.entregar,
              onChanged: algunaGuardada || ocupado
                  ? null
                  : (v) => _tanda.cambiarEntregar(v ?? false),
              title: const Text('Marcar entregadas al guardar'),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              activeColor: AppColors.primary,
            ),
            const SizedBox(height: AppSpacing.sm),

            // ── Envíos ──
            if (s.filas.isEmpty)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Text('No quedan envíos en esta tanda.',
                    textAlign: TextAlign.center, style: AppTextStyles.body),
              ),
            for (final f in s.filas) ...[
              _FilaEnvio(
                fila: f,
                repetida: f.venta != null &&
                    s.ventasRepetidas.contains(f.venta!.idCompra),
                ocupado: ocupado,
                onFoto: () => _fotoDeFila(f),
                onVenta: () => _elegirVenta(f),
                onQuitar: () => _quitarEnvio(f),
                onReintentar: () => _reintentar(f),
                onEnviar: () => _enviar(f),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: porGuardar > 0
                ? FilledButton.icon(
                    onPressed: s.puedeGuardar ? _guardarTodos : null,
                    icon: s.guardando
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: AppColors.surface),
                          )
                        : const Icon(Icons.save_outlined, size: 18),
                    label: Text(s.guardando
                        ? 'Guardando…'
                        : porGuardar == 1
                            ? 'Guardar 1 envío'
                            : 'Guardar los $porGuardar envíos'),
                  )
                : FilledButton(
                    onPressed: _salir,
                    child: Text(s.faltanEnviar == 0
                        ? 'Listo'
                        : s.faltanEnviar == 1
                            ? 'Falta 1 por enviar · Salir'
                            : 'Faltan ${s.faltanEnviar} por enviar · Salir'),
                  ),
          ),
        ),
      ),
    );
  }
}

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
