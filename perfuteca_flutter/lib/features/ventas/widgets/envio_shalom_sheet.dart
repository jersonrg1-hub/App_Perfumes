import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/features/ventas/providers/shalom_provider.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/features/ventas/widgets/cambio_estado_snackbar.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Comprobante Shalom de una venta pendiente. Con [orden] la venta ya está
/// elegida (botón de la tarjeta); sin [orden] se escanea primero y la venta
/// se busca entre las pendientes de Shalom por nombre y agencia. Si la venta
/// está pendiente se puede marcar entregada al guardar (con "Deshacer"); si
/// no, en modo escaneo se ofrece "Escanear otro". Con varios vouchers
/// escaneados juntos ([tanda]) el sheet se reabre con el siguiente.
Future<void> mostrarEnvioShalom(
  BuildContext context, {
  OrdenAgrupada? orden,
  TandaShalom? tanda,
}) async {
  // Capturados antes: la tarjeta que abrió el sheet puede desmontarse.
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final navigator = Navigator.of(context);
  final r = await showModalBottomSheet<_ResultadoEnvio>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSpacing.radiusLg),
      ),
    ),
    builder: (_) => EnvioShalomSheet(orden: orden, tanda: tanda),
  );
  if (r == null) {
    // Cerrado a medias una tanda de Shalom Pro ya empezada: avisar qué falta.
    if (tanda != null && tanda.numero > 1 && navigator.mounted) {
      await _resumenTanda(navigator.context, tanda);
    }
    return;
  }

  final texto = r.texto;
  if (texto != null) {
    final entregar = r.entregar;
    if (entregar != null) {
      cambiarEstadoConDeshacer(
        container: container,
        messenger: messenger,
        orden: entregar,
        nuevoEstado: 'Entregado',
        texto: '$texto · entregada',
      );
    } else {
      // "Escanear otro" solo al terminar: en tanda el siguiente se abre solo.
      // Tras una tanda de Shalom Pro no: ahí no se escaneó nada.
      final escaneo = orden == null &&
          (r.siguiente?.terminada ?? true) &&
          tanda?.envioActual == null;
      messenger.showSnackBar(SnackBar(
        content: Text(texto),
        backgroundColor: r.aviso ? AppColors.warning : null,
        // Más tiempo en modo escaneo: al volver de WhatsApp aún se ve la acción.
        duration: Duration(seconds: escaneo ? 8 : 4),
        persist: false,
        action: escaneo
            ? SnackBarAction(
                label: 'Escanear otro',
                onPressed: () {
                  if (context.mounted) mostrarEnvioShalom(context);
                },
              )
            : null,
      ));
    }
  }

  // Con el context del Navigator, no el del botón: al marcar entregada la
  // última pendiente Shalom el botón "Escanear" desaparece y la tanda se
  // cortaría.
  final siguiente = r.siguiente;
  if (siguiente == null || !navigator.mounted) return;
  if (!siguiente.terminada) {
    await mostrarEnvioShalom(navigator.context, tanda: siguiente);
  } else {
    await _resumenTanda(navigator.context, siguiente);
  }
}

/// Al terminar una tanda de Shalom Pro con envíos sin guardar: cuáles
/// quedaron y "Reabrir" para guardarlos ahora.
Future<void> _resumenTanda(BuildContext context, TandaShalom tanda) async {
  final texto = resumenTandaPro(tanda);
  if (texto == null) return;
  final navigator = Navigator.of(context);
  final reabrir = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Tanda de Shalom Pro'),
      content: Text(texto),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Listo'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(tanda.sinGuardar.length == 1
              ? 'Reabrir'
              : 'Reabrir los ${tanda.sinGuardar.length}'),
        ),
      ],
    ),
  );
  final otra = TandaShalom.dePro(tanda.sinGuardar, ventas: tanda.ventas);
  if (reabrir != true || otra == null || !navigator.mounted) return;
  await mostrarEnvioShalom(navigator.context, tanda: otra);
}

