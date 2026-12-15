import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/estadisticas/providers/cotizaciones_14d_provider.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart';
import 'package:perfuteca/features/estadisticas/screens/analisis_tab.dart';
import 'package:perfuteca/features/estadisticas/screens/clientes_tab.dart';
import 'package:perfuteca/features/estadisticas/screens/cotizaciones_tab.dart';
import 'package:perfuteca/features/estadisticas/screens/historico_tab.dart';
import 'package:perfuteca/features/estadisticas/screens/resumen_tab.dart';
import 'package:perfuteca/features/estadisticas/screens/ventas_tab.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

class EstadisticasScreen extends ConsumerStatefulWidget {
  const EstadisticasScreen({super.key});

  @override
  ConsumerState<EstadisticasScreen> createState() =>
      _EstadisticasScreenState();
}

class _EstadisticasScreenState extends ConsumerState<EstadisticasScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  bool _refrescando = false;
  // Al volver a "Más" desde otra pestaña se muestra el menú; las secciones
  // ya abiertas siguen montadas (conservan búsqueda/filtros y no recargan).
  final _masKey = GlobalKey<_MasTabState>();

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 3, vsync: this);
    // Precarga Histórico mientras se mira Resumen: al cambiar de tab los
    // datos ya están (keepAlive). Mismo provider/invalidaciones que antes,
    // así que no cambia cuándo se refrescan.
    Future.microtask(() {
      if (mounted) ref.read(historialGlobalProvider.future).ignore();
    });
    _tab.addListener(() {
      if (_tab.index == 2 && _tab.previousIndex != 2) {
        _masKey.currentState?.volverAlMenu();
      }
    });
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Row(children: [
          const Icon(Icons.bar_chart_rounded,
              color: AppColors.primary, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Text('Estadísticas',
              style: AppTextStyles.heading2.copyWith(fontSize: 18)),
        ]),
        actions: [
          IconButton(
            icon: _refrescando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  )
                : const Icon(Icons.refresh_rounded, size: 20),
            color: AppColors.textMuted,
            tooltip: 'Recargar',
            onPressed: _refrescando
                ? null
                : () async {
                    setState(() => _refrescando = true);
                    ref.invalidate(resumenBackendProvider);
                    ref.invalidate(historialProvider);
                    ref.invalidate(pendientesProvider);
                    ref.invalidate(ventasDelDiaProvider);
                    ref.invalidate(historicoBackendProvider);
                    ref.invalidate(historialGlobalProvider);
                    ref.invalidate(clientesStatsProvider);
                    ref.invalidate(cotizaciones14dProvider);
                    try {
                      await ref.read(resumenBackendProvider.future);
                    } catch (_) {}
                    if (mounted) setState(() => _refrescando = false);
                  },
          ),
        ],
        bottom: TabBar(
          controller: _tab,
          labelColor:           AppColors.primaryDark,
          unselectedLabelColor: AppColors.textMuted,
          indicator: BoxDecoration(
            color:        AppColors.primaryPale,
            borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
            border:       Border.all(color: AppColors.primaryLight),
          ),
          indicatorSize:    TabBarIndicatorSize.tab,
          indicatorPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          labelStyle: AppTextStyles.button.copyWith(fontSize: 11),
          unselectedLabelStyle:
              AppTextStyles.caption.copyWith(fontWeight: FontWeight.w500),
          tabs: const [
            Tab(
              icon: Icon(Icons.dashboard_rounded, size: 18),
              text: 'Resumen',
              iconMargin: EdgeInsets.only(bottom: 2),
            ),
            Tab(
              icon: Icon(Icons.history_rounded, size: 18),
              text: 'Histórico',
              iconMargin: EdgeInsets.only(bottom: 2),
            ),
            Tab(
              icon: Icon(Icons.more_horiz_rounded, size: 18),
              text: 'Más',
              iconMargin: EdgeInsets.only(bottom: 2),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: TabBarView(
              controller: _tab,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                const ResumenTab(),
                const HistoricoTab(),
                _MasTab(key: _masKey),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Tab "Más" — menú de navegación interna ─────────────────────────────────────

class _MasTab extends ConsumerStatefulWidget {
  const _MasTab({super.key});

  @override
  ConsumerState<_MasTab> createState() => _MasTabState();
}

class _MasTabState extends ConsumerState<_MasTab>
    with AutomaticKeepAliveClientMixin {
  // Sin keep-alive el TabBarView destruía esta pestaña al salir de ella y
  // las secciones visitadas se volvían a montar (y a pedir datos).
  @override
  bool get wantKeepAlive => true;

  // Orden fijo — define el índice de cada sección dentro del IndexedStack.
  static const _secciones = ['ventas', 'clientes', 'stock', 'cotizaciones'];

  String? _seccion;
  // Secciones abiertas al menos una vez. Solo esas se montan: antes el
  // IndexedStack construía las 4 al entrar a "Más" y cada una pedía sus
  // datos (historial, todos los clientes, catálogo completo, cotizaciones)
  // aunque solo se mirara el menú.
  final _visitadas = <String>{};

  void volverAlMenu() {
    if (_seccion != null) setState(() => _seccion = null);
  }

  void _abrir(String s) => setState(() {
        _seccion = s;
        _visitadas.add(s);
      });

  Widget _seccionWidget(String s) => switch (s) {
        'ventas'       => const VentasTab(),
        'clientes'     => const ClientesTab(),
        'stock'        => const AnalisisTab(),
        'cotizaciones' => const CotizacionesTab(),
        _              => const SizedBox.shrink(),
      };

  String _titulo(String seccion) => switch (seccion) {
    'ventas'       => 'Ventas',
    'clientes'     => 'Clientes',
    'stock'        => 'Stock',
    'cotizaciones' => 'Cotizaciones',
    _              => seccion,
  };

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // IndexedStack (no un swap condicional) mantiene montadas las secciones
    // ya visitadas — sin esto, cada vuelta al menú destruía la sección y
    // perdía su búsqueda/filtros (wantKeepAlive solo protege contra la
    // virtualización de TabBarView/listas, no contra sacar el widget del
    // árbol). Las no visitadas son un SizedBox: no piden datos.
    final index = _seccion == null ? 0 : _secciones.indexOf(_seccion!) + 1;

    return Column(
      children: [
        if (_seccion != null) ...[
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            child: Row(
              children: [
                IconButton(
                  onPressed: volverAlMenu,
                  icon: const Icon(Icons.arrow_back_rounded),
                  color: AppColors.textPrimary,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  _titulo(_seccion!),
                  style: AppTextStyles.heading2.copyWith(fontSize: 16),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
        ],
        Expanded(
          child: IndexedStack(
            index: index,
            children: [
              _MenuMas(onSelect: _abrir),
              for (final s in _secciones)
                _visitadas.contains(s)
                    ? _seccionWidget(s)
                    : const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
}

class _MenuMas extends StatelessWidget {
  const _MenuMas({required this.onSelect});
  final void Function(String) onSelect;

  @override
  Widget build(BuildContext context) {
    const items = [
      (icon: Icons.receipt_long_rounded,  label: 'Ventas',       key: 'ventas'),
      (icon: Icons.group_rounded,         label: 'Clientes',     key: 'clientes'),
      (icon: Icons.inventory_2_rounded,   label: 'Stock',        key: 'stock'),
      (icon: Icons.request_quote_rounded, label: 'Cotizaciones', key: 'cotizaciones'),
    ];

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      itemCount: items.length,
      separatorBuilder: (_, __) =>
          const Divider(height: 1, indent: 56),
      itemBuilder: (_, i) => ListTile(
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.primaryPale,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          ),
          child: Icon(items[i].icon, color: AppColors.primary, size: 20),
        ),
        title: Text(
          items[i].label,
          style: AppTextStyles.body.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        trailing: const Icon(
            Icons.chevron_right_rounded, color: AppColors.textMuted),
        onTap: () => onSelect(items[i].key),
      ),
    );
  }
}
