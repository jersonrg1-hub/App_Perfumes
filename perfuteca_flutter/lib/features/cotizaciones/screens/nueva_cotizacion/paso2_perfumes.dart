part of '../nueva_cotizacion_screen.dart';

class _Paso2 extends ConsumerStatefulWidget {
  const _Paso2({required this.onAnterior, required this.onSiguiente});
  final VoidCallback onAnterior;
  final VoidCallback onSiguiente;

  @override
  ConsumerState<_Paso2> createState() => _Paso2State();
}

class _Paso2State extends ConsumerState<_Paso2> {
  String _filtro = '';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    // El buscador filtra sobre lo ya cargado; sin esto solo se ve
    // la primera página (50 perfumes) del catálogo paginado.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(catalogoProvider.notifier).loadAll(),
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // select() por campo — antes esta pantalla re-filtraba TODO el catálogo
    // en cada rebuild disparado por cambios ajenos a ella (ej. tipear el
    // celular en Paso1), porque watcheaba el NuevaCotizacionState completo.
    final cesta               = ref.watch(nuevaCotizacionProvider.select((s) => s.cesta));
    final total                = ref.watch(nuevaCotizacionProvider.select((s) => s.total));
    final indicesConDescuento = ref.watch(nuevaCotizacionProvider.select((s) => s.indicesConDescuento));
    final cestaValida          = ref.watch(nuevaCotizacionProvider.select((s) => s.cestaValida));
    final notifier             = ref.read(nuevaCotizacionProvider.notifier);
    final catalogoState        = ref.watch(catalogoProvider);

    final perfumes = catalogoState.perfumes.where((p) {
      if (_filtro.isEmpty) return true;
      final q = _filtro.toLowerCase();
      return p.nombre.toLowerCase().contains(q) ||
          p.marca.toLowerCase().contains(q);
    }).toList();
    // Map en vez de indexWhere por fila — evita O(n·m) al renderizar la
    // lista completa de perfumes contra la cesta en cada build.
    final cestaPorPerfume = {
      for (final item in cesta) item.perfume.idPerfume: item,
    };

    return Column(
      children: [
        // _CestaPanel con estado controlado desde aquí
        if (cesta.isNotEmpty)
          _CestaPanel(
            cesta:    cesta,
            total:    total,
            indicesConDescuento: indicesConDescuento,
            onQuitar: (i) {
              HapticFeedback.lightImpact();
              notifier.quitarItem(i);
            },
          ),

        // Buscador
        Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Buscar perfume o marca...',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              // solo la X del campo, sin "Limpiar" redundante
              suffixIcon: _filtro.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _filtro = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: AppColors.primaryPale,
              contentPadding:
                  const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
              ),
            ),
            onChanged: (v) => setState(() => _filtro = v),
          ),
        ),

        // contador sin "Limpiar" duplicado
        if (!catalogoState.isLoading)
          Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md + AppSpacing.sm),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _filtro.isEmpty
                    ? '${perfumes.length} perfumes'
                    : '${perfumes.length} resultado${perfumes.length != 1 ? 's' : ''} para "$_filtro"',
                style: AppTextStyles.bodySmall
                    .copyWith(color: AppColors.textMuted),
              ),
            ),
          ),

        // Lista de perfumes
        Expanded(
          child: catalogoState.isLoading
              ? Shimmer.fromColors(
                  baseColor: AppColors.primaryLight,
                  highlightColor: AppColors.primaryPale,
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md),
                    itemCount: 6,
                    itemBuilder: (_, i) => Container(
                      height: 64,
                      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusMd),
                      ),
                    ),
                  ),
                )
              : perfumes.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.search_off_rounded,
                              size: 48, color: AppColors.textFaint),
                          const SizedBox(height: 8),
                          Text(
                            'Sin resultados para "$_filtro"',
                            style: AppTextStyles.body
                                .copyWith(color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md),
                      itemCount: perfumes.length,
                      itemBuilder: (_, i) {
                        final p = perfumes[i];
                        final itemEnCesta = cestaPorPerfume[p.idPerfume];
                        return _PerfumeRow(
                          key:         ValueKey(p.idPerfume),
                          perfume:     p,
                          itemEnCesta: itemEnCesta,
                          onAgregar: (ml) {
                            HapticFeedback.lightImpact();
                            notifier.agregarItem(p, ml);
                            // Limpia el buscador para tipear el siguiente
                            // perfume sin borrar a mano.
                            if (_filtro.isNotEmpty) {
                              _searchCtrl.clear();
                              setState(() => _filtro = '');
                            }
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(SnackBar(
                                content: Row(children: [
                                  const Icon(Icons.check_circle_rounded,
                                      size: 16, color: Colors.white),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${p.nombre} añadido',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ]),
                                duration: const Duration(milliseconds: 1600),
                                behavior: SnackBarBehavior.floating,
                                backgroundColor: AppColors.success,
                                margin: const EdgeInsets.fromLTRB(
                                    AppSpacing.md, 0,
                                    AppSpacing.md, AppSpacing.md),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusSm),
                                ),
                              ));
                          },
                          onQuitar: itemEnCesta != null
                              ? () {
                                  HapticFeedback.lightImpact();
                                  notifier.quitarItemPorId(p.idPerfume);
                                }
                              : null,
                        );
                      },
                    ),
        ),

        // Botones navegación
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: widget.onAnterior,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Atrás'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: cestaValida ? widget.onSiguiente : null,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: const Text('Revisar cotización'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Fila de perfume con botones ml (B + H) ────────────────────────────────────

