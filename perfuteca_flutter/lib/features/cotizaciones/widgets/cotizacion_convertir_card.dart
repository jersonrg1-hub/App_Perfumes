// Card compartida para convertir una cotización en venta — usada por
// CotizacionesTab (Estadísticas) y CotizacionesHoyScreen (Ventas › Hoy).
// Solo UI y estado del formulario: el registro, el borrador en disco y el
// parser de la cesta viven en convertir_cotizacion_provider.dart y
// models/cesta_parseada.dart.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/debouncer.dart';
import 'package:perfuteca/core/utils/validators.dart';
import 'package:perfuteca/features/cotizaciones/providers/convertir_cotizacion_provider.dart';
import 'package:perfuteca/features/cotizaciones/widgets/cotizacion_exito_dialog.dart';
import 'package:perfuteca/features/cotizaciones/widgets/cotizacion_form_widgets.dart';
import 'package:perfuteca/models/cesta_parseada.dart';
import 'package:perfuteca/models/cotizacion.dart';
import 'package:perfuteca/repositories/ventas_repository.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

// Quita un '@' inicial si el usuario lo tipeó al guardar el alias — evita
// mostrar '@@alias' cuando se le antepone el ícono/prefijo '@' en UI.
String _sinArroba(String alias) =>
    alias.startsWith('@') ? alias.substring(1) : alias;

class CotizacionConvertirCard extends ConsumerStatefulWidget {
  const CotizacionConvertirCard({super.key, required this.cotizacion});
  final CotizacionResponse cotizacion;

  @override
  ConsumerState<CotizacionConvertirCard> createState() =>
      _CotizacionConvertirCardState();
}

