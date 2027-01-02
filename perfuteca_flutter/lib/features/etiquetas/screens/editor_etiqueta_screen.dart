import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart'
    show normalizeId;
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Editar las líneas de una etiqueta generada, usar una imagen propia o volver
/// a la original (Canva o automática).
class EditorEtiquetaScreen extends ConsumerStatefulWidget {
  const EditorEtiquetaScreen({super.key, required this.perfume});
  final Perfume perfume;

  @override
  ConsumerState<EditorEtiquetaScreen> createState() => _EditorState();
}

class _EditorState extends ConsumerState<EditorEtiquetaScreen> {
  List<TextEditingController> _textos = [];
  List<bool> _chicas = [];
  FuenteEtiqueta? _original;
  ui.Image? _vista;

  String get _id => normalizeId(widget.perfume.idPerfume);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<FuenteEtiqueta> _fuente() => usarProvider(
      ref, fuenteEtiquetaProvider(widget.perfume).future, (FuenteEtiqueta f) async => f);

  Future<void> _cargar() async {
    final fuente = await _fuente();
    final List<LineaEtiqueta> lineas = fuente is FuenteGenerada
        ? fuente.lineas ?? lineasAutomaticasDe(fuente)
        : [LineaEtiqueta(widget.perfume.nombre.toUpperCase())];
    if (!mounted) return;
    setState(() {
      _original = fuente;
      _textos = [for (final l in lineas) TextEditingController(text: l.texto)];
      _chicas = [for (final l in lineas) l.chica];
    });
    await _refrescar(usarOriginal: fuente is! FuenteGenerada);
  }

  List<LineaEtiqueta> get _lineas => [
        for (var i = 0; i < _textos.length; i++)
          if (_textos[i].text.trim().isNotEmpty)
            LineaEtiqueta(_textos[i].text.trim().toUpperCase(), chica: _chicas[i]),
      ];

  Future<FuenteGenerada> _generada() async {
    final base = _original ?? await _fuente();
    final assets = await ref.read(catalogoAssetsEtiquetasProvider.future);
    final gen = base is FuenteGenerada
        ? base
        : resolverFuente(
            perfume: widget.perfume,
            ajuste: EtiquetaAjuste(lineas: _lineas),
            marcaAjuste: null,
            canvaDisponibles: const {},
            logosDisponibles: assets.logos,
            marcaArribaPorDefecto: assets.marcaArriba,
          ) as FuenteGenerada;
    return FuenteGenerada(
        logo: gen.logo,
        nombre: gen.nombre,
        marca: gen.marca,
        marcaArriba: gen.marcaArriba,
        lineas: _lineas);
  }

  Future<void> _refrescar({bool usarOriginal = false}) async {
    final recursos = await ref.read(recursosEtiquetaProvider.future);
    final fuente = usarOriginal && _original != null ? _original! : await _generada();
    final img = await renderEtiqueta(fuente, recursos);
    if (!mounted) return;
    setState(() => _vista = img);
  }

  Future<void> _guardarYSalir(Future<void> Function() accion) async {
    await accion();
    ref.read(ajustesEtiquetasVersionProvider.notifier).state++;
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _usarImagenPropia() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null) return;
    final store = ref.read(ajustesEtiquetasStoreProvider);
    await _guardarYSalir(() async {
      final ruta = await store.copiarImagen(x.path, 'perfume_$_id');
      await store.guardarPerfume(_id, EtiquetaAjuste(imagenPropiaPath: ruta));
    });
  }

  @override
  void dispose() {
    for (final c in _textos) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.read(ajustesEtiquetasStoreProvider);
    final esCanva = _original is FuenteAsset || _original is FuenteArchivo;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(backgroundColor: AppColors.surface, title: Text(widget.perfume.nombre)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          AspectRatio(
            aspectRatio: kAnchoEtiqueta / kAltoEtiqueta,
            child: DecoratedBox(
              decoration: BoxDecoration(
                  // Papel de la etiqueta: blanco literal (no hay token blanco puro).
                  color: Colors.white,
                  border: Border.all(color: AppColors.primaryLight)),
              child: _vista == null
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                  : RawImage(image: _vista, fit: BoxFit.contain),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (esCanva)
            const Text(
                'Esta etiqueta es tu diseño de Canva (o una imagen propia). '
                'Si editas las líneas, se reemplaza por una generada.',
                style: AppTextStyles.bodySmall),
          for (var i = 0; i < _textos.length; i++)
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _textos[i],
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(labelText: 'Línea ${i + 1}'),
                  onChanged: (_) => _refrescar(),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              const Text('Chica', style: AppTextStyles.bodySmall),
              Switch(
                value: _chicas[i],
                onChanged: (v) {
                  setState(() => _chicas[i] = v);
                  _refrescar();
                },
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: _textos.length == 1
                    ? null
                    : () {
                        setState(() {
                          _textos.removeAt(i).dispose();
                          _chicas.removeAt(i);
                        });
                        _refrescar();
                      },
              ),
            ]),
          if (_textos.length < 3)
            TextButton.icon(
              onPressed: () => setState(() {
                _textos.add(TextEditingController());
                _chicas.add(false);
              }),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Agregar línea'),
            ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            onPressed: () => _guardarYSalir(
                () => store.guardarPerfume(_id, EtiquetaAjuste(lineas: _lineas))),
            child: Text(esCanva ? 'Reemplazar por etiqueta generada' : 'Guardar'),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: _usarImagenPropia,
            icon: const Icon(Icons.image_outlined),
            label: const Text('Usar imagen propia'),
          ),
          TextButton(
            onPressed: () => _guardarYSalir(() => store.borrarPerfume(_id)),
            child: const Text('Volver a la original'),
          ),
        ],
      ),
    );
  }
}