class _PerfumeRow extends StatefulWidget {
  const _PerfumeRow({
    super.key,
    required this.perfume,
    required this.itemEnCesta,
    required this.onAgregar,
    this.onQuitar,
  });
  final Perfume             perfume;
  final ItemCesta?          itemEnCesta;
  final void Function(int ml) onAgregar;
  final VoidCallback?       onQuitar;

  @override
  State<_PerfumeRow> createState() => _PerfumeRowState();
}

class _PerfumeRowState extends State<_PerfumeRow> {
  // Colapsado por default: la mayoría de perfumes no tiene completos
  // configurados, y de tenerlos, la venta de decant (2/5/10ml) sigue siendo
  // el caso común — no queremos que la fila crezca por default en todas.
  bool _completoExpandido = false;

  @override
  Widget build(BuildContext context) {
    final perfume     = widget.perfume;
    final itemEnCesta = widget.itemEnCesta;

    return AnimatedContainer(
      duration: _kNormal,
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: itemEnCesta != null ? AppColors.primaryPale : AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: itemEnCesta != null ? AppColors.primary : AppColors.primaryLight,
          width: itemEnCesta != null ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
          // Info del perfume
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  perfume.nombre,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  perfume.marca.toUpperCase(),
                  style: AppTextStyles.marca.copyWith(
                    fontSize: 11,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: AppSpacing.sm),

          // Chip en cesta o botones ml (B: Wrap para responsividad)
          if (itemEnCesta != null)
            Semantics(
              button: true,
              label:
                  '${itemEnCesta.ml}ml agregado por S/${_fmtPrecio(itemEnCesta.precio)}. Toca para quitar del pedido',
              child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              child: InkWell(
                onTap: widget.onQuitar,
                splashColor: AppColors.primaryDark.withValues(alpha: 0.3),
                highlightColor: AppColors.primaryDark.withValues(alpha: 0.15),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                      const SizedBox(width: 4),
                      Text(
                        '${itemEnCesta.ml}ml · S/${_fmtPrecio(itemEnCesta.precio)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.close_rounded, size: 12, color: Colors.white70),
                    ],
                  ),
                ),
              ),
            ),
            )
          else
              Row(
              children: [
                if (perfume.precio2ml != null)
                  _MlBtn(ml: 2, precio: perfume.precio2ml!, onTap: () => widget.onAgregar(2)),
                if (perfume.precio5ml != null)
                  _MlBtn(ml: 5, precio: perfume.precio5ml!, onTap: () => widget.onAgregar(5)),
                if (perfume.precio10ml != null)
                  _MlBtn(ml: 10, precio: perfume.precio10ml!, onTap: () => widget.onAgregar(10)),
              ],
            ),
            ],
          ),
          if (perfume.completos.isNotEmpty && itemEnCesta == null) ...[
            const SizedBox(height: AppSpacing.xs),
            InkWell(
              onTap: () => setState(() => _completoExpandido = !_completoExpandido),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _completoExpandido ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '¿Frasco completo?',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_completoExpandido)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final c in perfume.completos)
                      _MlBtn(ml: c.ml, precio: c.precio, onTap: () => widget.onAgregar(c.ml)),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// botón ml, animación 160ms (era 120ms)
class _MlBtn extends StatefulWidget {
  const _MlBtn({
    required this.ml,
    required this.precio,
    required this.onTap,
  });
  final int          ml;
  final double       precio;
  final VoidCallback onTap;

  @override
  State<_MlBtn> createState() => _MlBtnState();
}

class _MlBtnState extends State<_MlBtn> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double>   _scale;

  @override
  void initState() {
    super.initState();
    _ctrl  = AnimationController(vsync: this, duration: _kFast);
    _scale = Tween(begin: 1.0, end: 0.88).animate(
        CurvedAnimation(parent: _ctrl, curve: Curves.easeIn));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  // El scale-in/out es puramente visual — antes se esperaba a que terminara
  // (~320ms) para recién agregar el ítem a la cesta, lo que hacía sentir
  // lento agregar varios perfumes seguidos. Ahora onTap() corre al toque y
  // la animación se dispara en paralelo, sin bloquearlo.
  void _onTap() {
    widget.onTap();
    _ctrl.forward().then((_) {
      if (mounted) _ctrl.reverse();
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: AppSpacing.sm),
        child: Semantics(
          button: true,
          label: 'Agregar ${widget.ml}ml por S/${_fmtPrecio(widget.precio)}',
          child: GestureDetector(
          onTap: _onTap,
          child: ScaleTransition(
            scale: _scale,
            child: Container(
              // vertical 10 (era 6): acerca el alto real del botón al mínimo
              // táctil de 44dp — antes rondaba 34px y generaba mis-taps al
              // agregar perfumes seguidos.
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                boxShadow: const [
                  BoxShadow(
                    color: AppColors.shadowColor,
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${widget.ml}ml',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'S/${_fmtPrecio(widget.precio)}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
      );
}

// ── Paso 3: Resumen + confirmar ───────────────────────────────────────────────
