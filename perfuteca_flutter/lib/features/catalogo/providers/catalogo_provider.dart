import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/repositories/catalogo_repository.dart';

// ── Estado del catálogo con infinite scroll ───────────────────────────────────

class CatalogoState {
  const CatalogoState({
    this.perfumes = const [],
    this.total = 0,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.hasMore = true,
  });

  final List<Perfume> perfumes;
  final int total;
  final bool isLoading;
  final bool isLoadingMore;
  final Object? error;
  final bool hasMore;

  CatalogoState copyWith({
    List<Perfume>? perfumes,
    int? total,
    bool? isLoading,
    bool? isLoadingMore,
    Object? error,
    bool clearError = false,
    bool? hasMore,
  }) => CatalogoState(
    perfumes:      perfumes      ?? this.perfumes,
    total:         total         ?? this.total,
    isLoading:     isLoading     ?? this.isLoading,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    error:         clearError ? null : (error ?? this.error),
    hasMore:       hasMore       ?? this.hasMore,
  );
}

// ── Notifier ──────────────────────────────────────────────────────────────────

class CatalogoNotifier extends Notifier<CatalogoState> {
  static const _pageSize = 50;
  static const _loadAllPageSize = 500; // máximo que acepta el backend
  static const _invalidarCooldown = Duration(seconds: 10);

  DateTime? _ultimaInvalidacion;

  @override
  CatalogoState build() {
    // Carga inicial al construirse el provider.
    Future.microtask(load);
    return const CatalogoState(isLoading: true);
  }

  CatalogoRepository get _repo => ref.read(catalogoRepositoryProvider);

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final page = await _repo.getCatalogo(limit: _pageSize, offset: 0, bypassCache: true);
      state = CatalogoState(
        perfumes: page.items,
        total:    page.total,
        hasMore:  page.hasMore,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e);
    }
  }

  /// [limit] mayor que la página normal lo usa [loadAll] para traer el resto
  /// del catálogo en un solo request (el backend acepta hasta 500).
  Future<void> loadMore({int limit = _pageSize}) async {
    if (!state.hasMore || state.isLoadingMore || state.isLoading) return;
    state = state.copyWith(isLoadingMore: true);
    try {
      // bypassCache: true — igual que load(). Sin esto, páginas 2+ quedaban
      // cacheadas 6h (cache_config.dart), así que precio/stock editados en
      // un perfume fuera de la primera página podían tardar hasta 6h en
      // reflejarse al armar o convertir una cotización.
      final page = await _repo.getCatalogo(
        limit:  limit,
        offset: state.perfumes.length,
        bypassCache: true,
      );
      state = state.copyWith(
        perfumes:      [...state.perfumes, ...page.items],
        total:         page.total,
        hasMore:       page.hasMore,
        isLoadingMore: false,
      );
    } catch (e) {
      state = state.copyWith(isLoadingMore: false, error: e);
    }
  }

  /// Botón reload: invalida el cache del backend (Sheets → API) y recarga.
  /// Sin esto, load() solo saltaba el cache HTTP local — el backend seguía
  /// sirviendo el catálogo cacheado hasta 30 min tras editar Sheets.
  ///
  /// Cooldown de 10s: pull-to-refresh también dispara refresh() (RefreshIndicator
  /// en catalogo_screen), así que sin límite cada pull repetido pega directo a
  /// Sheets saltándose el TTL de 30 min que existe para acotar llamadas a la API.
  Future<void> refresh() async {
    final ahora = DateTime.now();
    final reciente = _ultimaInvalidacion != null &&
        ahora.difference(_ultimaInvalidacion!) < _invalidarCooldown;
    if (!reciente) {
      _ultimaInvalidacion = ahora;
      try {
        await _repo.invalidarCache();
      } catch (_) {
        // Si falla la invalidación (offline, key no configurada), igual
        // intentamos recargar — puede que el cache ya haya expirado solo.
      }
    }
    await load();
  }

  /// Refresca desde la página 1 (bypassCache) pero restaura la profundidad
  /// ya cargada antes de publicar el nuevo estado, en un solo cambio de
  /// estado — así ninguna pantalla que observe `catalogoProvider` ve la
  /// lista truncarse a la primera página mientras se recarga el resto.
  Future<void> refreshPreservandoProfundidad() async {
    final cantidadPrevia = state.perfumes.length;
    try {
      var page = await _repo.getCatalogo(limit: _pageSize, offset: 0, bypassCache: true);
      var perfumes = page.items;
      var hasMore   = page.hasMore;
      var total     = page.total;
      while (perfumes.length < cantidadPrevia && hasMore) {
        final next = await _repo.getCatalogo(
          limit: (cantidadPrevia - perfumes.length).clamp(1, _loadAllPageSize),
          offset: perfumes.length,
          bypassCache: true,
        );
        perfumes = [...perfumes, ...next.items];
        hasMore  = next.hasMore;
        total    = next.total;
      }
      state = CatalogoState(perfumes: perfumes, total: total, hasMore: hasMore);
    } catch (e) {
      state = state.copyWith(error: e);
    }
  }

  /// Reponer/quitar stock desde el tab Análisis. Valida la cantidad y arma
  /// el delta con signo — el screen solo pasa el modo (agregar/quitar) y el
  /// valor ingresado, sin decidir reglas de negocio.
  /// Lanza ValidationException si la cantidad es inválida o excede el stock
  /// actual (al quitar). Retorna el stock_ml nuevo tras el ajuste.
  Future<double> ajustarStock({
    required String idPerfume,
    required double stockActual,
    required bool agregar,
    required double valorIngresado,
  }) {
    if (valorIngresado <= 0) {
      throw const ValidationException('Ingresa una cantidad válida');
    }
    if (!agregar && valorIngresado > stockActual) {
      throw ValidationException(
        'No puede quitar más del stock actual (${stockActual.toStringAsFixed(0)} ml)',
      );
    }
    final delta = agregar ? valorIngresado : -valorIngresado;
    return _repo.ajustarStock(idPerfume, delta);
  }

  /// Carga todas las páginas restantes (usado por selectores que necesitan
  /// el catálogo completo para buscar/filtrar, ej. nueva cotización).
  Future<void> loadAll() async {
    // loadMore() no baja hasMore cuando falla — sin el chequeo de error, un
    // error de red (offline, backend caído) deja hasMore=true para siempre y
    // este while reintenta sin límite ni espera, martillando el backend.
    while (state.hasMore && state.error == null) {
      // Esperar con un Timer mientras otro load()/loadMore() está en curso:
      // ahí loadMore() vuelve sin hacer nada, y llamarlo en loop giraba solo
      // en microtasks — la respuesta de red nunca se procesaba y la app se
      // congelaba (p. ej. ↻ de Ventas mientras otro loadAll() paginaba).
      if (state.isLoading || state.isLoadingMore) {
        await Future.delayed(const Duration(milliseconds: 50));
        continue;
      }
      // Resto en un solo request: con páginas de 50 eran 2-3 viajes en
      // serie antes de poder mostrar Histórico/Pendientes.
      await loadMore(limit: _loadAllPageSize);
    }
  }
}