class _CotizacionConvertirCardState
    extends ConsumerState<CotizacionConvertirCard>
    with AutomaticKeepAliveClientMixin {
  // Mantiene viva solo la card expandida (o con texto tocado sin guardar):
  // sin esto, ListView.builder trata la card como "fuera de pantalla" y la
  // dispone (destruye su State) cada vez que el teclado se abre/cierra —
  // el resize del viewport hace que RenderSliverList la considere
  // momentáneamente fuera del cacheExtent, aunque el usuario nunca scrolleó.
  // Al recrearla, _expandido volvería a false y los TextEditingController
  // quedarían vacíos: la card "se minimiza" y el texto escrito desaparece.
  // Acotado a _expandido||_tocado (en vez de true fijo) para no anular la
  // virtualización del ListView en listas largas de cotizaciones.
  @override
  bool get wantKeepAlive => _expandido || _tocado;

  bool    _expandido       = false;
  bool    _registrando     = false;
  bool    _buscandoCliente = false;
  bool    _clienteNuevo    = false;
  bool    _confirmando     = false;
  // true solo si el usuario editó algo a mano (TextField.onChanged / Chips)
  // — a diferencia del listener de los controllers, NO se dispara cuando
  // _cargarDatosCliente() autocompleta un cliente conocido vía `.text = `.
  // Sin esta distinción, PopScope bloqueaba el back y mostraba "¿Descartar
  // datos?" solo por abrir la card de un cliente ya conocido, sin que el
  // usuario hubiera tocado nada.
  bool    _tocado          = false;
  // Evita apilar diálogos si el usuario dispara el back dos veces seguidas
  // (doble swipe desde el borde) antes de que el primero se resuelva.
  bool    _mostrandoConfirmSalida = false;
  // true si el borrador restaurado ya traía un método de pago propio —
  // evita que _cargarDatosCliente() lo pise después con el histórico del
  // cliente (ver _cargarDatosCliente).
  bool    _metodoPagoDesdeBorrador = false;
  String?          _error;

  final _compradorCtrl     = TextEditingController();
  final _direccionCtrl     = TextEditingController();
  final _distritoCtrl      = TextEditingController();
  // Solo se usa cuando la cotización se guardó con alias y sin celular —
  // la venta requiere celular, así que se pide aquí antes de registrar.
  final _celularNuevoCtrl  = TextEditingController();
  final _botonKey        = GlobalKey();
  // Key separada del formulario: comparten el mismo AnimatedSwitcher y
  // durante el crossfade ambos Row pueden estar montados a la vez —
  // reusar _botonKey en los dos causaba "Multiple widgets used the same
  // GlobalKey" al tocar Revisar pedido/Editar.
  final _botonConfirmKey = GlobalKey();
  // Coalesce las escrituras a SharedPreferences: sin esto, cada tecla de un
  // TextField dispara un jsonEncode + write a disco propio.
  final _guardarDebounce = Debouncer(const Duration(milliseconds: 500));
  late final ValueNotifier<bool> _formValidoNotifier;
  late final List<String> _lineas;
  String _tipoEnvio  = '';
  String _metodoPago = 'Yape';

  // Si la cotización ya tenía celular, se usa tal cual. Si no (se guardó
  // solo con alias), se usa el que el usuario llena en el campo nuevo.
  bool get _requiereCelularNuevo => widget.cotizacion.celular.isEmpty;
  String get _celularResuelto => widget.cotizacion.celular.isNotEmpty
      ? widget.cotizacion.celular
      : _celularNuevoCtrl.text.trim();

  // Para mostrar en el header: celular si existe, si no el alias, si no vacío.
  // _sinArroba evita '@@alias' si el usuario ya tipeó el '@' al guardar.
  String get _identificadorMostrado => widget.cotizacion.celular.isNotEmpty
      ? widget.cotizacion.celular
      : ((widget.cotizacion.alias ?? '').isNotEmpty
          ? '@${_sinArroba(widget.cotizacion.alias!)}'
          : '');

  // true si el usuario tiene el form abierto con datos que se perderían si
  // el back (botón o swipe desde el borde) saca de esta pantalla — usado
  // para bloquear ese pop con PopScope y no perder la venta a medio llenar.
  bool get _tieneCambiosSinGuardar =>
      _expandido && !_registrando && (_tocado || _confirmando);

  @override
  void initState() {
    super.initState();
    _lineas = lineasCotizacion(widget.cotizacion.items);
    _formValidoNotifier = ValueNotifier<bool>(false);
    // 'Anulado' nunca vuelve a ser convertible — sin esto, su borrador
    // (si el usuario alguna vez llegó a abrir el form antes de anularla)
    // queda huérfano en SharedPreferences para siempre.
    if (widget.cotizacion.estado == 'Anulado') _borrarBorrador();
    _compradorCtrl.addListener(_checkForm);
    _direccionCtrl.addListener(_checkForm);
    _distritoCtrl.addListener(_checkForm);
    _celularNuevoCtrl.addListener(_checkForm);
  }

  // Solo edición real del usuario debe activar el guard de PopScope — se
  // pasa como onChanged de los TextField (no se dispara con `.text = ` de
  // _cargarDatosCliente) y desde los onSelect explícitos de los Chips.
  void _marcarTocado() {
    if (!_tocado) setState(() => _tocado = true);
    _guardarDebounce.run(_guardarBorrador);
  }

  // Ver BorradorVentaStore: el borrador sobrevive al cierre de la app.
  String get _idCotizacion => widget.cotizacion.idCotizacion;

  Future<void> _guardarBorrador() => BorradorVentaStore.guardar(
        _idCotizacion,
        BorradorVenta(
          comprador:    _compradorCtrl.text,
          direccion:    _direccionCtrl.text,
          distrito:     _distritoCtrl.text,
          celularNuevo: _celularNuevoCtrl.text,
          tipoEnvio:    _tipoEnvio,
          metodoPago:   _metodoPago,
        ),
      );

  Future<void> _restaurarBorrador() async {
    final b = await BorradorVentaStore.cargar(_idCotizacion);
    if (b == null || !mounted) return;
    setState(() {
      if (b.comprador.isNotEmpty)    _compradorCtrl.text    = b.comprador;
      if (b.direccion.isNotEmpty)    _direccionCtrl.text    = b.direccion;
      if (b.distrito.isNotEmpty)     _distritoCtrl.text     = b.distrito;
      if (b.celularNuevo.isNotEmpty) _celularNuevoCtrl.text = b.celularNuevo;
      if (b.tipoEnvio.isNotEmpty)    _tipoEnvio             = b.tipoEnvio;
      if (b.metodoPago.isNotEmpty) {
        _metodoPago = b.metodoPago;
        _metodoPagoDesdeBorrador = true;
      }
      _tocado = true;
    });
    _checkForm();
  }

  Future<void> _borrarBorrador() => BorradorVentaStore.borrar(_idCotizacion);

  void _checkForm() {
    final celularOk = !_requiereCelularNuevo ||
        esCelularPeruValido(_celularNuevoCtrl.text);
    _formValidoNotifier.value =
        _compradorCtrl.text.trim().isNotEmpty &&
        _direccionCtrl.text.trim().isNotEmpty &&
        _tipoEnvio.isNotEmpty &&
        celularOk;
  }

  @override
  void dispose() {
    // El debounce cancela cualquier guardado pendiente — sin este flush, salir
    // de la card dentro de los 500ms de la última tecla perdería esa edición.
    // _guardarBorrador() arma el jsonEncode leyendo los controllers de forma
    // síncrona antes de su único await, así que es seguro llamarlo aquí
    // mismo, antes de disponer esos controllers en las líneas de abajo.
    _guardarDebounce.dispose();
    if (_tocado) _guardarBorrador();
    _compradorCtrl.dispose();
    _direccionCtrl.dispose();
    _distritoCtrl.dispose();
    _celularNuevoCtrl.dispose();
    _formValidoNotifier.dispose();
    super.dispose();
  }

  Future<void> _cargarDatosCliente() async {
    final celular = widget.cotizacion.celular;
    // !mounted: ahora se llama encadenado tras el await de
    // _restaurarBorrador() (ver onTap) — si el usuario cierra la card durante
    // ese gap async, este setState de abajo correría sobre un State ya
    // desmontado sin este guard.
    if (celular.isEmpty || !mounted) return;
    setState(() { _buscandoCliente = true; _clienteNuevo = false; });
    try {
      final cliente =
          await ref.read(ventasRepositoryProvider).getClientePrevio(celular);
      if (cliente != null && mounted) {
        setState(() {
          if (_compradorCtrl.text.trim().isEmpty) {
            _compradorCtrl.text = cliente.comprador;
          }
          if (_direccionCtrl.text.trim().isEmpty) {
            _direccionCtrl.text = cliente.direccion;
          }
          if (_distritoCtrl.text.trim().isEmpty && cliente.distrito.isNotEmpty) {
            _distritoCtrl.text = cliente.distrito;
          }
          if (_tipoEnvio.isEmpty) _tipoEnvio = cliente.tipoEnvio;
          if (!_metodoPagoDesdeBorrador) _metodoPago = cliente.metodoPago;
        });
        // _tipoEnvio no es un TextEditingController — su cambio arriba no
        // dispara los listeners que llaman _checkForm(). Sin esto, el botón
        // "Revisar pedido" puede quedar deshabilitado aunque el formulario
        // ya esté completo tras el autocompletado.
        _checkForm();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_botonKey.currentContext != null) {
            Scrollable.ensureVisible(
              _botonKey.currentContext!,
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOut,
            );
          }
        });
      } else if (mounted) {
        setState(() => _clienteNuevo = true);
      }
    } catch (_) {
      // Silencioso — el usuario puede llenar manualmente
    } finally {
      if (mounted) setState(() => _buscandoCliente = false);
    }
  }

  Future<void> _registrar() async {
    // Capturados ANTES de cualquier await: el registro puede tardar varios
    // segundos y la card desmontarse a mitad. `ref` deja de ser usable tras
    // dispose(), pero el container y el Navigator del tab siguen vivos — así
    // la confirmación al usuario y los invalidate() NO se saltan solo porque
    // el widget ya no está en pantalla.
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    // Snapshot también de la cotización: ListView.builder reutiliza sus
    // elementos por índice, así que tras el await este State puede tener un
    // widget.cotizacion distinto (otra cotización) si la lista se reordenó.
    final cotizacion = widget.cotizacion;
    // Snapshot de los campos del form — leerlos de los controllers después
    // de un await es fragil si la card se desmonta (dispose() ya corrió).
    final comprador  = _compradorCtrl.text.trim();
    final direccion  = _direccionCtrl.text.trim();
    final distrito   = _distritoCtrl.text.trim();
    final celular    = _celularResuelto;
    final tipoEnvio  = _tipoEnvio;
    final metodoPago = _metodoPago;
    setState(() { _registrando = true; _error = null; });

    final resultado = await convertirCotizacionEnVenta(
      container,
      cotizacion: cotizacion,
      comprador:  comprador,
      celular:    celular,
      direccion:  direccion,
      distrito:   distrito,
      tipoEnvio:  tipoEnvio,
      metodoPago: metodoPago,
    );

    switch (resultado) {
      case ConversionOk(:final idVenta, :final cesta, :final syncOk):
        // Además de _registrando, apagar _confirmando/_tocado: si no, esta
        // card queda con _tieneCambiosSinGuardar=true después de una venta
        // ya registrada — PopScope seguiría bloqueando el back con
        // "¿Descartar datos?" aunque no haya nada que descartar.
        if (mounted) {
          setState(() {
            _registrando = false;
            _confirmando = false;
            _tocado      = false;
          });
        }
        // Diálogo SIEMPRE, no solo cuando mounted: ListView.builder reutiliza
        // sus elementos por índice, y al invalidar las listas un reorden
        // puede resetear el estado local de esta card aunque siga montada —
        // dejando el botón de WhatsApp inalcanzable. El diálogo no depende
        // de ese árbol.
        if (navigator.mounted) {
          mostrarDialogoExitoVenta(
            navigator.context,
            container:    container,
            idVenta:      idVenta,
            idCotizacion: cotizacion.idCotizacion,
            cesta:        cesta,
            comprador:    comprador,
            celular:      celular,
            tipoEnvio:    tipoEnvio,
            direccion:    direccion,
            distrito:     distrito,
            metodoPago:   metodoPago,
            itemsStr:     cotizacion.items ?? '',
            total:        cotizacion.total ?? 0,
            estadoSincOkInicial: syncOk,
          );
        }
        invalidarTrasVenta(container);
      case ConversionError(:final mensaje, :final yaConvertida):
        if (!mounted) return;
        setState(() {
          _registrando = false;
          _error       = mensaje;
          _confirmando = false;
          // Si ya existe una venta para esta cotización (la ganó otro
          // registro concurrente), no dejar _tocado=true — PopScope seguiría
          // pidiendo "¿Descartar datos?" sobre un formulario que ya no se
          // muestra (el banner de "aceptada" ocupa su lugar).
          if (yaConvertida) _tocado = false;
        });
    }
  }

  // Confirma antes de descartar datos sin guardar si el back (botón o swipe
  // desde el borde) intenta sacar de esta pantalla con la card expandida.
  Future<void> _onPopInvoked(bool didPop, Object? result) async {
    if (didPop || _mostrandoConfirmSalida) return;
    _mostrandoConfirmSalida = true;
    final bool? descartar;
    try {
      descartar = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('¿Descartar datos?'),
          content: const Text(
              'Tienes datos sin guardar de esta venta. Si sales ahora se perderán.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Seguir editando'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Descartar y salir'),
            ),
          ],
        ),
      );
    } finally {
      _mostrandoConfirmSalida = false;
    }
    if (descartar != true || !mounted) return;
    _borrarBorrador();
    setState(() {
      _expandido   = false;
      _confirmando = false;
      _tocado      = false;
      _compradorCtrl.clear();
      _direccionCtrl.clear();
      _distritoCtrl.clear();
      _celularNuevoCtrl.clear();
      _tipoEnvio = '';
    });
    // setState solo agenda el rebuild — si se llama maybePop() ya mismo, el
    // PopScope de este frame todavía tiene canPop:false (calculado con los
    // campos viejos) y bloquea el segundo intento, mostrando el diálogo de
    // nuevo. Se espera al post-frame callback para que el rebuild ya haya
    // corrido y canPop refleje los campos ya vacíos.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final esAceptada =
        ref.watch(cotizacionesAceptadasSesionProvider
                .select((s) => s.contains(widget.cotizacion.idCotizacion))) ||
            widget.cotizacion.estado?.toLowerCase().startsWith('aceptad') ==
                true;

    return PopScope(
      // esAceptada cubre el caso general (no solo los paths que ya
      // resetean _tocado a mano arriba): esta misma cotización puede
      // convertirse desde OTRA card — ej. la de CotizacionesTab en
      // Estadísticas, si ambas pantallas están vivas a la vez por el
      // IndexedStack del shell — mientras esta sigue expandida con
      // _tocado=true. Sin esto, PopScope seguiría pidiendo "¿Descartar
      // datos?" sobre una venta que ya quedó guardada por el otro lado.
      canPop: esAceptada || !_tieneCambiosSinGuardar,
      onPopInvokedWithResult: _onPopInvoked,
      child: AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        decoration: BoxDecoration(
          color: esAceptada && !_expandido
              ? AppColors.successSurface
              : AppColors.surface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border: Border.all(
            color: esAceptada && !_expandido
                ? AppColors.stockOk.withValues(alpha: 0.3)
                : (_expandido ? AppColors.primary : AppColors.primaryLight),
            width: _expandido ? 1.5 : 1,
          ),
          boxShadow: const [
            BoxShadow(
                color: AppColors.shadowColor,
                blurRadius: 4,
                offset: Offset(0, 2))
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Cabecera (siempre visible, tappeable) ───────────────────
            Semantics(
              button: true,
              label: esAceptada
                  ? 'Cotización ${widget.cotizacion.idCotizacion}, aceptada'
                  : 'Cotización ${widget.cotizacion.idCotizacion} · $_identificadorMostrado · S/${widget.cotizacion.total?.toStringAsFixed(2) ?? '0'}. Toca para convertir a venta.',
              child: InkWell(
                onTap: esAceptada
                    ? null
                    : () {
                        final abriendo = !_expandido;
                        setState(() {
                          _expandido   = !_expandido;
                          if (!abriendo) _confirmando = false;
                        });
                        if (abriendo) {
                          // Reset explícito: sin esto, tras descartar un
                          // borrador y reabrir la card, el flag quedaría en
                          // true por el ciclo anterior y bloquearía para
                          // siempre el autocompletado real del cliente,
                          // aunque ya no exista ningún borrador que lo
                          // justifique.
                          _metodoPagoDesdeBorrador = false;
                          // Esperar a que el borrador termine de restaurarse
                          // (incluye _metodoPagoDesdeBorrador) ANTES de pedir
                          // el cliente — si corrieran en paralelo, cuál de
                          // los dos setState corre último quedaría a merced
                          // del scheduler, no del dato más confiable.
                          _restaurarBorrador().then((_) => _cargarDatosCliente());
                        }
                      },
                mouseCursor: esAceptada
                    ? SystemMouseCursors.basic
                    : SystemMouseCursors.click,
                splashColor: AppColors.primaryLight,
                highlightColor: AppColors.primaryPale,
                borderRadius: _expandido
                    ? const BorderRadius.vertical(
                        top: Radius.circular(AppSpacing.radiusMd))
                    : BorderRadius.circular(AppSpacing.radiusMd),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        // Badge ID
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.primaryPale,
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusSm),
                          ),
                          child: Text(
                            widget.cotizacion.idCotizacion,
                            style: AppTextStyles.bodySmall.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryDark),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        // Celular o alias — lo que se haya guardado
                        if (widget.cotizacion.celular.isNotEmpty) ...[
                          const Icon(Icons.phone_outlined,
                              size: 12, color: AppColors.textMuted),
                          const SizedBox(width: AppSpacing.xs),
                          Flexible(
                            child: Text(widget.cotizacion.celular,
                                style: AppTextStyles.bodySmall
                                    .copyWith(color: AppColors.textSecondary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ),
                        ] else if ((widget.cotizacion.alias ?? '').isNotEmpty) ...[
                          const Icon(Icons.alternate_email_rounded,
                              size: 12, color: AppColors.textMuted),
                          const SizedBox(width: AppSpacing.xs),
                          Flexible(
                            child: Text(widget.cotizacion.alias!,
                                style: AppTextStyles.bodySmall
                                    .copyWith(color: AppColors.textSecondary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ),
                        ],
                        const Spacer(),
                        EstadoPill(aceptada: esAceptada),
                      ]),
                      const SizedBox(height: AppSpacing.xs + 2),
                      Row(children: [
                        const Spacer(),
                        // Total
                        if (widget.cotizacion.total != null)
                          Text(
                            'S/ ${widget.cotizacion.total!.toStringAsFixed(2)}',
                            style: AppTextStyles.price.copyWith(
                                fontSize: 14, color: AppColors.primaryDark),
                          ),
                        const SizedBox(width: AppSpacing.xs),
                        if (!esAceptada)
                          AnimatedRotation(
                            turns: _expandido ? 0.5 : 0,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 20,
                                color: AppColors.textMuted),
                          ),
                      ]),
                      // Perfumes de la cotización — solo colapsada: expandida
                      // ya los repite CotizacionMiniResumen dentro del formulario.
                      if (_lineas.isNotEmpty && !_expandido) ...[
                        const SizedBox(height: AppSpacing.xs + 2),
                        ..._lineas.map((l) => Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Row(children: [
                                const Icon(Icons.circle,
                                    size: 4, color: AppColors.primary),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(l,
                                      style: AppTextStyles.bodySmall.copyWith(
                                          color: AppColors.textSecondary,
                                          fontSize: 11)),
                                ),
                              ]),
                            )),
                      ],
                      // Hint cuando está colapsado
                      if (!_expandido && !esAceptada) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Row(children: [
                          const Icon(Icons.sell_outlined,
                              size: 12, color: AppColors.primary),
                          const SizedBox(width: 4),
                          Text('Toca para convertir a venta',
                              style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 11)),
                        ]),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            // ── Formulario expandible ───────────────────────────────────
            if (_expandido) ...[
              const Divider(height: 1, color: AppColors.primaryLight),
              if (_buscandoCliente) ...[
                const SizedBox(height: 3),
                const LinearProgressIndicator(
                  minHeight: 2,
                  backgroundColor: AppColors.primaryPale,
                  color: AppColors.primary,
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              CotizacionMiniResumen(lineas: _lineas, total: widget.cotizacion.total),
              if (!_buscandoCliente && _clienteNuevo) ...[
                const SizedBox(height: AppSpacing.sm),
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md),
                  child: Row(children: [
                    const Icon(Icons.person_add_outlined,
                        size: 13, color: AppColors.gold),
                    const SizedBox(width: AppSpacing.xs + 1),
                    Text('Cliente nuevo · llena los datos',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.gold,
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        )),
                  ]),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              const Divider(height: 1, color: AppColors.primaryLight),
              if (esAceptada)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.all(AppSpacing.md),
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.successSurface,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    border: Border.all(
                        color: AppColors.stockOk.withValues(alpha: 0.4)),
                  ),
                  child: Row(children: [
                    const Icon(Icons.check_circle_rounded,
                        color: AppColors.stockOk, size: 18),
                    const SizedBox(width: AppSpacing.sm),
                    Text('Esta cotización ya fue convertida en venta',
                        style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.stockOk,
                            fontWeight: FontWeight.w600)),
                  ]),
                )
              else
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: _confirmando
                      ? ConfirmacionInline(
                          key: const ValueKey('confirm'),
                          comprador:   _compradorCtrl.text.trim(),
                          celular:     _celularResuelto,
                          tipoEnvio:   _tipoEnvio,
                          direccion:   _direccionCtrl.text.trim(),
                          distrito:    _distritoCtrl.text.trim(),
                          metodoPago:  _metodoPago,
                          total:       widget.cotizacion.total,
                          botonKey:    _botonConfirmKey,
                          registrando: _registrando,
                          error:       _error,
                          onEditar:    () => setState(() => _confirmando = false),
                          onConfirmar: _registrar,
                        )
                      : Padding(
                          key: const ValueKey('form'),
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                const Icon(Icons.edit_note_rounded,
                                    size: 14, color: AppColors.primary),
                                const SizedBox(width: 4),
                                Text('Completa los datos para la venta',
                                    style: AppTextStyles.notasLabel.copyWith(
                                        color: AppColors.primary, fontSize: 12)),
                              ]),
                              const SizedBox(height: AppSpacing.md),
                              if (_requiereCelularNuevo) ...[
                                const CotizacionFieldLabel(
                                    'Celular del cliente',
                                    Icons.phone_outlined),
                                CotizacionField(
                                  controller: _celularNuevoCtrl,
                                  hint: '987654321',
                                  keyboardType: TextInputType.phone,
                                  maxLength: 9,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  onChanged: (_) => _marcarTocado(),
                                ),
                              ],
                              const CotizacionFieldLabel(
                                  'Nombre del comprador',
                                  Icons.person_outline_rounded),
                              CotizacionField(
                                controller: _compradorCtrl,
                                hint: 'Nombre completo',
                                capitalization: TextCapitalization.words,
                                onChanged: (_) => _marcarTocado(),
                              ),
                              const CotizacionFieldLabel(
                                  'Dirección de entrega',
                                  Icons.location_on_outlined),
                              CotizacionField(
                                controller: _direccionCtrl,
                                hint: 'Jr. Los Jardines 123',
                                capitalization: TextCapitalization.words,
                                onChanged: (_) => _marcarTocado(),
                              ),
                              const CotizacionFieldLabel(
                                  'Distrito/Provincia', Icons.map_outlined),
                              CotizacionField(
                                controller: _distritoCtrl,
                                hint: 'Ej: Lima, Arequipa',
                                capitalization: TextCapitalization.words,
                                onChanged: (_) => _marcarTocado(),
                              ),
                              const CotizacionFieldLabel(
                                  'Tipo de envío',
                                  Icons.local_shipping_outlined),
                              Chips(
                                opciones: const ['Shalom', 'Motorizado'],
                                valor: _tipoEnvio,
                                onSelect: (v) {
                                  setState(() { _tipoEnvio = v; _tocado = true; });
                                  _checkForm();
                                  _guardarDebounce.run(_guardarBorrador);
                                },
                              ),
                              const CotizacionFieldLabel(
                                  'Método de pago', Icons.payment_outlined),
                              Chips(
                                opciones: const [
                                  'Yape', 'Plin', 'Transferencia', 'Tarjeta'
                                ],
                                valor: _metodoPago,
                                onSelect: (v) {
                                  setState(() {
                                    _metodoPago = v;
                                    _metodoPagoDesdeBorrador = true;
                                    _tocado = true;
                                  });
                                  _guardarDebounce.run(_guardarBorrador);
                                },
                              ),
                              const SizedBox(height: AppSpacing.md),
                              ValueListenableBuilder<bool>(
                                valueListenable: _formValidoNotifier,
                                builder: (context, formValido, _) =>
                                    Row(key: _botonKey, children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: _registrando
                                          ? null
                                          : () => setState(() {
                                                _expandido   = false;
                                                _confirmando = false;
                                                _error       = null;
                                              }),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppColors.textMuted,
                                        side: const BorderSide(
                                            color: AppColors.primaryLight),
                                      ),
                                      child: const Text('Cancelar'),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    flex: 2,
                                    child: BotonRevisarPedido(
                                      habilitado: formValido && !_registrando,
                                      onPressed: () =>
                                          setState(() => _confirmando = true),
                                    ),
                                  ),
                                ]),
                              ),
                            ],
                          ),
                        ),
                ),
            ],
          ],
        ),
      ),
      ),
    );
  }
}