/// Lo que devuelve el sheet al cerrarse (null = cerrado sin guardar: termina
/// la tanda). [texto] null = se saltó el voucher. [entregar]: la venta a
/// marcar entregada, si se pidió. [siguiente]: lo que queda de la tanda
/// (puede venir [TandaShalom.terminada]: entonces va el resumen).
typedef _ResultadoEnvio = ({
  String? texto,
  bool aviso,
  OrdenAgrupada? entregar,
  TandaShalom? siguiente,
});

class EnvioShalomSheet extends ConsumerStatefulWidget {
  const EnvioShalomSheet({super.key, this.orden, this.tanda});
  final OrdenAgrupada? orden;

  /// Vouchers escaneados juntos; el primero es el de este sheet.
  final TandaShalom? tanda;

  @override
  ConsumerState<EnvioShalomSheet> createState() => _EnvioShalomSheetState();
}

class _EnvioShalomSheetState extends ConsumerState<EnvioShalomSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _nroOrden = TextEditingController(text: widget.orden?.shalomOrden ?? '');
  late final _codigo = TextEditingController(text: widget.orden?.shalomCodigo ?? '');
  late final _clave = TextEditingController(text: widget.orden?.shalomClave ?? '');
  final _claveFocus = FocusNode();
  final _ordenFocus = FocusNode();

  /// La orden más alta ya guardada: si la leída no cuadra, va en ámbar.
  ({String orden, DateTime fecha})? _ultimaOrden;

  /// Foto recién tomada/elegida (aún no guardada en la carpeta de la app).
  String? _fotoNueva;
  bool _leyendo = false;
  bool _guardando = false;

  /// Lectura de la última foto: avisos de "revisa", orden de la lista y lo
  /// que puso en los campos (ver [aplicarLectura]).
  ComprobanteShalom? _leido;
  List<CandidataShalom>? _candidatas;
  OrdenAgrupada? _elegida;

  /// Con la venta ya elegida (desde la tarjeta): el comprobante leído no se
  /// parece a esa venta. Evita mandarle a una clienta el paquete de otra.
  bool _noCoincide = false;

  /// Marcar la venta entregada al guardar. Por defecto sí: el comprobante
  /// existe recién al despachar, que es cuando ella la marca entregada.
  bool _marcarEntregada = true;

  /// Tanda en curso (la recibida, o la que empieza al escanear varios).
  TandaShalom? _tanda;

  @override
  void initState() {
    super.initState();
    _elegida = widget.orden;
    _tanda = widget.tanda;
    final t = _tanda;
    final envio = t?.envioActual;
    if (envio != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _aplicarEnvioPro(envio));
    } else if (t != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _leerFoto(t.actual));
    }
    if ((widget.orden?.shalomClave ?? '').trim().isEmpty) {
      ref.read(claveShalomStoreProvider).sugerida().then((c) {
        if (mounted && _clave.text.isEmpty) setState(() => _clave.text = c);
      }, onError: (_) {});
    }
    ref.read(ultimaOrdenShalomStoreProvider).leer().then((u) {
      if (mounted && u != null) setState(() => _ultimaOrden = u);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _nroOrden.dispose();
    _codigo.dispose();
    _clave.dispose();
    _claveFocus.dispose();
    _ordenFocus.dispose();
    super.dispose();
  }

  /// Pendientes Shalom, sin las ya guardadas en esta tanda.
  List<OrdenAgrupada> _pendientesShalom(AsyncValue<OrdenesPorEnvio> v) {
    final todas = v.valueOrNull?.de(GrupoEnvio.shalom) ?? const <OrdenAgrupada>[];
    final fuera = _tanda?.guardadas ?? const <String>{};
    return fuera.isEmpty
        ? todas
        : todas.where((o) => !fuera.contains(o.idCompra)).toList();
  }

  /// La venta elegida con los datos más recientes: si Pendientes se recargó
  /// con el sheet abierto, la instancia guardada puede estar desactualizada.
  OrdenAgrupada? get _elegidaActual {
    final e = _elegida;
    if (e == null) return null;
    final frescas =
        _pendientesShalom(ref.read(pendientesAgrupadosProvider));
    for (final o in frescas) {
      if (o.idCompra == e.idCompra) return o;
    }
    return e;
  }

  bool get _puedeMarcarEntregada =>
      _elegida?.estado?.trim().toLowerCase() == 'pendiente';

  /// Escáner de documentos: recorta y deja nítido el voucher (mejor OCR).
  /// Varios vouchers a la vez: solo en modo escaneo y fuera de una tanda
  /// (dentro de una, otra foto reemplaza la del voucher actual).
  bool get _admiteVarios => widget.orden == null && _tanda == null;

  Future<void> _escanearDocumento() async {
    final List<String> rutas;
    try {
      rutas = await escanearDocumentoShalom(
          maxPaginas: _admiteVarios ? maxVouchersTanda : 1);
    } catch (_) {
      _aviso('No se pudo abrir el escáner. Usa "Cámara" o "Galería".');
      return;
    }
    await _empezar(rutas);
  }

  /// Envío traído de Shalom Pro: orden y código ya vienen exactos.
  bool get _modoPro => _tanda?.envioActual != null;

  /// Una foto: se lee aquí. Varias: empieza una tanda con la primera. En
  /// modo Shalom Pro la foto solo acompaña el mensaje: no se lee.
  Future<void> _empezar(List<String> rutas) async {
    if (rutas.isEmpty || !mounted) return;
    if (_modoPro) {
      setState(() => _fotoNueva = rutas.first);
      return;
    }
    final t = TandaShalom.desde(rutas);
    if (t != null) setState(() => _tanda = t);
    await _leerFoto(rutas.first);
  }

  Future<void> _tomarFoto(ImageSource fuente) async {
    final List<String> rutas;
    try {
      if (fuente == ImageSource.gallery && _admiteVarios) {
        final fotos = await ImagePicker().pickMultiImage(
          maxWidth: 2000,
          imageQuality: 85,
          limit: maxVouchersTanda,
        );
        rutas = [for (final f in fotos.take(maxVouchersTanda)) f.path];
      } else {
        final foto = await ImagePicker().pickImage(
          source: fuente,
          maxWidth: 2000, // de sobra para leer el texto, sin fotos de 10 MB
          imageQuality: 85,
        );
        rutas = [if (foto != null) foto.path];
      }
    } catch (_) {
      _aviso('No se pudo abrir la ${fuente == ImageSource.camera ? 'cámara' : 'galería'}');
      return;
    }
    await _empezar(rutas);
  }

  /// Llena el formulario con un envío de Shalom Pro y busca su venta, igual
  /// que con una foto leída pero sin OCR.
  void _aplicarEnvioPro(EnvioShalomPro envio) {
    if (!mounted) return;
    final leido = envio.comoComprobante;
    final r = aplicarLectura(
      leido: leido,
      leidoAnterior: null,
      ordenActual: _nroOrden.text,
      codigoActual: _codigo.text,
      ordenFija: widget.orden,
      pendientes: _pendientesShalom(ref.read(pendientesAgrupadosProvider)),
      candidatasPrevias: _candidatas,
      elegidaPrevia: _elegida,
    );
    // La venta que se vio propuesta en la lista de Shalom Pro, si sigue
    // pendiente; si no, la automática sin las propuestas a otros envíos.
    final tanda = _tanda;
    final candidatas = r.candidatas;
    final elegida = widget.orden != null || tanda == null || candidatas == null
        ? r.elegida
        : ventaParaEnvioPro(
            candidatas: candidatas,
            propuesta: tanda.ventaPropuesta,
            reservadas: tanda.ventasReservadas,
          );
    setState(() {
      _leido = leido;
      _nroOrden.text = r.orden;
      _codigo.text = r.codigo;
      _candidatas = r.candidatas;
      _elegida = elegida;
      _noCoincide = r.noCoincide;
    });
    // Orden y código ya están: solo falta la clave.
    if (_clave.text.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _claveFocus.requestFocus();
      });
    }
  }

  /// Lee la foto [ruta] y aplica lo leído al formulario.
  Future<void> _leerFoto(String ruta) async {
    if (!mounted) return;
    setState(() {
      _fotoNueva = ruta;
      _leyendo = true;
    });

    ComprobanteShalom? leido;
    try {
      leido = await leerComprobanteShalom(ruta);
    } catch (_) {
      leido = null;
    }
    if (!mounted) return;

    final r = aplicarLectura(
      leido: leido,
      leidoAnterior: _leido,
      ordenActual: _nroOrden.text,
      codigoActual: _codigo.text,
      ordenFija: widget.orden,
      pendientes: _pendientesShalom(ref.read(pendientesAgrupadosProvider)),
      candidatasPrevias: _candidatas,
      elegidaPrevia: _elegida,
    );
    setState(() {
      _leyendo = false;
      _leido = leido;
      _nroOrden.text = r.orden;
      _codigo.text = r.codigo;
      _candidatas = r.candidatas;
      _elegida = r.elegida;
      _noCoincide = r.noCoincide;
    });

    final algoLeido = leido != null &&
        (leido.ordenParaCampo.isNotEmpty || leido.codigo.isNotEmpty);
    // El 9.º dígito va pegado a la C de "CÓDIGO": a veces el OCR se lo come
    // y quedan los 8 primeros en el campo.
    final faltaUltimo = leido != null &&
        leido.orden.isEmpty &&
        leido.ordenParcial.isNotEmpty &&
        _nroOrden.text == leido.ordenParcial;
    final falta = leido == null || leido.orden.isEmpty || leido.codigo.isEmpty;
    if (faltaUltimo) {
      _avisoLecturaIncompleta(
        'Falta el último número de la orden (sale pegado a «CÓDIGO»). '
        'Escríbelo${leido.codigo.isEmpty ? ' y también el código' : ''}.',
        leido.texto,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _ordenFocus.requestFocus();
        _nroOrden.selection = TextSelection.collapsed(offset: _nroOrden.text.length);
      });
      return;
    }
    if (falta) {
      _avisoLecturaIncompleta(
        algoLeido
            ? 'No pude leer ${leido.orden.isEmpty ? 'el Nro. de orden' : 'el código'}. Escríbelo a mano.'
            : 'No pude leer el comprobante. Escribe los datos a mano o toma otra foto.',
        leido?.texto ?? '',
      );
    }
    if (algoLeido && _clave.text.isEmpty) {
      // La clave es lo único que falta escribir. Tras el frame: el campo
      // estaba deshabilitado mientras se leía y aún no acepta el foco.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _claveFocus.requestFocus();
      });
    }
  }

  Future<void> _guardar({required bool enviar, bool permitirRepetida = false}) async {
    if (!_formKey.currentState!.validate()) return;
    final orden = _elegidaActual!;
    final nroOrden = _nroOrden.text.trim();
    final codigo = _codigo.text.trim().toUpperCase();
    final clave = _clave.text.trim();
    final entregar = _puedeMarcarEntregada && _marcarEntregada ? orden : null;
    final navigator = Navigator.of(context);
    setState(() => _guardando = true);

    final String? foto;
    try {
      foto = await ref.read(envioShalomProvider.notifier).guardar(
            orden: orden,
            nroOrden: nroOrden,
            codigo: codigo,
            clave: clave,
            fotoNueva: _fotoNueva,
            permitirRepetida: permitirRepetida,
          );
    } catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      if (e is OrdenShalomRepetidaException) {
        if (await _confirmarRepetida(nroOrden, e) && mounted) {
          await _guardar(enviar: enviar, permitirRepetida: true);
        }
        return;
      }
      _aviso(_mensajeError(e), error: true);
      return;
    }
    if (!mounted) return;

    final tanda = _tanda;
    final prefijo = tanda == null ? '' : '${tanda.numero}/${tanda.total} · ';
    final siguiente = tanda?.avanzar(guardada: orden.idCompra);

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
        if (!mounted) return;
        navigator.pop<_ResultadoEnvio>((
          texto: '${prefijo}Datos guardados, pero no se pudo abrir Compartir. '
              'El mensaje quedó copiado.',
          aviso: true,
          entregar: entregar,
          siguiente: siguiente,
        ));
        return;
      }
    }
    if (!mounted) return;
    navigator.pop<_ResultadoEnvio>((
      texto: enviar
          ? '${prefijo}Datos de #${orden.idCompra} guardados · mensaje copiado'
          : '${prefijo}Datos Shalom de #${orden.idCompra} guardados',
      aviso: false,
      entregar: entregar,
      siguiente: siguiente,
    ));
  }

  Future<bool> _confirmarRepetida(
      String nroOrden, OrdenShalomRepetidaException e) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nro. de orden repetido'),
        content: Text(
          'El Nro. $nroOrden ya está en la venta #${e.idVenta}'
          '${e.comprador.isEmpty ? '' : ' (${e.comprador})'}. ¿Guardar igual?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Guardar igual'),
          ),
        ],
      ),
    );
    return r ?? false;
  }

  String _mensajeError(Object e) {
    if (e is ServerException && e.statusCode == 409) {
      return 'Esta venta cambió en la hoja. Cierra, recarga Pendientes '
          'e intenta de nuevo.';
    }
    if (e is NetworkException) return e.message;
    return 'No se pudieron guardar los datos. Intenta de nuevo.';
  }

  /// "En el comprobante: NOMBRE · AGENCIA", para comparar con la venta
  /// elegida. null si la lectura no trajo destinatario.
  String? get _textoLeido {
    final l = _leido;
    if (l == null || l.destinatario.isEmpty) return null;
    final agencia = agenciaDeZona(l.zonaDestino);
    return 'En el comprobante: ${l.destinatario}'
        '${agencia.isEmpty ? '' : ' · $agencia'}';
  }

  /// La orden no tiene 9 dígitos, o vino del OCR sin confirmarse (las dos
  /// pasadas no leyeron lo mismo y no apareció dos veces en el comprobante).
  bool get _ordenDudosa {
    final o = _nroOrden.text.trim();
    if (o.isEmpty || o == _elegida?.shalomOrden?.trim()) return false;
    if (o.length != 9 || _ordenFueraDeRango) return true;
    final l = _leido;
    return l != null && l.orden == o && !l.ordenConfirmada;
  }

  /// La orden no cuadra con la última guardada (cifra del medio mal leída).
  bool get _ordenFueraDeRango {
    final o = _nroOrden.text.trim();
    if (o == _elegida?.shalomOrden?.trim()) return false;
    // Exacta de Shalom Pro: puede ser de un envío de hace días, más baja.
    if (o == _tanda?.envioActual?.orden) return false;
    return ordenFueraDeRango(
      orden: o,
      ultima: _ultimaOrden?.orden,
      fechaUltima: _ultimaOrden?.fecha,
      hoy: DateTime.now(),
    );
  }

  /// Aviso ámbar del código (letra que Shalom no usa, o las dos pasadas del
  /// OCR no coincidieron). null si se ve bien o es el ya guardado.
  String? get _avisoCodigo {
    final c = _codigo.text.trim();
    if (c == _elegida?.shalomCodigo?.trim()) return null;
    if (c == _tanda?.envioActual?.codigo) return null;
    return avisoCodigoShalom(c, _leido);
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

  /// Aviso de lectura incompleta con "Ver texto": muestra lo que leyó el OCR
  /// para poder copiarlo y ver qué letra confundió.
  void _avisoLecturaIncompleta(String mensaje, String textoOcr) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(mensaje),
      duration: const Duration(seconds: 6),
      persist: false,
      action: textoOcr.trim().isEmpty
          ? null
          : SnackBarAction(
              label: 'Ver texto',
              onPressed: () {
                if (mounted) _mostrarTextoOcr(textoOcr);
              },
            ),
    ));
  }

  void _mostrarTextoOcr(String texto) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Texto leído'),
        content: SingleChildScrollView(child: SelectableText(texto)),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: texto));
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Copiar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fotoGuardada = widget.orden == null
        ? null
        : ref.watch(fotoComprobanteProvider(widget.orden!.idCompra)).valueOrNull;
    final foto = _fotoNueva ?? fotoGuardada;
    final ocupado = _leyendo || _guardando;
    // watch: si Pendientes se recarga con el sheet abierto, la lista se
    // actualiza (antes quedaba la de cuando se abrió).
    final pendientes = widget.orden == null
        ? _pendientesShalom(ref.watch(pendientesAgrupadosProvider))
        : const <OrdenAgrupada>[];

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
              Text(
                _tanda == null
                    ? 'Comprobante Shalom'
                    : '${_modoPro ? 'Shalom Pro' : 'Comprobante Shalom'} · '
                        '${_tanda!.numero} de ${_tanda!.total}',
                style: AppTextStyles.heading2,
              ),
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
                _Miniatura(ruta: foto),
                const SizedBox(height: AppSpacing.sm),
              ],
              FilledButton.tonalIcon(
                onPressed: ocupado ? null : _escanearDocumento,
                icon: const Icon(Icons.document_scanner_outlined, size: 18),
                label: Text(_modoPro
                    ? (foto == null ? 'Foto del voucher (opcional)' : 'Cambiar foto')
                    : (foto == null ? 'Escanear voucher' : 'Escanear otro voucher')),
              ),
              if (_modoPro) ...[
                const SizedBox(height: AppSpacing.xs),
                const Text(
                  'Orden y código vienen de Shalom Pro. La foto solo acompaña '
                  'el mensaje a la clienta.',
                  style: AppTextStyles.bodySmall,
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: ocupado ? null : () => _tomarFoto(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: const Text('Cámara'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: ocupado ? null : () => _tomarFoto(ImageSource.gallery),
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
                _Aviso(
                  'Ojo: el comprobante parece ser de '
                  '${_leido?.destinatario ?? 'otra persona'}, '
                  'no de ${widget.orden!.comprador ?? 'esta clienta'}. '
                  'Revisa antes de guardar.',
                ),
                const SizedBox(height: AppSpacing.md),
              ],

              // ── Venta ────────────────────────────────────────
              if (widget.orden == null) ...[
                _SelectorVenta(
                  candidatas: _candidatas ??
                      [for (final o in pendientes) CandidataShalom(o, 0)],
                  elegida: _elegida,
                  buscada: _candidatas != null,
                  enabled: !ocupado,
                  onChanged: (o) => setState(() => _elegida = o),
                ),
                if (_tanda?.envioActual case final e?) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _ComparaPro(envio: e, venta: _elegida),
                ] else if (_textoLeido case final t?) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(t, style: AppTextStyles.bodySmall),
                ],
                const SizedBox(height: AppSpacing.md),
              ],

              // ── Datos ────────────────────────────────────────
              if (_reemplazaOtro) ...[
                _Aviso(
                  'Este pedido ya tenía el comprobante N° ${_elegida!.shalomOrden}. '
                  'Si guardas, se reemplaza.',
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              TextFormField(
                controller: _nroOrden,
                focusNode: _ordenFocus,
                onChanged: (_) => setState(() {}),
                enabled: !ocupado,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(9),
                ],
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Nro. de orden',
                  prefixIcon: const Icon(Icons.tag_rounded),
                  // Ámbar: número sin confirmar o de largo raro. Revisarlo
                  // contra la foto antes de mandárselo a la clienta.
                  filled: _ordenDudosa,
                  fillColor: AppColors.warningSurface,
                  enabledBorder: _ordenDudosa
                      ? const UnderlineInputBorder(
                          borderSide: BorderSide(color: AppColors.warning, width: 2),
                        )
                      : null,
                  helperText: !_ordenDudosa
                      ? null
                      : _nroOrden.text.trim().length == 8
                          ? 'Falta el último número: sale pegado a «CÓDIGO»'
                          : _ordenFueraDeRango
                              ? 'No cuadra con la última guardada '
                                  '(${_ultimaOrden!.orden}): revisa cada número'
                              : 'Revisa que coincida con el comprobante',
                  helperStyle: const TextStyle(color: AppColors.warning),
                ),
                // Un número ya guardado (de antes de exigir 9 dígitos) no
                // debe impedir reenviar el comprobante.
                validator: (v) => v != null &&
                        v.trim().isNotEmpty &&
                        v.trim() == _elegida?.shalomOrden?.trim()
                    ? null
                    : validarOrdenShalom(v),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _codigo,
                onChanged: (_) => setState(() {}),
                enabled: !ocupado,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                  LengthLimitingTextInputFormatter(largoCodigoShalom),
                  TextInputFormatter.withFunction((_, nuevo) =>
                      nuevo.copyWith(text: nuevo.text.toUpperCase())),
                ],
                decoration: InputDecoration(
                  labelText: 'Código (4 letras o números)',
                  prefixIcon: const Icon(Icons.qr_code_rounded),
                  // Ámbar como la orden: letra que Shalom no usa o lectura
                  // sin confirmar.
                  filled: _avisoCodigo != null,
                  fillColor: AppColors.warningSurface,
                  enabledBorder: _avisoCodigo != null
                      ? const UnderlineInputBorder(
                          borderSide: BorderSide(color: AppColors.warning, width: 2),
                        )
                      : null,
                  helperText: _avisoCodigo ?? 'Shalom solo usa 3 7 9 C D H J K M N P T W',
                  helperStyle:
                      _avisoCodigo != null ? const TextStyle(color: AppColors.warning) : null,
                ),
                validator: validarCodigoShalom,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _clave,
                focusNode: _claveFocus,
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
              if (_puedeMarcarEntregada) ...[
                const SizedBox(height: AppSpacing.sm),
                CheckboxListTile(
                  value: _marcarEntregada,
                  onChanged: ocupado
                      ? null
                      : (v) => setState(() => _marcarEntregada = v ?? false),
                  title: const Text('Marcar como entregada al guardar'),
                  subtitle: const Text('Podrás deshacerlo unos segundos',
                      style: AppTextStyles.bodySmall),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  activeColor: AppColors.primary,
                ),
              ],
              const SizedBox(height: AppSpacing.lg),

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
              if (_tanda case final t?)
                TextButton(
                  onPressed: ocupado
                      ? null
                      : () => Navigator.of(context).pop<_ResultadoEnvio>((
                            texto: null,
                            aviso: false,
                            entregar: null,
                            siguiente: t.avanzar(),
                          )),
                  child: Text(t.numero < t.total
                      ? 'Saltar este voucher'
                      : 'Saltar y terminar'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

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

/// Foto del comprobante; al tocarla se abre en pantalla completa con zoom
/// para revisar letras parecidas del código.
class _Miniatura extends StatelessWidget {
  const _Miniatura({required this.ruta});
  final String ruta;

  void _ampliar(BuildContext context) {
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

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Ampliar foto del comprobante',
      child: GestureDetector(
        onTap: () => _ampliar(context),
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

/// Shalom Pro y la venta elegida uno sobre otro, para ver de un vistazo que
/// son la misma clienta y la misma agencia.
class _ComparaPro extends StatelessWidget {
  const _ComparaPro({required this.envio, required this.venta});
  final EnvioShalomPro envio;
  final OrdenAgrupada? venta;

  @override
  Widget build(BuildContext context) {
    final v = venta;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fila('Shalom Pro', envio.nombre, envio.destino),
          const SizedBox(height: AppSpacing.xs),
          v == null
              ? const Text('Venta: elige una arriba', style: AppTextStyles.bodySmall)
              : _fila('Venta', v.comprador ?? '—', v.direccion ?? ''),
        ],
      ),
    );
  }

  Widget _fila(String de, String nombre, String lugar) => Text.rich(
        TextSpan(
          style: AppTextStyles.bodySmall,
          children: [
            TextSpan(text: '$de: ', style: const TextStyle(fontWeight: FontWeight.w600)),
            TextSpan(text: nombre.isEmpty ? '—' : nombre),
            if (lugar.isNotEmpty) TextSpan(text: ' · $lugar'),
          ],
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
}
