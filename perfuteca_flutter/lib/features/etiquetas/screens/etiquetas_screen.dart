import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:perfuteca/features/etiquetas/aviso_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/screens/editor_etiqueta_screen.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Vista previa e impresión de un lote: una etiqueta por frasco, pedido por
/// pedido (con varios pedidos, pausa entre uno y otro).
class EtiquetasScreen extends ConsumerStatefulWidget {
  const EtiquetasScreen({super.key, required this.pedidos});
  final List<PedidoEtiquetas> pedidos;

  @override
  ConsumerState<EtiquetasScreen> createState() => _EtiquetasScreenState();
}

class _EtiquetasScreenState extends ConsumerState<EtiquetasScreen> {
  /// Filas marcadas: (pedido, fila).
  late Set<(int, int)> _incluidas;

  /// La usuaria ya cambió la selección (no rehacerla al cargar los impresos).
  bool _tocado = false;
  int _copias = 1;

  /// Pasando las etiquetas a bits (antes de que el controller conecte).
  bool _preparando = false;

  /// Tramo (pedido) que se imprime o se imprimió último.
  int _tramo = 0;

  /// Terminó un pedido y quedan otros: espera "Imprimir siguiente pedido".
  bool _enPausa = false;

  List<PedidoEtiquetas> get _pedidos => widget.pedidos;
  bool get _varios => _pedidos.length > 1;
  bool get _unaSola => _pedidos.fold(0, (s, p) => s + p.perfumes.length) == 1;
  List<TramoLote> get _tramos => tramosLote(_pedidos, _incluidas);

  List<Perfume> _perfumesDe(TramoLote t) => [
        for (final f in t.filas)
          for (var c = 0; c < (_unaSola ? _copias : 1); c++) _pedidos[t.pedido].perfumes[f],
      ];

  late final ImpresoraEtiquetas _impresora;

  @override
  void initState() {
    super.initState();
    // Guardada aquí: en dispose no se usa ref.
    _impresora = ref.read(impresoraEtiquetasProvider);
    final impresos = ref.read(etiquetasImpresasProvider).valueOrNull;
    _incluidas = incluidasIniciales(_pedidos, impresos ?? const {});
    if (impresos == null && _varios) {
      ref.read(etiquetasImpresasProvider.future).then((s) {
        if (!mounted || _tocado) return;
        setState(() => _incluidas = incluidasIniciales(_pedidos, s));
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    // La impresora acepta una sola conexión: se suelta en un rato (si se
    // imprime otro pedido enseguida, no reconecta desde cero).
    _impresora.soltar();
    super.dispose();
  }

  /// Vuelve al primer pedido sin marcas de "impresa".
  void _alInicio() {
    _tramo = 0;
    _enPausa = false;
    ref.read(impresionControllerProvider.notifier).reiniciar();
  }

  /// Cambió qué se imprime: las marcas de "impresa" del lote anterior sobran.
  void _cambiarLote(VoidCallback cambio) {
    setState(() {
      _tocado = true;
      cambio();
      _alInicio();
    });
  }

  Future<bool> _confirmarSalir() async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Se está imprimiendo'),
          content: const Text(
              'Si sales, termina la etiqueta que está saliendo y no se imprimen las demás.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Seguir aquí')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Salir')),
          ],
        ),
      ) ??
      false;