final catalogoProvider = NotifierProvider<CatalogoNotifier, CatalogoState>(
  CatalogoNotifier.new,
);

// ── Marcas ────────────────────────────────────────────────────────────────────

final marcasProvider = FutureProvider<List<String>>((ref) {
  return ref.watch(catalogoRepositoryProvider).getMarcas();
});

// ── Detalle de perfume (por ID) ───────────────────────────────────────────────

final perfumeDetalleProvider = FutureProvider.family<Perfume, String>((ref, id) {
  return ref.watch(catalogoRepositoryProvider).getDetalle(id);
});

// ── Mapa completo id → Perfume (para lookup en ventas/historial) ──────────────
// Normaliza el id a entero ("10.0" → "10") para que coincida con el id de ventas.

String normalizeId(String id) {
  final n = double.tryParse(id);
  return n != null ? n.toInt().toString() : id;
}

/// Derivado de [catalogoProvider] en vez de pedir el catálogo por su cuenta:
/// antes Pendientes/Agradecer/Notas/Estadísticas bajaban el catálogo entero
/// otra vez aunque `catalogoProvider` ya lo tuviera.
///
/// - Primer build: completa el catálogo con `loadAll()` (sin red si ya está
///   todo cargado).
/// - Rebuild por `invalidate`/`refresh` (pull-to-refresh o reintentar en
///   Resumen, Histórico, Historial, Notas): recarga el catálogo desde la red
///   (bypassCache) antes de armar el mapa — así perfumes nuevos siguen
///   resolviendo nombre igual que cuando este provider hacía su propio fetch.
final perfumesMapProvider = FutureProvider<Map<String, Perfume>>((ref) async {
  // En un rebuild Riverpod conserva el valor/error anterior en ref.state;
  // en el primer build no hay ninguno.
  final esRecarga = ref.state.hasValue || ref.state.hasError;
  final notifier = ref.read(catalogoProvider.notifier);
  // Si tiene éxito publica estado sin error; si falla, deja el error y el
  // mapa lo propaga abajo (las pantallas muestran reintentar).
  if (esRecarga) await notifier.refreshPreservandoProfundidad();
  await notifier.loadAll();
  final estado = ref.read(catalogoProvider);
  if (estado.error != null) throw estado.error!;
  return {
    for (final p in estado.perfumes) normalizeId(p.idPerfume): p,
  };
});
