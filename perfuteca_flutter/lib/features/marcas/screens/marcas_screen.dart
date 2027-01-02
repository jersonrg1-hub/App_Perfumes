import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/features/marcas/providers/marcas_provider.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/common/app_error_widget.dart';
import 'package:perfuteca/widgets/common/app_loading_widget.dart';
import 'package:perfuteca/widgets/perfume/perfume_card.dart';

class MarcasScreen extends ConsumerWidget {
  const MarcasScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final marcaActiva = ref.watch(marcaSeleccionadaProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Text(marcaActiva ?? 'Marcas'),
        leading: marcaActiva != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () =>
                    ref.read(marcaSeleccionadaProvider.notifier).state = null,
              )
            : null,
      ),
      body: marcaActiva == null
          ? _ListaMarcas()
          : _PerfumesPorMarca(marca: marcaActiva),
    );
  }
}

// ── Lista de marcas ────────────────────────────────────────────────────────────

class _ListaMarcas extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(marcasProvider);

    return async.when(
      loading: () => const AppLoadingWidget(),
      error: (e, _) => AppErrorWidget(
        error: e,
        onRetry: () => ref.invalidate(marcasProvider),
      ),
      data: (marcas) => ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        itemCount: marcas.length,
        separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
        itemBuilder: (context, i) {
          final marca = marcas[i];
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.xs,
            ),
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: _colorForLetter(marca[0]),
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: Center(
                child: Text(
                  marca[0].toUpperCase(),
                  style: AppTextStyles.heading2.copyWith(
                    color: Colors.white,
                    fontSize: 18,
                  ),
                ),
              ),
            ),
            title: Text(marca, style: AppTextStyles.perfumeName),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textMuted,
            ),
            onTap: () =>
                ref.read(marcaSeleccionadaProvider.notifier).state = marca,
          );
        },
      ),
    );
  }

  Color _colorForLetter(String letra) {
    // Paleta suave basada en el índice de la letra
    final colores = [
      AppColors.primary,
      AppColors.primaryDark,
      AppColors.gold,
      const Color(0xFF7B6D8D),
      const Color(0xFF5C8A6E),
      const Color(0xFF8A5C5C),
    ];
    return colores[letra.codeUnitAt(0) % colores.length];
  }
}

// ── Perfumes de una marca ─────────────────────────────────────────────────────

class _PerfumesPorMarca extends ConsumerWidget {
  const _PerfumesPorMarca({required this.marca});
  final String marca;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(perfumesPorMarcaProvider(marca));

    return async.when(
      loading: () => const AppLoadingWidget(),
      error: (e, _) => AppErrorWidget(error: e),
      // La tarjeta de etiqueta va dentro del scroll: fija arriba le quitaría
      // demasiado alto a la grilla.
      data: (perfumes) => CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _EtiquetaMarcaCard(marca: marca)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: Text(
                '${perfumes.length} perfume${perfumes.length != 1 ? "s" : ""}',
                style: AppTextStyles.bodySmall,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount:   2,
                crossAxisSpacing: AppSpacing.md,
                mainAxisSpacing:  AppSpacing.md,
                childAspectRatio: 0.62,
              ),
              itemCount:   perfumes.length,
              itemBuilder: (_, i) => PerfumeCard(perfume: perfumes[i]),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Etiqueta de la marca ──────────────────────────────────────────────────────

/// Logo y estilo "marca arriba" que usan las etiquetas generadas de la marca.
class _EtiquetaMarcaCard extends ConsumerStatefulWidget {
  const _EtiquetaMarcaCard({required this.marca});
  final String marca;

  @override
  ConsumerState<_EtiquetaMarcaCard> createState() => _EtiquetaMarcaCardState();
}

class _EtiquetaMarcaCardState extends ConsumerState<_EtiquetaMarcaCard> {
  MarcaAjuste? _ajuste;
  String get _slug => slugMarca(widget.marca);

  @override
  void initState() {
    super.initState();
    ref.read(ajustesEtiquetasStoreProvider).marca(_slug).then((a) {
      if (mounted) setState(() => _ajuste = a);
    });
  }

  Future<void> _guardar(MarcaAjuste a) async {
    final version = ref.read(ajustesEtiquetasVersionProvider.notifier);
    await ref.read(ajustesEtiquetasStoreProvider).guardarMarca(_slug, a);
    version.state++;
    if (mounted) setState(() => _ajuste = a);
  }

  Future<void> _cambiarLogo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final ruta = await ref
          .read(ajustesEtiquetasStoreProvider)
          .copiarImagen(x.path, 'logo_$_slug');
      // Un logo nuevo reusa la ruta del anterior: sin esto se ve el viejo.
      await FileImage(File(ruta)).evict();
      if (!mounted) return;
      await _guardar(
          MarcaAjuste(marcaArriba: _ajuste?.marcaArriba, logoPropioPath: ruta));
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('No se pudo guardar la imagen: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final assets = ref.watch(catalogoAssetsEtiquetasProvider).valueOrNull;
    final arriba = _ajuste?.marcaArriba ?? assets?.marcaArriba[_slug] ?? false;
    final propio = _ajuste?.logoPropioPath;
    final logo = propio != null
        ? Image.file(File(propio), height: 48)
        : (assets?.logos.contains(_slug) ?? false)
            ? Image.asset(assetLogo(_slug), height: 48)
            : Text(widget.marca.toUpperCase(), style: AppTextStyles.marca);
    return Card(
      margin: const EdgeInsets.all(AppSpacing.lg),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Etiqueta', style: AppTextStyles.heading2),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: Align(alignment: Alignment.centerLeft, child: logo),
                ),
                TextButton(
                  onPressed: _cambiarLogo,
                  child: const Text('Cambiar logo'),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Marca arriba'),
              subtitle: const Text(
                  'La marca va como primera línea (ej. PRADA / PARADOXE INTENSE)'),
              value: arriba,
              onChanged: (v) => _guardar(MarcaAjuste(
                  marcaArriba: v, logoPropioPath: _ajuste?.logoPropioPath)),
            ),
          ],
        ),
      ),
    );
  }
}