  /// null si la pantalla se cerró o una etiqueta no se pudo preparar.
  Future<List<EtiquetaBits>?> _bits(List<Perfume> lista) async {
    final out = <EtiquetaBits>[];
    for (var i = 0; i < lista.length; i++) {
      if (!mounted) return null;
      try {
        out.add(EtiquetaBits(
          indice: i,
          bits: await usarProvider(ref, etiquetaImagenProvider(lista[i]).future, aMonocromo),
          ancho: kAnchoEtiqueta,
          alto: kAltoEtiqueta,
        ));
      } catch (e) {
        if (!mounted) return null;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('No se pudo preparar la etiqueta de ${lista[i].nombre}: $e')));
        return null;
      }
    }
    return out;
  }

  /// Prepara el pedido actual otra vez (toma lo editado) e imprime desde [desde].
  Future<void> _imprimir({int desde = 0}) async {
    if (_preparando) return;
    final tramos = _tramos;
    if (_tramo >= tramos.length) return;
    setState(() => _preparando = true);
    final List<EtiquetaBits>? bits;
    try {
      bits = await _bits(_perfumesDe(tramos[_tramo]));
    } finally {
      if (mounted) setState(() => _preparando = false);
    }
    if (!mounted || bits == null) return;
    final controller = ref.read(impresionControllerProvider.notifier);
    await controller.imprimir(bits, desde: desde);
    if (!mounted) return;
    final fase = ref.read(impresionControllerProvider).fase;
    _avisar(avisoAlTerminar(
      fase: fase,
      quedanPedidos: _tramo + 1 < tramos.length,
      etiquetasLote: tramos.fold(0, (s, t) => s + _perfumesDe(t).length),
    ));
    if (fase == FaseImpresion.terminada) _terminoTramo(tramos);
  }

  /// Sonido + vibración para no tener que mirar la pantalla (se apaga en ⋮).
  void _avisar(TipoAviso? tipo) {
    if (tipo == null) return;
    if (!(ref.read(avisosEtiquetasActivosProvider).valueOrNull ?? true)) return;
    unawaited(ref.read(avisoEtiquetasProvider).avisar(tipo));
  }

  void _terminoTramo(List<TramoLote> tramos) {
    final t = tramos[_tramo];
    final claves = _pedidos[t.pedido].claves;
    if (claves.isNotEmpty) {
      ref.read(etiquetasImpresasProvider.notifier).marcar([for (final f in t.filas) claves[f]]);
    }
    if (_tramo + 1 < tramos.length) setState(() => _enPausa = true);
  }

  void _imprimirTodo() {
    _tocado = true; // los impresos que lleguen tarde ya no cambian la selección
    setState(_alInicio);
    _imprimir();
  }

  void _siguientePedido() {
    setState(() {
      _tramo++;
      _enPausa = false;
    });
    ref.read(impresionControllerProvider.notifier).reiniciar();
    _imprimir();
  }

  Future<void> _guardarImagenes() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final lista = [for (final t in _tramos) ..._perfumesDe(t)];
      for (var i = 0; i < lista.length; i++) {
        final png = await usarProvider(ref, etiquetaImagenProvider(lista[i]).future, aPng);
        await Gal.putImageBytes(png,
            album: 'Etiquetas Perfuteca', name: 'etiqueta_${slugMarca(lista[i].nombre)}_$i');
      }
      messenger.showSnackBar(
          SnackBar(content: Text('${lista.length} imágenes en "Etiquetas Perfuteca"')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudieron guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(impresionControllerProvider);
    final impresos = ref.watch(etiquetasImpresasProvider).valueOrNull ?? const <String>{};
    final avisos = ref.watch(avisosEtiquetasActivosProvider).valueOrNull ?? true;
    final ocupado = _preparando ||
        estado.fase == FaseImpresion.conectando ||
        estado.fase == FaseImpresion.imprimiendo;
    // Tras un error o en la pausa el lote queda fijo.
    final bloqueado = ocupado || _enPausa || estado.fase == FaseImpresion.error;
    final imprimiendo =
        estado.fase == FaseImpresion.conectando || estado.fase == FaseImpresion.imprimiendo;
    final falla = estado.fallaEn ?? 0;
    final tramos = _tramos;
    final n = tramos.fold(0, (s, t) => s + _perfumesDe(t).length);
    final actual = _tramo < tramos.length ? _pedidos[tramos[_tramo].pedido] : null;
    final sinCatalogo = _pedidos.fold(0, (s, p) => s + p.sinCatalogo);

    EstadoEtiqueta estadoFila(int ti, int pos) => ti < _tramo
        ? EstadoEtiqueta.impresa
        : ti > _tramo
            ? EstadoEtiqueta.pendiente
            : estadoEtiqueta(estado, pos);

    final filas = <Widget>[];
    var g = 0; // índice global de fila (claves de los tests)
    for (var p = 0; p < _pedidos.length; p++) {
      final pedido = _pedidos[p];
      final ti = tramos.indexWhere((t) => t.pedido == p);
      if (_varios) {
        final marcadas = [
          for (var f = 0; f < pedido.perfumes.length; f++)
            if (_incluidas.contains((p, f))) f
        ].length;
        filas.add(_EncabezadoPedido(
          key: ValueKey('pedido_$p'),
          nombre: pedido.nombre,
          cantidad: pedido.perfumes.length,
          valor: marcadas == 0
              ? false
              : marcadas == pedido.perfumes.length
                  ? true
                  : null,
          yaImpreso: pedido.idCompra != null && impresos.contains(pedido.idCompra),
          onCambiar: bloqueado
              ? null
              : () => _cambiarLote(() {
                    final todas = marcadas == pedido.perfumes.length;
                    for (var f = 0; f < pedido.perfumes.length; f++) {
                      todas ? _incluidas.remove((p, f)) : _incluidas.add((p, f));
                    }
                  }),
        ));
      }
      for (var f = 0; f < pedido.perfumes.length; f++) {
        final pos = ti < 0 ? -1 : tramos[ti].filas.indexOf(f);
        final clave = (p, f);
        filas.add(_FilaEtiqueta(
          indice: g++,
          perfume: pedido.perfumes[f],
          incluida: _incluidas.contains(clave),
          // Una sola etiqueta (con copias): el avance ya va en el texto.
          numero: _unaSola || pos < 0 ? null : pos + 1,
          estado: _unaSola || pos < 0 ? EstadoEtiqueta.pendiente : estadoFila(ti, pos),
          onIncluir: bloqueado
              ? null
              : (v) => _cambiarLote(() => v ? _incluidas.add(clave) : _incluidas.remove(clave)),
          // Editar a mitad de un lote no cambiaría lo que ya se está enviando.
          editable: !ocupado,
        ));
      }
    }

    return PopScope(
      canPop: !imprimiendo,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmarSalir() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          title: const Text('Etiquetas'),
          actions: [
            PopupMenuButton<String>(
              onSelected: (v) => v == 'a'
                  ? ref.read(avisosEtiquetasActivosProvider.notifier).cambiar(!avisos)
                  : _guardarImagenes(),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'g', child: Text('Guardar imágenes')),
                CheckedPopupMenuItem(
                    value: 'a', checked: avisos, child: const Text('Avisos con sonido')),
              ],
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            if (sinCatalogo > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Text(
                  '$sinCatalogo frasco(s) sin perfume en el catálogo: sin etiqueta.',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.warning),
                ),
              ),
            ...filas,
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: _enPausa
                  ? _barraPausa(tramos)
                  : [
                      if (_preparando)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Text('Preparando etiquetas…',
                              style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
                              textAlign: TextAlign.center),
                        )
                      else
                        _EstadoImpresion(
                          estado: estado,
                          prefijo: _varios && actual != null ? '${actual.nombre}: ' : '',
                          listo: _varios ? 'Listo: ${tramos.length} pedidos' : null,
                        ),
                      if (_unaSola)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                                onPressed: !bloqueado && _copias > 1
                                    ? () => _cambiarLote(() => _copias--)
                                    : null,
                                icon: const Icon(Icons.remove_circle_outline)),
                            Text('$_copias copia${_copias == 1 ? '' : 's'}',
                                style: AppTextStyles.body),
                            IconButton(
                                onPressed: bloqueado ? null : () => _cambiarLote(() => _copias++),
                                icon: const Icon(Icons.add_circle_outline)),
                          ],
                        ),
                      SizedBox(
                        width: double.infinity,
                        child: estado.fase == FaseImpresion.error
                            ? FilledButton.icon(
                                onPressed: _preparando ? null : () => _imprimir(desde: falla),
                                icon: const Icon(Icons.refresh_rounded),
                                label: Text('Reintentar desde la ${falla + 1}'),
                              )
                            : FilledButton.icon(
                                onPressed: ocupado || n == 0 ? null : _imprimirTodo,
                                icon: const Icon(Icons.print_rounded),
                                label: Text('Imprimir ($n)'),
                              ),
                      ),
                      // Si falló al terminar, la etiqueta pudo salir igual: no repetirla.
                      if (estado.fase == FaseImpresion.error && !estado.fallaAlConectar)
                        TextButton(
                          onPressed: _preparando ? null : () => _imprimir(desde: falla + 1),
                          child: Text(falla + 1 >= estado.total
                              ? 'La ${falla + 1} sí salió: terminar'
                              : 'La ${falla + 1} sí salió: seguir con la ${falla + 2}'),
                        ),
                      if (estado.fase == FaseImpresion.error)
                        TextButton(
                          onPressed: _preparando ? null : _imprimir,
                          child: Text(_varios ? 'Empezar de nuevo este pedido' : 'Empezar de nuevo'),
                        ),
                      // Dejar los pedidos que faltan para después.
                      if (estado.fase == FaseImpresion.error && _varios)
                        TextButton(
                          onPressed: _preparando ? null : () => setState(_alInicio),
                          child: const Text('Terminar aquí'),
                        ),
                    ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _barraPausa(List<TramoLote> tramos) {
    final hecho = tramos[_tramo], sig = tramos[_tramo + 1];
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Text(
          'Listo el pedido de ${_pedidos[hecho.pedido].nombre} (${_perfumesDe(hecho).length}). '
          'Siguiente: ${_pedidos[sig.pedido].nombre} (${_perfumesDe(sig).length})',
          style: AppTextStyles.body.copyWith(color: AppColors.success),
          textAlign: TextAlign.center,
        ),
      ),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _siguientePedido,
          icon: const Icon(Icons.print_rounded),
          label: const Text('Imprimir siguiente pedido'),
        ),
      ),
      TextButton(
        onPressed: () => setState(_alInicio),
        child: const Text('Terminar aquí'),
      ),
    ];
  }
}

