import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:perfuteca/features/etiquetas/aviso_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/lote_controller.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/providers/continuo_etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/screens/editor_etiqueta_screen.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Vista previa e impresión de un lote: una etiqueta por frasco, pedido por
/// pedido (con varios pedidos, pausa o cuenta regresiva entre uno y otro).
/// La lógica vive en [LoteEtiquetasController]; aquí solo se dibuja.
class EtiquetasScreen extends ConsumerStatefulWidget {
  const EtiquetasScreen({super.key, required this.pedidos});
  final List<PedidoEtiquetas> pedidos;

  @override
  ConsumerState<EtiquetasScreen> createState() => _EtiquetasScreenState();
}

class _EtiquetasScreenState extends ConsumerState<EtiquetasScreen> {
  late final ImpresoraEtiquetas _impresora;

  /// Fija para toda la vida de la pantalla: es la clave del controlador del
  /// lote (si el padre reconstruye con otra lista, no se crea otro a mitad).
  late final List<PedidoEtiquetas> _pedidos = widget.pedidos;

  @override
  void initState() {
    super.initState();
    // Guardada aquí: en dispose no se usa ref.
    _impresora = ref.read(impresoraEtiquetasProvider);
  }

  @override
  void dispose() {
    // La impresora acepta una sola conexión: se suelta en un rato (si se
    // imprime otro pedido enseguida, no reconecta desde cero).
    _impresora.soltar();
    super.dispose();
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

  Future<void> _guardarImagenes() async {
    final messenger = ScaffoldMessenger.of(context);
    final ctrl = ref.read(loteEtiquetasProvider(_pedidos).notifier);
    try {
      final lista = [
        for (final t in ref.read(loteEtiquetasProvider(_pedidos)).tramos) ...ctrl.perfumesDe(t)
      ];
      for (var i = 0; i < lista.length; i++) {
        if (!mounted) return;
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
    final proveedor = loteEtiquetasProvider(_pedidos);
    ref.listen(proveedor.select((s) => s.errorPreparar), (_, msg) {
      if (msg != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    });
    final lote = ref.watch(proveedor);
    final ctrl = ref.read(proveedor.notifier);
    final estado = ref.watch(impresionControllerProvider);
    final impresos = ref.watch(etiquetasImpresasProvider).valueOrNull ?? const <String>{};
    final avisos = ref.watch(avisosEtiquetasActivosProvider).valueOrNull ?? true;
    final continuo = ref.watch(continuoEtiquetasProvider).valueOrNull ?? true;
    final ocupado = ctrl.ocupado;
    final bloqueado = ctrl.bloqueado;
    final imprimiendo =
        estado.fase == FaseImpresion.conectando || estado.fase == FaseImpresion.imprimiendo;
    final falla = estado.fallaEn ?? 0;
    final tramos = lote.tramos;
    final n = lote.total;
    final actual = ctrl.pedidoActual;
    final varios = ctrl.varios;
    final unaSola = ctrl.unaSola;
    final sinCatalogo = _pedidos.fold(0, (s, p) => s + p.sinCatalogo);

    EstadoEtiqueta estadoFila(int ti, int pos) => ti < lote.tramo
        ? EstadoEtiqueta.impresa
        : ti > lote.tramo
            ? EstadoEtiqueta.pendiente
            : estadoEtiqueta(estado, pos);

    final filas = <Widget>[];
    var g = 0; // índice global de fila (claves de los tests)
    for (var p = 0; p < _pedidos.length; p++) {
      final pedido = _pedidos[p];
      final ti = tramos.indexWhere((t) => t.pedido == p);
      if (varios) {
        final marcadas = [
          for (var f = 0; f < pedido.perfumes.length; f++)
            if (lote.incluidas.contains((p, f))) f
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
          yaImpreso: pedidoImpreso(impresos, pedido),
          onCambiar: bloqueado ? null : () => ctrl.alternarPedido(p),
        ));
      }
      for (var f = 0; f < pedido.perfumes.length; f++) {
        final pos = ti < 0 ? -1 : tramos[ti].filas.indexOf(f);
        filas.add(_FilaEtiqueta(
          indice: g++,
          perfume: pedido.perfumes[f],
          incluida: lote.incluidas.contains((p, f)),
          // Una sola etiqueta (con copias): el avance ya va en el texto.
          numero: unaSola || pos < 0 ? null : pos + 1,
          estado: unaSola || pos < 0 ? EstadoEtiqueta.pendiente : estadoFila(ti, pos),
          onIncluir: bloqueado ? null : (v) => ctrl.alternarFila(p, f, v),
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
              onSelected: (v) => switch (v) {
                'a' => ref.read(avisosEtiquetasActivosProvider.notifier).cambiar(!avisos),
                'c' => ref.read(continuoEtiquetasProvider.notifier).cambiar(!continuo),
                _ => _guardarImagenes(),
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'g', child: Text('Guardar imágenes')),
                CheckedPopupMenuItem(
                    value: 'a', checked: avisos, child: const Text('Avisos con sonido')),
                CheckedPopupMenuItem(
                    value: 'c',
                    checked: continuo,
                    child: const Text('Seguir solo entre pedidos')),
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
              children: lote.pausa != PausaLote.ninguna && lote.tramo + 1 < tramos.length
                  ? _barraPausa(lote, ctrl)
                  : [
                      if (lote.preparando)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Text('Preparando etiquetas…',
                              style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
                              textAlign: TextAlign.center),
                        )
                      else
                        _EstadoImpresion(
                          estado: estado,
                          prefijo: varios && actual != null ? '${actual.nombre}: ' : '',
                          listo: varios ? 'Listo: ${tramos.length} pedidos' : null,
                        ),
                      if (unaSola)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                                onPressed: !bloqueado && lote.copias > 1
                                    ? () => ctrl.cambiarCopias(-1)
                                    : null,
                                icon: const Icon(Icons.remove_circle_outline)),
                            Text('${lote.copias} copia${lote.copias == 1 ? '' : 's'}',
                                style: AppTextStyles.body),
                            IconButton(
                                onPressed: bloqueado ? null : () => ctrl.cambiarCopias(1),
                                icon: const Icon(Icons.add_circle_outline)),
                          ],
                        ),
                      SizedBox(
                        width: double.infinity,
                        child: estado.fase == FaseImpresion.error
                            ? FilledButton.icon(
                                onPressed: lote.preparando ? null : ctrl.reintentar,
                                icon: const Icon(Icons.refresh_rounded),
                                label: Text('Reintentar desde la ${falla + 1}'),
                              )
                            : FilledButton.icon(
                                onPressed: ocupado || n == 0 ? null : ctrl.imprimirTodo,
                                icon: const Icon(Icons.print_rounded),
                                label: Text('Imprimir ($n)'),
                              ),
                      ),
                      // Si falló al terminar, la etiqueta pudo salir igual: no repetirla.
                      if (estado.fase == FaseImpresion.error && !estado.fallaAlConectar)
                        TextButton(
                          onPressed: lote.preparando ? null : ctrl.siSalio,
                          child: Text(falla + 1 >= estado.total
                              ? 'La ${falla + 1} sí salió: terminar'
                              : 'La ${falla + 1} sí salió: seguir con la ${falla + 2}'),
                        ),
                      if (estado.fase == FaseImpresion.error)
                        TextButton(
                          onPressed: lote.preparando ? null : ctrl.empezarDeNuevo,
                          child: Text(varios ? 'Empezar de nuevo este pedido' : 'Empezar de nuevo'),
                        ),
                      // Dejar los pedidos que faltan para después.
                      if (estado.fase == FaseImpresion.error && varios)
                        TextButton(
                          onPressed: lote.preparando ? null : ctrl.terminarAqui,
                          child: const Text('Terminar aquí'),
                        ),
                    ],
            ),
          ),
        ),
      ),
    );
  }

  /// Entre pedidos: cuenta regresiva ("Pausar") o detenida ("Imprimir
  /// siguiente pedido", que también reintenta uno que no se pudo preparar).
  List<Widget> _barraPausa(EstadoLote lote, LoteEtiquetasController ctrl) {
    final hecho = lote.tramos[lote.tramo], sig = lote.tramos[lote.tramo + 1];
    final cuenta = lote.pausa == PausaLote.cuenta;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Text(
          'Listo el pedido de ${_pedidos[hecho.pedido].nombre} (${ctrl.perfumesDe(hecho).length}). '
          'Siguiente: ${_pedidos[sig.pedido].nombre} (${ctrl.perfumesDe(sig).length})'
          '${cuenta ? ' en ${lote.segundos} s' : ''}',
          style: AppTextStyles.body.copyWith(color: AppColors.success),
          textAlign: TextAlign.center,
        ),
      ),
      SizedBox(
        width: double.infinity,
        child: cuenta
            ? FilledButton.tonalIcon(
                onPressed: ctrl.pausar,
                icon: const Icon(Icons.pause_rounded),
                label: const Text('Pausar'),
              )
            : FilledButton.icon(
                onPressed: ctrl.siguientePedido,
                icon: const Icon(Icons.print_rounded),
                label: const Text('Imprimir siguiente pedido'),
              ),
      ),
      TextButton(
        onPressed: ctrl.terminarAqui,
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
