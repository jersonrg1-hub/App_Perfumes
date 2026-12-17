// Shalom Pro dentro de la app: la usuaria inicia sesión ella misma (la
// sesión queda en el navegador interno mientras Shalom la mantenga) y la app
// lee "Seguimiento de envíos" para traer orden y código exactos, sin OCR.
// Nada pasa por el backend ni se guarda la contraseña. El navegador interno
// solo abre páginas https de Shalom y no da permisos (cámara, ubicación,
// archivos) a la página.

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/agradecer_cuando.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/features/ventas/providers/shalom_provider.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/features/ventas/screens/tanda_shalom_pro_screen.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Abre Shalom Pro y, si la usuaria elige envíos, los guarda y manda juntos
/// en [TandaShalomProScreen].
Future<void> traerDeShalomPro(BuildContext context) async {
  final navigator = Navigator.of(context);
  final elegidas = await navigator.push<List<PropuestaShalomPro>>(
    MaterialPageRoute(builder: (_) => const ShalomProScreen()),
  );
  if (elegidas == null || elegidas.isEmpty || !navigator.mounted) return;
  await navigator.push<void>(
    MaterialPageRoute(
      builder: (_) => TandaShalomProScreen(propuestas: elegidas),
    ),
  );
}

/// Abre Shalom Pro para revisar en Seguimiento de envíos cuáles de
/// [ordenes] (Nro. de orden → código, Shalom por agradecer) ya recogió el
/// cliente. Null si la usuaria cerró sin revisar.
Future<ResultadoRevisionShalom?> revisarEnShalomPro(
  BuildContext context,
  Map<String, String?> ordenes,
) =>
    Navigator.of(context).push<ResultadoRevisionShalom>(
      MaterialPageRoute(
        builder: (_) => ShalomProScreen(revisarOrdenes: ordenes),
      ),
    );

class ShalomProScreen extends ConsumerStatefulWidget {
  const ShalomProScreen({super.key, this.revisarOrdenes});

  /// Modo revisión (Agradecer): solo lee las órdenes de Seguimiento, sin
  /// "Ver detalle" ni propuestas, y devuelve un [ResultadoRevisionShalom].
  final Map<String, String?>? revisarOrdenes;

  @override
  ConsumerState<ShalomProScreen> createState() => _ShalomProScreenState();
}

/// Lo que la lectura necesita de la API: pendientes (para proponer la
/// venta) y órdenes ya guardadas (para no repetirlas).
typedef _DatosVentas = ({
  List<OrdenAgrupada> pendientes,
  Set<String> guardadas,
  bool pendientesOk,
});

class _ShalomProScreenState extends ConsumerState<ShalomProScreen> {
  InAppWebViewController? _web;
  bool _cargando = true;
  bool _leyendo = false;
  String _url = '';

  /// Error de la página principal (sin internet, Shalom caído): se muestra
  /// en vez de la página de error del navegador.
  String? _errorCarga;

  /// Cambia si el proceso del navegador se cae: crea un WebView nuevo.
  int _webKey = 0;

  /// Entre el toque y el inicio de la lectura: un doble toque no lee dos veces.
  bool _iniciando = false;

  /// Lectura en curso, para cortarla en la página si se pasa de tiempo.
  int _nLectura = 0;

  /// Se tocó "Leer envíos" fuera de Seguimiento y la app fue a abrirlo: si
  /// al volver a tocar sigue sin estar ahí (Shalom cambió la dirección), se
  /// lee donde esté.
  bool _yaFueASeguimiento = false;

  /// Pendientes y órdenes guardadas pedidas al abrir la pantalla: se cargan
  /// mientras Shalom Pro abre (o mientras ella inicia sesión) y la primera
  /// lectura no espera a la API. Las siguientes piden datos frescos.
  Future<_DatosVentas>? _datosPrecargados;

  /// "Ver detalle" leídos / por leer mientras se lee (null: aún en la lista).
  (int, int)? _progreso;

  /// Leer sola la primera vez que se llega a Seguimiento de envíos (o tras
  /// iniciar sesión, si la página la pedía).
  bool _leerAlLlegar = true;

  bool get _enSeguimiento => _url.contains('/seguimientoenvios');