/// Cliente del pedido, con una casilla para todas sus etiquetas.
class _EncabezadoPedido extends StatelessWidget {
  const _EncabezadoPedido({
    super.key,
    required this.nombre,
    required this.cantidad,
    required this.valor,
    required this.yaImpreso,
    required this.onCambiar,
  });
  final String nombre;
  final int cantidad;

  /// true = todas, false = ninguna, null = algunas.
  final bool? valor;
  final bool yaImpreso;
  final VoidCallback? onCambiar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
      child: InkWell(
        onTap: onCambiar,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        child: Row(
          children: [
            Checkbox(
              tristate: true,
              value: valor,
              onChanged: onCambiar == null ? null : (_) => onCambiar!(),
            ),
            Flexible(
              child: Text(nombre,
                  style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text('($cantidad)',
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted)),
            if (yaImpreso) ...[
              const SizedBox(width: AppSpacing.sm),
              Text('✓ ya impresas',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.success)),
            ],
          ],
        ),
      ),
    );
  }
}

class _FilaEtiqueta extends ConsumerWidget {
  const _FilaEtiqueta({
    required this.indice,
    required this.perfume,
    required this.incluida,
    required this.onIncluir,
    required this.numero,
    required this.estado,
    required this.editable,
  });
  final int indice;
  final Perfume perfume;
  final bool incluida;
  final ValueChanged<bool>? onIncluir;

