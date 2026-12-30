import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:perfuteca/features/busqueda/screens/busqueda_screen.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/features/catalogo/screens/catalogo_screen.dart';
import 'package:perfuteca/features/catalogo/screens/detalle_perfume_screen.dart';
import 'package:perfuteca/features/marcas/screens/marcas_screen.dart';
import 'package:perfuteca/features/notas/screens/notas_screen.dart';
import 'package:perfuteca/features/estadisticas/screens/estadisticas_screen.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/features/ventas/screens/ventas_screen.dart';
import 'package:perfuteca/theme/app_theme.dart';

// ── Navigator keys ────────────────────────────────────────────────────────────
final _rootNavigatorKey   = GlobalKey<NavigatorState>(debugLabel: 'root');
final _catalogoNavKey     = GlobalKey<NavigatorState>(debugLabel: 'catalogo');
final _marcasNavKey       = GlobalKey<NavigatorState>(debugLabel: 'marcas');
final _ventasNavKey       = GlobalKey<NavigatorState>(debugLabel: 'ventas');
final _notasNavKey        = GlobalKey<NavigatorState>(debugLabel: 'notas');
final _estadisticasNavKey = GlobalKey<NavigatorState>(debugLabel: 'estadisticas');

// ── Transición fade + slide suave para rutas sobre el root navigator ──────────
Page<T> _fadeSlidePage<T>(GoRouterState state, Widget child) =>
    CustomTransitionPage<T>(
      key:   state.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 280),
      transitionsBuilder: (_, animation, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.04),
            end:   Offset.zero,
          ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
          child: child,
        ),
      ),
    );

// ── Router ────────────────────────────────────────────────────────────────────
final _router = GoRouter(
  navigatorKey:    _rootNavigatorKey,
  initialLocation: '/catalogo',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _Shell(shell: shell),
      branches: [
        StatefulShellBranch(
          navigatorKey: _catalogoNavKey,
          routes: [
            GoRoute(path: '/catalogo', builder: (_, __) => const CatalogoScreen()),
          ],
        ),
        StatefulShellBranch(
          navigatorKey: _marcasNavKey,
          routes: [
            GoRoute(path: '/marcas', builder: (_, __) => const MarcasScreen()),
          ],
        ),
        StatefulShellBranch(
          navigatorKey: _ventasNavKey,
          routes: [
            GoRoute(path: '/ventas', builder: (_, __) => const VentasScreen()),
          ],
        ),
        StatefulShellBranch(
          navigatorKey: _notasNavKey,
          routes: [
            GoRoute(path: '/notas', builder: (_, __) => const NotasScreen()),
          ],
        ),
        StatefulShellBranch(
          navigatorKey: _estadisticasNavKey,
          routes: [
            GoRoute(path: '/estadisticas', builder: (_, __) => const EstadisticasScreen()),
          ],
        ),
      ],
    ),

    // Detalle de perfume — con animación fade+slide
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/catalogo/:id',
      pageBuilder: (_, state) => _fadeSlidePage(
        state,
        DetallePerfumeScreen(idPerfume: state.pathParameters['id']!),
      ),
    ),

    // Búsqueda — con animación fade+slide
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/busqueda',
      pageBuilder: (_, state) => _fadeSlidePage(state, const BusquedaScreen()),
    ),
  ],
);

// ── App ───────────────────────────────────────────────────────────────────────
class PerfutecaApp extends StatelessWidget {
  const PerfutecaApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title:                      'Perfuteca',
    theme:                      AppTheme.light,
    routerConfig:               _router,
    debugShowCheckedModeBanner: false,
  );
}

// ── Shell con NavigationBar (sombra superior) ─────────────────────────────────
class _Shell extends ConsumerStatefulWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> with WidgetsBindingObserver {
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Bug Android (edge-to-edge, One UI): si la app pasa a segundo plano con el
  // teclado abierto (ej. ir a WhatsApp a copiar datos del cliente), el sistema
  // cierra el teclado pero Flutter no recibe el nuevo inset → viewInsets.bottom
  // queda con la altura vieja y el Scaffold deja un hueco en blanco donde
  // estaba el teclado. Quitar el foco ANTES de salir cierra el teclado
  // mientras la ventana sigue visible, así Flutter sí recibe inset = 0.
  // El texto escrito no se pierde (los controllers no se tocan).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        FocusManager.instance.primaryFocus?.unfocus();
      case AppLifecycleState.paused:
        FocusManager.instance.primaryFocus?.unfocus();
        // Entregado/Anulado esperando su "Deshacer": se envían ya. Si
        // Android cierra la app con el snackbar abierto, el cambio nunca
        // llegaba al API. Se cierra el snackbar para que al volver no
        // ofrezca un "Deshacer" que ya no deshace nada.
        ref.read(cambioEstadoDiferidoProvider.notifier).confirmarTodas();
        ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
      case AppLifecycleState.resumed:
        // Red de seguridad: al volver ningún campo tiene foco (se quitó al
        // salir); pedir al sistema que oculte el IME fuerza a Android a
        // reenviar los insets por si el hueco quedó igual.
        SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Pre-calienta los providers clave al abrir la app, sin esperar a que el
    // usuario toque cada tab. Así la caché (o la red) empieza a trabajar de
    // inmediato en segundo plano.
    Future.microtask(() {
      ref.read(catalogoProvider);
      ref.read(marcasProvider);
      ref.read(perfumesMapProvider);
      ref.read(historialProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: widget.shell,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          boxShadow: [
            BoxShadow(
              color:      Color(0x1A2C1A0E),
              blurRadius: 16,
              offset:     Offset(0, -3),
            ),
          ],
        ),
        child: NavigationBar(
          selectedIndex:         widget.shell.currentIndex,
          onDestinationSelected: widget.shell.goBranch,
          destinations: const [
            NavigationDestination(
              icon:         Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view_rounded),
              label:        'Catálogo',
            ),
            NavigationDestination(
              icon:         Icon(Icons.storefront_outlined),
              selectedIcon: Icon(Icons.storefront_rounded),
              label:        'Marcas',
            ),
            NavigationDestination(
              icon:         Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long_rounded),
              label:        'Ventas',
            ),
            NavigationDestination(
              icon:         Icon(Icons.local_florist_outlined),
              selectedIcon: Icon(Icons.local_florist_rounded),
              label:        'Notas',
            ),
            NavigationDestination(
              icon:         Icon(Icons.bar_chart_outlined),
              selectedIcon: Icon(Icons.bar_chart_rounded),
              label:        'Estadísticas',
            ),
          ],
        ),
      ),
    );
  }
}
