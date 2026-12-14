// Shalom Pro dentro de la app: la usuaria inicia sesión ella misma (la
// sesión queda en el navegador interno mientras Shalom la mantenga) y la app
// lee "Seguimiento de envíos" para traer orden y código exactos, sin OCR.
// Nada pasa por el backend ni se guarda la contraseña.

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/features/ventas/providers/shalom_provider.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/features/ventas/widgets/envio_shalom_sheet.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Abre Shalom Pro y, si la usuaria elige envíos, los guarda en tanda con el
/// sheet de siempre ([mostrarEnvioShalom]).
Future<void> traerDeShalomPro(BuildContext context) async {
  final navigator = Navigator.of(context);
  final elegidas = await navigator.push<List<PropuestaShalomPro>>(
    MaterialPageRoute(builder: (_) => const ShalomProScreen()),
  );
  final tanda = TandaShalom.dePro(
    [for (final p in elegidas ?? const <PropuestaShalomPro>[]) p.envio],
    ventas: ventasPropuestas(elegidas ?? const []),
  );
  if (tanda == null || !navigator.mounted) return;
  await mostrarEnvioShalom(navigator.context, tanda: tanda);
}

class ShalomProScreen extends ConsumerStatefulWidget {
  const ShalomProScreen({super.key});

  @override
  ConsumerState<ShalomProScreen> createState() => _ShalomProScreenState();
}

class _ShalomProScreenState extends ConsumerState<ShalomProScreen> {
  InAppWebViewController? _web;
  bool _cargando = true;
  bool _leyendo = false;
  String _url = '';

  /// "Ver detalle" leídos / por leer mientras se lee (null: aún en la lista).
  (int, int)? _progreso;

  /// Leer sola la primera vez que se llega a Seguimiento de envíos (o tras
  /// iniciar sesión, si la página la pedía).
  bool _leerAlLlegar = true;

  bool get _enSeguimiento => _url.contains('/seguimientoenvios');

  void _quizasLeerSola() {
    if (!_leerAlLlegar || _leyendo || !_enSeguimiento) return;
    _leerAlLlegar = false;
    _leer(sola: true);
  }

  @override
  void initState() {
    super.initState();
    // Solo en una compilación de diagnóstico
    // (--dart-define=INSPECCIONAR_WEB=true): deja ver la página desde la
    // laptop (chrome://inspect). Nunca en el APK normal.
    if (const bool.fromEnvironment('INSPECCIONAR_WEB')) {
      InAppWebViewController.setWebContentsDebuggingEnabled(true);
    }
  }

  /// [sola]: lectura al llegar a la página; si Shalom pide iniciar sesión
  /// no avisa nada (ya se ve el formulario) y vuelve a leer sola después.
  Future<void> _leer({bool sola = false}) async {
    final web = _web;
    if (web == null || _leyendo) return;
    setState(() {
      _leyendo = true;
      _progreso = null;
    });
    // Primero las ya guardadas: a esas el JS no les abre "Ver detalle".
    // Pendientes también hace falta cargado: si no, ninguna venta se propone.
    await ref
        .read(pendientesProvider.future)
        .timeout(const Duration(seconds: 25))
        .then<void>((_) {}, onError: (_) {});
    if (!mounted) return;
    final detalles = ref.read(detallesShalomProProvider);
    final guardadas = await ref
        .refresh(ordenesShalomYaGuardadasProvider.future)
        .catchError((_) => <String>{});
    final pendientes = ref
            .read(pendientesAgrupadosProvider)
            .valueOrNull
            ?.de(GrupoEnvio.shalom) ??
        const <OrdenAgrupada>[];
    LecturaShalomPro lectura;
    var fallo = false;
    try {
      // Tope: "Ver detalle" ya se corta a los 60 s dentro de la página.
      final r = await web.callAsyncJavaScript(
        functionBody: jsLeerShalomPro,
        arguments: {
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
      builder: (_) => _ElegirEnvios(propuestas: propuestas),
    );
    if (!mounted || elegidos == null || elegidos.isEmpty) return;
    Navigator.of(context).pop(elegidos);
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
            onPressed: _leyendo
                ? null
                : () => _web?.loadUrl(
                      urlRequest:
                          URLRequest(url: WebUri(urlSeguimientoShalomPro)),
                    ),
          ),
          IconButton(
            tooltip: 'Recargar',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _leyendo ? null : () => _web?.reload(),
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
            child: IgnorePointer(
              ignoring: _leyendo,
              child: InAppWebView(
                initialUrlRequest:
                    URLRequest(url: WebUri(urlSeguimientoShalomPro)),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  // El ticket llama a print() y abre pestañas: aquí no sirven.
                  supportMultipleWindows: false,
                ),
                onWebViewCreated: (c) {
                  _web = c;
                  c.addJavaScriptHandler(
                    handlerName: handlerProgresoShalomPro,
                    callback: (args) {
                      if (!mounted || !_leyendo || args.length < 2) return null;
                      final n = args[0], total = args[1];
                      if (n is num && total is num) {
                        setState(() => _progreso = (n.toInt(), total.toInt()));
                      }
                      return null;
                    },
                  );
                },
                onLoadStart: (_, url) {
                  if (mounted) setState(() => _cargando = true);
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
                  onPressed: _leyendo ? null : _leer,
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: Text(_leyendo
                      ? switch (_progreso) {
                          (final n, final total) =>
                            'Leyendo detalle $n de $total…',
                          null => 'Leyendo envíos…',
                        }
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

/// Lista de envíos nuevos con su venta propuesta: marcados los probables.
class _ElegirEnvios extends StatefulWidget {
  const _ElegirEnvios({required this.propuestas});
  final List<PropuestaShalomPro> propuestas;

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
          const Text(
            'Marcados: los que coinciden con una venta pendiente. Al guardar '
            'cada uno puedes cambiar la venta.',
            style: AppTextStyles.bodySmall,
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
                ? 'Guardar 1 envío'
                : 'Guardar ${elegidos.length} envíos'),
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