  /// Orden en que sale (1, 2, 3…); null si no se imprime o es una sola.
  final int? numero;
  final EstadoEtiqueta estado;
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final img = ref.watch(etiquetaImagenProvider(perfume));
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        children: [
          Checkbox(
            key: ValueKey('incluir_$indice'),
            value: incluida,
            onChanged: onIncluir == null ? null : (v) => onIncluir!(v ?? false),
          ),
          if (numero != null)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: _NumeroEtiqueta(
                  key: ValueKey('numero_$indice'), numero: numero!, estado: estado),
            ),
          Expanded(
            child: AspectRatio(
              aspectRatio: kAnchoEtiqueta / kAltoEtiqueta,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  // Papel de la etiqueta: blanco literal (no hay token blanco puro).
                  color: Colors.white,
                  border: Border.all(color: AppColors.primaryLight),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                ),
                child: img.when(
                  data: (i) => RawImage(image: i, fit: BoxFit.contain),
                  loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  error: (e, _) => Center(child: Text('Error: $e', style: AppTextStyles.bodySmall)),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Editar',
            icon: const Icon(Icons.edit_outlined),
            onPressed: editable
                ? () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => EditorEtiquetaScreen(perfume: perfume)))
                : null,
          ),
        ],
      ),
    );
  }
}

