import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/features/cotizaciones/screens/nueva_cotizacion_screen.dart';
import 'package:perfuteca/features/ventas/providers/cotizaciones_hoy_provider.dart';
import 'package:perfuteca/features/ventas/screens/agradecer_screen.dart';
import 'package:perfuteca/features/ventas/screens/cotizaciones_hoy_screen.dart';
import 'package:perfuteca/features/ventas/screens/pendientes_screen.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

class VentasScreen extends ConsumerStatefulWidget {
  const VentasScreen({super.key});

  @override
  ConsumerState<VentasScreen> createState() => _VentasScreenState();
}

class _VentasScreenState extends ConsumerState<VentasScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  bool _refreshing = false;

  static const _subtitulos = ['Hoy', 'Cotización', 'Pendientes', 'Agradecer'];

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 4, vsync: this);
    // Repinta el título "Ventas · <sub-tab>" al tocar otra pestaña.
    _tab.addListener(() {
      if (!_tab.indexIsChanging) setState(() {});
    });
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  Future<void> _onRefresh() async {
    setState(() => _refreshing = true);
    // Igual que el pull-to-refresh de Pendientes: las que esperan su
    // "Deshacer" (o el API) siguen ocultas para no revivirlas.
    ref.read(pendientesRemovidosProvider.notifier).state =
        ref.read(cambioEstadoDiferidoProvider.notifier).enEspera;
    ref.invalidate(pendientesProvider);
    ref.read(agradecimientoRemovidosProvider.notifier).state = const {};
    ref.invalidate(porAgradecerProvider);
    ref.invalidate(cotizacionesHoyProvider);
    ref.invalidate(cotizacionesDelDiaProvider);
    // Catálogo en segundo plano: refresh() invalida el cache del backend
    // (Sheets → API, hasta 30min TTL) — sin esto, perfumes agregados en
    // Sheets no aparecían en el selector de Paso 2 de cotización. loadAll()
    // trae el resto de páginas para el buscador. No se espera: recargar el
    // catálogo completo es lo más lento y retenía el spinner aunque ventas
    // ya estuvieran al día. Sus errores los muestra el propio catálogo.
    final catalogoNotifier = ref.read(catalogoProvider.notifier);
    unawaited(catalogoNotifier
        .refresh()
        .then((_) => catalogoNotifier.loadAll())
        .catchError((_) {}));
    var ok = true;
    try {
      await Future.wait([
        ref.read(pendientesProvider.future),
        ref.read(porAgradecerProvider.future),
        ref.read(cotizacionesHoyProvider.future),
      ]);
    } catch (_) {
      // el error específico ya se muestra en cada pantalla vía AsyncError;
      // acá solo evitamos el SnackBar de éxito engañoso.
      ok = false;
    }
    if (!mounted) return;
    setState(() => _refreshing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? 'Actualizado' : 'No se pudo actualizar todo'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Row(children: [
          const Icon(Icons.receipt_long_rounded,
              color: AppColors.primary, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Text('Ventas · ${_subtitulos[_tab.index]}',
              style: AppTextStyles.heading2.copyWith(fontSize: 18)),
        ]),
        actions: [
          IconButton(
            icon: _refreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: AppColors.textMuted),
                  )
                : const Icon(Icons.refresh_rounded, size: 20),
            color: AppColors.textMuted,
            tooltip: 'Actualizar',
            onPressed: _refreshing ? null : _onRefresh,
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
          labelStyle: AppTextStyles.button
              .copyWith(fontSize: AppTextStyles.caption.fontSize),
          unselectedLabelStyle:
              AppTextStyles.caption.copyWith(fontWeight: FontWeight.w500),
          tabs: const [
            Tab(
              icon: Icon(Icons.today_rounded, size: 18),
              text: 'Hoy',
              iconMargin: EdgeInsets.only(bottom: 2),
            ),
            Tab(
              icon: Icon(Icons.request_quote_outlined, size: 18),
              text: 'Cotización',
              iconMargin: EdgeInsets.only(bottom: 2),
            ),
            Tab(
              iconMargin: EdgeInsets.only(bottom: 2),
              text: 'Pendientes',
              icon: _PendientesBadge(),
            ),
            Tab(
              iconMargin: EdgeInsets.only(bottom: 2),
              text: 'Agradecer',
              icon: _AgradecerBadge(),
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        physics: const NeverScrollableScrollPhysics(),
        children: const [
          CotizacionesHoyScreen(),
          NuevaCotizacionScreen(),
          PendientesScreen(),
          AgradecerScreen(),
        ],
      ),
    );
  }
}

/// Badge del contador de pendientes, aislado para no re-renderizar todo
/// el Scaffold/TabBar cuando cambia `pendientesProvider`.
class _PendientesBadge extends ConsumerWidget {
  const _PendientesBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(pendientesProvider.select(
      (a) => (a.valueOrNull ?? const []).map((v) => v.idCompra).toSet().length,
    ));
    return Badge(
      isLabelVisible: count > 0,
      backgroundColor: AppColors.warning,
      label: Text('$count'),
      child: const Icon(Icons.schedule_rounded, size: 18),
    );
  }
}


/// Badge de órdenes por agradecer — descuenta las ya ocultadas optimistamente.
class _AgradecerBadge extends ConsumerWidget {
  const _AgradecerBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(porAgradecerProvider.select(
      (a) => (a.valueOrNull ?? const []).map((v) => v.idCompra).toSet(),
    ));
    final removidos = ref.watch(agradecimientoRemovidosProvider);
    final count = ids.difference(removidos).length;
    return Badge(
      isLabelVisible: count > 0,
      backgroundColor: AppColors.whatsappDark,
      label: Text('$count'),
      child: const Icon(Icons.favorite_border_rounded, size: 18),
    );
  }
}
