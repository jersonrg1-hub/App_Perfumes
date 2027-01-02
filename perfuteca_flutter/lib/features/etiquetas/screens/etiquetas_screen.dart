import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/screens/editor_etiqueta_screen.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Vista previa e impresión de un lote: una etiqueta por frasco.
class EtiquetasScreen extends ConsumerStatefulWidget {
  const EtiquetasScreen({super.key, required this.perfumes, this.sinCatalogo = 0});
  final List<Perfume> perfumes;
  final int sinCatalogo;

  @override
  ConsumerState<EtiquetasScreen> createState() => _EtiquetasScreenState();
}

class _EtiquetasScreenState extends ConsumerState<EtiquetasScreen> {
  late final Set<int> _incluidas = {for (var i = 0; i < widget.perfumes.length; i++) i};
  int _copias = 1;

  /// Pasando las etiquetas a bits (antes de que el controller conecte).
  bool _preparando = false;

  bool get _unaSola => widget.perfumes.length == 1;

  List<Perfume> get _aImprimir => [
        for (var i = 0; i < widget.perfumes.length; i++)
          if (_incluidas.contains(i))
            for (var c = 0; c < (_unaSola ? _copias : 1); c++) widget.perfumes[i],
      ];

  late final ImpresoraEtiquetas _impresora;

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

  /// Cambió qué se imprime: las marcas de "impresa" del lote anterior sobran.
  void _cambiarLote(VoidCallback cambio) {
    setState(cambio);
    ref.read(impresionControllerProvider.notifier).reiniciar();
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
  Future<List<EtiquetaBits>?> _bits() async {
    final lista = _aImprimir;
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

  /// Prepara las etiquetas otra vez (toma lo editado) e imprime desde [desde].
  Future<void> _imprimir({int desde = 0}) async {
    if (_preparando) return;
    setState(() => _preparando = true);
    final List<EtiquetaBits>? bits;
    try {
      bits = await _bits();
    } finally {
      if (mounted) setState(() => _preparando = false);
    }
    if (!mounted || bits == null) return;
    await ref.read(impresionControllerProvider.notifier).imprimir(bits, desde: desde);
  }

  Future<void> _guardarImagenes() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final lista = _aImprimir;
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
    final ocupado = _preparando ||
        estado.fase == FaseImpresion.conectando ||
        estado.fase == FaseImpresion.imprimiendo;
    // Tras un error el lote queda fijo hasta reintentar o empezar de nuevo.
    final bloqueado = ocupado || estado.fase == FaseImpresion.error;
    final n = _aImprimir.length;
    final imprimiendo =
        estado.fase == FaseImpresion.conectando || estado.fase == FaseImpresion.imprimiendo;
    final falla = estado.fallaEn ?? 0;

    // Posición en el lote de cada fila marcada (1, 2, 3… en el orden en que salen).
    var siguiente = 0;
    final posicion = [
      for (var i = 0; i < widget.perfumes.length; i++)
        _incluidas.contains(i) ? siguiente++ : null,
    ];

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
              onSelected: (_) => _guardarImagenes(),
              itemBuilder: (_) =>
                  const [PopupMenuItem(value: 'g', child: Text('Guardar imágenes'))],
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            if (widget.sinCatalogo > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Text(
                  '${widget.sinCatalogo} frasco(s) sin perfume en el catálogo: sin etiqueta.',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.warning),
                ),
              ),
            for (var i = 0; i < widget.perfumes.length; i++)
              _FilaEtiqueta(
                indice: i,
                perfume: widget.perfumes[i],
                incluida: _incluidas.contains(i),
                // Una sola etiqueta (con copias): el avance ya va en el texto.
                numero: _unaSola || posicion[i] == null ? null : posicion[i]! + 1,
                estado: _unaSola || posicion[i] == null
                    ? EstadoEtiqueta.pendiente
                    : estadoEtiqueta(estado, posicion[i]!),
                onIncluir: bloqueado
                    ? null
                    : (v) => _cambiarLote(() => v ? _incluidas.add(i) : _incluidas.remove(i)),
                // Editar a mitad de un lote no cambiaría lo que ya se está enviando.
                editable: !ocupado,
              ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_preparando)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text('Preparando etiquetas…',
                        style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
                        textAlign: TextAlign.center),
                  )
                else
                  _EstadoImpresion(estado: estado),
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
                          onPressed: ocupado || n == 0 ? null : _imprimir,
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
                    child: const Text('Empezar de nuevo'),
                  ),
              ],
            ),
          ),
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
  const _EstadoImpresion({required this.estado});
  final EstadoImpresion estado;

  @override
  Widget build(BuildContext context) {
    final (texto, color) = switch (estado.fase) {
      FaseImpresion.inactiva => (null, null),
      FaseImpresion.conectando => ('Conectando con la impresora…', AppColors.textSecondary),
      FaseImpresion.imprimiendo =>
        ('Imprimiendo ${estado.hechas + 1} de ${estado.total}…', AppColors.textSecondary),
      FaseImpresion.terminada => ('Listo: ${estado.total} impresas', AppColors.success),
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