/// Número de la etiqueta en el lote, con color según cómo va.
class _NumeroEtiqueta extends StatelessWidget {
  const _NumeroEtiqueta({super.key, required this.numero, required this.estado});
  final int numero;
  final EstadoEtiqueta estado;

  @override
  Widget build(BuildContext context) {
    final (fondo, color, icono, texto) = switch (estado) {
      EstadoEtiqueta.pendiente =>
        (AppColors.surfaceVariant, AppColors.textSecondary, null, 'pendiente'),
      EstadoEtiqueta.imprimiendo =>
        (AppColors.primaryLight, AppColors.primaryDark, null, 'imprimiendo'),
      EstadoEtiqueta.impresa =>
        (AppColors.successSurface, AppColors.success, Icons.check_rounded, 'impresa'),
      EstadoEtiqueta.fallo =>
        (AppColors.errorSurface, AppColors.error, Icons.priority_high_rounded, 'falló'),
    };
    return Semantics(
      label: 'Etiqueta $numero, $texto',
      excludeSemantics: true,
      child: SizedBox(
        width: AppSpacing.xl,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: AppSpacing.xl,
              height: AppSpacing.xl,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fondo,
                shape: BoxShape.circle,
                border: estado == EstadoEtiqueta.imprimiendo
                    ? Border.all(color: AppColors.primary)
                    : null,
              ),
              child: Text('$numero',
                  style: AppTextStyles.bodySmall.copyWith(color: color, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: AppSpacing.xxs),
            SizedBox(
              height: AppSpacing.md,
              child: estado == EstadoEtiqueta.imprimiendo
                  ? const SizedBox.square(
                      dimension: AppSpacing.md,
                      child: CircularProgressIndicator(strokeWidth: 1.5))
                  : icono == null
                      ? null
                      : Icon(icono, size: AppSpacing.md, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _EstadoImpresion extends StatelessWidget {
  const _EstadoImpresion({required this.estado, this.prefijo = '', this.listo});
  final EstadoImpresion estado;

  /// Con varios pedidos: "Ana: " antes de "Imprimiendo…".
  final String prefijo;

  /// Texto al terminar en lugar de "Listo: N impresas".
  final String? listo;

  @override
  Widget build(BuildContext context) {
    final (texto, color) = switch (estado.fase) {
      FaseImpresion.inactiva => (null, null),
      FaseImpresion.conectando => ('Conectando con la impresora…', AppColors.textSecondary),
      FaseImpresion.imprimiendo =>
        ('${prefijo}Imprimiendo ${estado.hechas + 1} de ${estado.total}…', AppColors.textSecondary),
      FaseImpresion.terminada => (listo ?? 'Listo: ${estado.total} impresas', AppColors.success),
      FaseImpresion.error => (estado.mensaje, AppColors.error),
    };
    if (texto == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text(texto,
          style: AppTextStyles.body.copyWith(color: color), textAlign: TextAlign.center),
    );
  }
}