  bool get _revisar => widget.revisarOrdenes != null;

  void _quizasLeerSola() {
    if (_enSeguimiento) _yaFueASeguimiento = false;
    if (!_leerAlLlegar || _leyendo || !_enSeguimiento) return;
    _leerAlLlegar = false;
    _leer(sola: true);
  }

  @override
  void initState() {
    super.initState();
    // Tras el primer frame: Riverpod no deja refrescar un provider mientras
    // se construye la pantalla.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Revisar no usa pendientes ni órdenes guardadas.
      if (mounted && !_revisar) _datosPrecargados ??= _cargarDatos();
    });
    // Solo en una compilación de diagnóstico
    // (--dart-define=INSPECCIONAR_WEB=true): deja ver la página desde la
    // laptop (chrome://inspect). Nunca en el APK normal.
    if (const bool.fromEnvironment('INSPECCIONAR_WEB')) {
      InAppWebViewController.setWebContentsDebuggingEnabled(true);
    }
  }

  /// Pendientes y órdenes ya guardadas, en paralelo (antes iban una tras
  /// otra: con Render despertando eran hasta 50 s). Cada una con tope de
  /// tiempo; si falla, la lectura sigue con lo que haya.
  Future<_DatosVentas> _cargarDatos() async {
    final pendientesOk = ref
        .read(pendientesProvider.future)
        .timeout(const Duration(seconds: 25))
        .then((_) => true, onError: (_) => false);
    final guardadas = ref
        .refresh(ordenesShalomYaGuardadasProvider.future)
        .catchError((_) => <String>{});
    final ok = await pendientesOk;
    final g = await guardadas;
    final pendientes = !mounted
        ? const <OrdenAgrupada>[]
        : ref
                .read(pendientesAgrupadosProvider)
                .valueOrNull
                ?.de(GrupoEnvio.shalom) ??
            const <OrdenAgrupada>[];
    return (
      pendientes: pendientes,
      guardadas: g,
      pendientesOk: ok,
    );
  }

  /// [sola]: lectura al llegar a la página; si Shalom pide iniciar sesión
  /// no avisa nada (ya se ve el formulario) y vuelve a leer sola después.
  Future<void> _leer({bool sola = false}) async {
    final web = _web;
    if (web == null || _leyendo || _iniciando) return;
    _iniciando = true;
    final WebUri? url;
    try {
      url = await web.getUrl().catchError((_) => null);
    } finally {
      _iniciando = false;
    }
    if (!mounted || _leyendo) return;
    // La lectura solo se inyecta en Shalom Pro, nunca en otra página.
    if (!esPaginaShalomPro(url)) {
      // Sola no navega: evita ir y volver sin fin si Shalom redirige.
      if (!sola) _irASeguimiento(leerAlLlegar: true);
      return;
    }
    // Fuera de Seguimiento: ir allá y leer al llegar, en vez de pedirle
    // que lo abra ella. Una vez: si Shalom cambió la dirección, se lee aquí.
    if (!sola && !_enSeguimiento && !_yaFueASeguimiento) {
      _yaFueASeguimiento = true;
      _irASeguimiento(leerAlLlegar: true);
      return;
    }
    setState(() {
      _leyendo = true;
      _progreso = null;
    });
    if (_revisar) {
      await _revisarEnvios(web, sola: sola);
      return;
    }
    // Primero las ya guardadas: a esas el JS no les abre "Ver detalle".
    // Pendientes también hace falta cargado: si no, ninguna venta se propone.
    final precargados = _datosPrecargados;
    _datosPrecargados = null;
    var datos = await (precargados ?? _cargarDatos());
    // La precarga falló (Render despertando al abrir): a estas alturas ya
    // suele responder, se pide otra vez.
    if (precargados != null && !datos.pendientesOk && mounted) {
      datos = await _cargarDatos();
    }
    if (!mounted) return;
    final detalles = ref.read(detallesShalomProProvider);
    final guardadas = datos.guardadas;
    final pendientes = datos.pendientes;
    final nLectura = ++_nLectura;
    LecturaShalomPro lectura;
    var fallo = false;
    try {
      // Tope: "Ver detalle" ya se corta a los 60 s dentro de la página.
      final r = await web.callAsyncJavaScript(
        functionBody: jsLeerShalomPro,
        arguments: {
          'lectura': '$nLectura',
          'saltar': {
            ...ordenesYaGuardadas(pendientes, guardadas),
            ...detalles.keys,
          }.toList(),
        },
      ).timeout(const Duration(seconds: 120));
      lectura = lecturaDeShalomPro(r?.value?.toString());
      fallo = r?.error != null;
    } catch (_) {
      lectura = const LecturaShalomPro();
      fallo = true;
      // Que la lectura vieja no siga abriendo detalles en la página.
      web
          .evaluateJavascript(source: jsCortarLecturaShalomPro)
          .catchError((_) => null);
    }
    if (!mounted) return;
    setState(() {
      _leyendo = false;
      _progreso = null;
    });

    // Lo ya leído en otra pasada completa a los que hoy no abrieron detalle.
    final envios = [
      for (final e in lectura.envios) e.conDetalleDe(detalles[e.orden]),
    ];
    for (final e in envios) {
      if (e.tieneDetalle) detalles[e.orden] = e;
    }
    if (sola && lectura.sesionCerrada) {
      _leerAlLlegar = true;
      return;
    }
    if (envios.isEmpty) {
      _aviso(mensajeLecturaVacia(
        lectura,
        enSeguimiento: _enSeguimiento,
        fallo: fallo,
      ));
      return;
    }
    final propuestas = propuestasShalomPro(
      envios,
      pendientes: pendientes,
      ordenesGuardadas: guardadas,
    );
    if (propuestas.isEmpty) {
      _aviso(envios.length == 1
          ? 'Leí 1 envío en Shalom Pro y ya está guardado.'
          : 'Leí ${envios.length} envíos en Shalom Pro y ya están todos guardados.');
      return;
    }
    final elegidos = await showModalBottomSheet<List<PropuestaShalomPro>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppSpacing.radiusLg)),
      ),
      builder: (_) => _ElegirEnvios(
        propuestas: propuestas,
        sinPendientes: !datos.pendientesOk,
      ),
    );
    if (!mounted || elegidos == null || elegidos.isEmpty) return;
    Navigator.of(context).pop(elegidos);
  }

  /// Modo revisión: lee solo las órdenes (rápido, sin "Ver detalle") y
  /// devuelve cuáles ya no están en Seguimiento. Una lectura dudosa avisa y
  /// no devuelve nada; Seguimiento vacío pide confirmar antes.
  Future<void> _revisarEnvios(
    InAppWebViewController web, {
    required bool sola,
  }) async {
    final nLectura = ++_nLectura;
    LecturaShalomPro lectura;
    var fallo = false;
    try {
      final r = await web.callAsyncJavaScript(
        functionBody: jsLeerShalomPro,
        arguments: {'lectura': '$nLectura', 'sinDetalle': true},
      ).timeout(const Duration(seconds: 60));
      lectura = lecturaDeShalomPro(r?.value?.toString());
      fallo = r?.error != null;
    } catch (_) {
      lectura = const LecturaShalomPro();
      fallo = true;
      web
          .evaluateJavascript(source: jsCortarLecturaShalomPro)
          .catchError((_) => null);
    }
    if (!mounted) return;
    setState(() {
      _leyendo = false;
      _progreso = null;
    });
    if (sola && lectura.sesionCerrada) {
      _leerAlLlegar = true;
      return;
    }
    final res = revisarRecogidos(
      lectura,
      ordenes: widget.revisarOrdenes!,
      fallo: fallo,
      enSeguimiento: _enSeguimiento,
    );
    if (!res.ok) {
      _aviso(res.error!);
      return;
    }
    if (res.requiereConfirmar) {
      final n = res.recogidas.length;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('No vi envíos en Seguimiento'),
          content: Text(n == 0
              ? '¿No tienes envíos en camino?'
              : '¿No tienes envíos en camino? Se marcará${n == 1 ? '' : 'n'} '
                  '$n pedido${n == 1 ? '' : 's'} como recogido${n == 1 ? '' : 's'}.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Sí, todos recogidos'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    Navigator.of(context).pop(res);
  }

  void _irASeguimiento({bool leerAlLlegar = false}) {
    if (leerAlLlegar) _leerAlLlegar = true;
    _web?.loadUrl(urlRequest: URLRequest(url: WebUri(urlSeguimientoShalomPro)));
  }

  /// Borra la sesión de Shalom Pro del navegador interno (cookies y datos
  /// guardados). Para cuando el celular cambia de manos.
  Future<void> _cerrarSesion() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Cerrar sesión de Shalom Pro?'),
        content: const Text(
            'La próxima vez tendrás que entrar otra vez con tu cuenta.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await CookieManager.instance().deleteAllCookies();
      await WebStorageManager.instance().deleteAllData();
    } catch (_) {
      if (mounted) _aviso('No pude cerrar la sesión. Intenta de nuevo.');
      return;
    }
    ref.read(detallesShalomProProvider).clear();
    if (!mounted) return;
    _aviso('Sesión de Shalom Pro cerrada.');
    _irASeguimiento();
  }

  /// Solo páginas https de Shalom. Lo demás (otro sitio, intent://, tel:,
  /// http) no se abre: avisa y se queda donde está.
  Future<NavigationActionPolicy> _filtrarNavegacion(NavigationAction a) async {
    if (!a.isForMainFrame || navegacionPermitidaShalomPro(a.request.url)) {
      return NavigationActionPolicy.ALLOW;
    }
    if (mounted) _aviso('Bloqueé un enlace que salía de Shalom Pro.');
    return NavigationActionPolicy.CANCEL;
  }

  void _aviso(String texto) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  /// Atrás del celular: primero retrocede dentro de Shalom Pro. Mientras
  /// lee no: cambiar de página corta la lectura (la X sí cierra).
  Future<void> _atras() async {
    if (_leyendo) {
      _aviso('Espera a que termine de leer, o toca la X para salir.');
      return;
    }
    final web = _web;
    if (web != null && await web.canGoBack()) {
      await web.goBack();
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _atras();
      },
      child: _pantalla(),
    );
  }

  Widget _pantalla() {
    return Scaffold(
      appBar: AppBar(
        // La X sale siempre; el atrás del celular retrocede en la página.
        leading: IconButton(
          tooltip: 'Cerrar',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Shalom Pro'),
        actions: [
          IconButton(
            tooltip: 'Ir a Seguimiento de envíos',
            icon: const Icon(Icons.local_shipping_outlined),
            onPressed: _leyendo ? null : _irASeguimiento,
          ),
          IconButton(
            tooltip: 'Recargar',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _leyendo ? null : () => _web?.reload(),
          ),
          PopupMenuButton<void>(
            tooltip: 'Más',
            enabled: !_leyendo,
            itemBuilder: (_) => [
              PopupMenuItem<void>(
                onTap: _cerrarSesion,
                child: const Text('Cerrar sesión de Shalom Pro'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_cargando || _leyendo)
            LinearProgressIndicator(
              color: AppColors.primary,
              value: switch (_progreso) {
                (final n, final total) when total > 0 => n / total,
                _ => null,
              },
            ),
          Expanded(
            // Mientras lee, la app abre y cierra "Ver detalle": un toque en
            // la página lo desordena.
            child: Stack(
              children: [
                IgnorePointer(
                  ignoring: _leyendo,
                  child: InAppWebView(
                    key: ValueKey(_webKey),
                    initialUrlRequest:
                        URLRequest(url: WebUri(urlSeguimientoShalomPro)),
                    initialSettings: InAppWebViewSettings(
                      javaScriptEnabled: true,
                      // El ticket llama a print() y abre pestañas: aquí no sirven.
                      supportMultipleWindows: false,
                      javaScriptCanOpenWindowsAutomatically: false,
                      // Solo Shalom por https ([_filtrarNavegacion]).
                      useShouldOverrideUrlLoading: true,
                      mixedContentMode:
                          MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
                      // La página no lee archivos del celular ni su ubicación.
                      allowFileAccess: false,
                      allowContentAccess: false,
                      geolocationEnabled: false,
                      safeBrowsingEnabled: true,
                    ),
                    shouldOverrideUrlLoading: (_, a) => _filtrarNavegacion(a),
                    // Cámara, micrófono, etc.: Shalom Pro no los necesita.
                    onPermissionRequest: (_, req) async => PermissionResponse(
                      resources: req.resources,
                      action: PermissionResponseAction.DENY,
                    ),
                    onReceivedError: (_, req, err) {
                      if (req.isForMainFrame != true ||
                          err.type == WebResourceErrorType.CANCELLED ||
                          !mounted) {
                        return;
                      }
                      setState(() => _errorCarga = switch (err.type) {
                            final t
                                when t == WebResourceErrorType.HOST_LOOKUP ||
                                    t ==
                                        WebResourceErrorType
                                            .NOT_CONNECTED_TO_INTERNET =>
                              'Sin internet. Revisa la conexión y reintenta.',
                            _ => 'No se pudo abrir Shalom Pro. Reintenta en un '
                                'momento.',
                          });
                    },
                    // Shalom caído (5xx) al abrir la página principal.
                    onReceivedHttpError: (_, req, res) {
                      if (req.isForMainFrame != true ||
                          (res.statusCode ?? 0) < 500 ||
                          !mounted) {
                        return;
                      }
                      setState(() => _errorCarga = 'Shalom Pro no responde '
                          '(error ${res.statusCode}). Reintenta en un momento.');
                    },
                    // El proceso del navegador se cayó (falta de memoria): sin
                    // esto Android cerraría la app. Se crea uno nuevo.
                    onRenderProcessGone: (_, __) {
                      if (!mounted) return;
                      setState(() {
                        _web = null;
                        _leyendo = false;
                        _progreso = null;
                        _cargando = true;
                        _webKey++;
                      });
                    },
                    onWebViewCreated: (c) {
                      _web = c;
                      c.addJavaScriptHandler(
                        handlerName: handlerProgresoShalomPro,
                        callback: (args) {
                          if (!mounted || !_leyendo || args.length < 2) {
                            return null;
                          }
                          final n = args[0], total = args[1];
                          if (n is num && total is num) {
                            setState(
                                () => _progreso = (n.toInt(), total.toInt()));
                          }
                          return null;
                        },
                      );
                    },
                    onLoadStart: (_, url) {
                      if (mounted) {
                        setState(() {
                          _cargando = true;
                          _errorCarga = null;
                        });
                      }
                    },
                    onLoadStop: (_, url) {
                      if (mounted) {
                        setState(() {
                          _cargando = false;
                          _url = url?.toString() ?? '';
                        });
                        _quizasLeerSola();
                      }
                    },
                    onUpdateVisitedHistory: (_, url, __) {
                      // Shalom Pro navega sin recargar (Vue): la URL cambia aquí.
                      if (!mounted) return;
                      setState(() => _url = url?.toString() ?? '');
                      _quizasLeerSola();
                    },
                  ),
                ),
                if (_errorCarga case final error?)
                  Positioned.fill(
                    child: _ErrorCarga(
                      mensaje: error,
                      onReintentar: () {
                        setState(() => _errorCarga = null);
                        _irASeguimiento();
                      },
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  // Siempre activo: si Shalom cambia la dirección de la
                  // página, la lectura sigue funcionando y el aviso orienta.
                  onPressed: _leyendo || _errorCarga != null ? null : _leer,
                  icon: Icon(
                      _revisar
                          ? Icons.fact_check_outlined
                          : Icons.download_rounded,
                      size: 18),
                  label: Text(_leyendo
                      ? switch (_progreso) {
                          (final n, final total) =>
                            'Leyendo detalle $n de $total…',
                          null => 'Leyendo envíos…',
                        }
                      : _revisar
                          ? (_enSeguimiento
                              ? 'Revisar envíos'
                              : 'Revisar envíos (abre Seguimiento de envíos)')
                          : _enSeguimiento
                              ? 'Leer envíos'
                              : 'Leer envíos (abre Seguimiento de envíos)'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// En lugar de la página de error del navegador: qué pasó y "Reintentar".
class _ErrorCarga extends StatelessWidget {
  const _ErrorCarga({required this.mensaje, required this.onReintentar});
  final String mensaje;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.surface,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded,
                  size: 40, color: AppColors.textMuted),
              const SizedBox(height: AppSpacing.md),
              Text(mensaje,
                  textAlign: TextAlign.center, style: AppTextStyles.body),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: onReintentar,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lista de envíos nuevos con su venta propuesta: marcados los probables.
class _ElegirEnvios extends StatefulWidget {
  const _ElegirEnvios({required this.propuestas, this.sinPendientes = false});
  final List<PropuestaShalomPro> propuestas;

  /// No cargaron las ventas pendientes: no hay venta propuesta.
  final bool sinPendientes;

  @override
  State<_ElegirEnvios> createState() => _ElegirEnviosState();
}

class _ElegirEnviosState extends State<_ElegirEnvios> {
  late final _marcados = {
    for (final p in widget.propuestas)
      if (p.probable) p.envio.orden,
  };

  @override
  Widget build(BuildContext context) {
    final elegidos = [
      for (final p in widget.propuestas)
        if (_marcados.contains(p.envio.orden)) p,
    ];
    final todos = elegidos.length == widget.propuestas.length;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Envíos nuevos en Shalom Pro',
                    style: AppTextStyles.heading2),
              ),
              if (widget.propuestas.length > 1)
                TextButton(
                  onPressed: () => setState(() => todos
                      ? _marcados.clear()
                      : _marcados
                          .addAll(widget.propuestas.map((p) => p.envio.orden))),
                  child: Text(todos ? 'Ninguno' : 'Todos'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            widget.sinPendientes
                ? 'No pude cargar tus ventas pendientes: en el siguiente paso '
                    'elige la venta de cada uno.'
                : 'Marcados: los que coinciden con una venta pendiente. En el '
                    'siguiente paso puedes cambiar la venta.',
            style: AppTextStyles.bodySmall.copyWith(
              color: widget.sinPendientes ? AppColors.warning : null,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final p in widget.propuestas)
                  CheckboxListTile(
                    value: _marcados.contains(p.envio.orden),
                    activeColor: AppColors.primary,
                    contentPadding: EdgeInsets.zero,
                    onChanged: (v) => setState(() => v == true
                        ? _marcados.add(p.envio.orden)
                        : _marcados.remove(p.envio.orden)),
                    title: Text(
                      p.envio.nombre.isEmpty ? 'Sin nombre' : p.envio.nombre,
                      style: AppTextStyles.body
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                    subtitle: _DetalleEnvio(p),
                    isThreeLine: true,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            onPressed: elegidos.isEmpty
                ? null
                : () => Navigator.of(context).pop(elegidos),
            child: Text(elegidos.length == 1
                ? 'Seguir con 1 envío'
                : 'Seguir con ${elegidos.length} envíos'),
          ),
        ],
      ),
    );
  }
}

/// Destino y estado, la venta propuesta y, en pequeño, orden y código.
class _DetalleEnvio extends StatelessWidget {
  const _DetalleEnvio(this.p);
  final PropuestaShalomPro p;

  @override
  Widget build(BuildContext context) {
    final e = p.envio;
    final lugar = [
      if (e.destino.isNotEmpty) e.destino,
      if (e.estado.isNotEmpty) e.estado,
    ].join(' · ');
    final venta = p.venta;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (lugar.isNotEmpty)
          Text(lugar,
              style: AppTextStyles.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis),
        Text(
          switch (venta) {
            null => 'Sin venta pendiente parecida',
            // Solo coincide el nombre: que se note la duda.
            _ when !p.probable =>
              '¿#${venta.idCompra} ${venta.comprador ?? ''}?',
            _ => '→ #${venta.idCompra} ${venta.comprador ?? ''}',
          },
          style: AppTextStyles.bodySmall.copyWith(
            color: venta == null ? AppColors.textMuted : AppColors.primaryDark,
            fontWeight: venta == null ? null : FontWeight.w600,
          ),
        ),
        Text(
          'Orden ${e.orden} · Cód. ${e.codigo}',
          style: AppTextStyles.bodySmall.copyWith(color: AppColors.textFaint),
        ),
      ],
    );
  }
}
