part of '../ventas_provider.dart';

// ── Historial de ventas (paginado, siempre fresco) ────────────────────────────

class HistorialState {
  const HistorialState({
    this.ventas = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.hasMore = true,
  });

  final List<VentaResponse> ventas;
  final bool isLoading;
  final bool isLoadingMore;
  final Object? error;
  final bool hasMore;

  HistorialState copyWith({
    List<VentaResponse>? ventas,
    bool? isLoading,
    bool? isLoadingMore,
    Object? error,
    bool clearError = false,
    bool? hasMore,
  }) =>
      HistorialState(
        ventas: ventas ?? this.ventas,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        error: clearError ? null : (error ?? this.error),
        hasMore: hasMore ?? this.hasMore,
      );
}

class HistorialNotifier extends Notifier<HistorialState> {
  static const _pageSize = 100;

  // Offset real ya consumido del servidor — distinto de state.ventas.length
  // porque el dedup por filaSheet puede descartar filas, y si se pagina por
  // el largo de la lista deduplicada el offset queda corrido para siempre.
  int _offset = 0;

  // Se incrementa en cada load(). loadMore() guarda el valor vigente al
  // arrancar y descarta su resultado si cambió — evita que una página
  // pedida antes de un refresh se aplique después sobre el estado ya
  // reseteado, corrompiendo _offset y duplicando/perdiendo filas.
  int _version = 0;

  @override
  HistorialState build() {
    Future.microtask(load);
    return const HistorialState(isLoading: true);
  }

  VentasRepository get _repo => ref.read(ventasRepositoryProvider);

  Future<void> load() async {
    final version = ++_version;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final page = await _repo.getVentas(
        limit: _pageSize,
        offset: 0,
        bypassCache: true,
      );
      if (version != _version) return;
      _offset = page.items.length;
      state = HistorialState(ventas: page.items, hasMore: page.hasMore);
    } catch (e) {
      if (version != _version) return;
      state = state.copyWith(isLoading: false, error: e);
    }
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.isLoadingMore || state.isLoading) return;
    final version = _version;
    state = state.copyWith(isLoadingMore: true);
    try {
      final page = await _repo.getVentas(
        limit: _pageSize,
        offset: _offset,
        bypassCache: true,
      );
      if (version != _version) return;
      _offset += page.items.length;
      final filasExistentes = state.ventas.map((v) => v.filaSheet).toSet();
      final nuevos =
          page.items.where((v) => !filasExistentes.contains(v.filaSheet));
      state = state.copyWith(
        ventas: [...state.ventas, ...nuevos],
        hasMore: page.hasMore,
        isLoadingMore: false,
      );
    } catch (e) {
      if (version != _version) return;
      state = state.copyWith(isLoadingMore: false, error: e);
    }
  }

  Future<void> refresh() => load();

  /// Los filtros de fecha del Historial filtran lo ya cargado: pide la
  /// siguiente página si aún no cubre desde [desde]. Sin esto "Este mes"
  /// mostraba solo la primera página y, si la lista no llenaba la pantalla,
  /// el scroll nunca pedía más. Se llama de nuevo con cada cambio de estado
  /// hasta quedar cubierto; se detiene ante un error (pull-to-refresh lo
  /// limpia).
  void cubrirDesde(DateTime desde) {
    if (state.isLoading || state.isLoadingMore || state.error != null) return;
    if (historialCubreDesde(state, desde)) return;
    loadMore();
  }
}

/// true si lo cargado ya incluye todas las ventas desde [desde] (día, hora
/// Perú). El backend las ordena por fecha descendente: basta con que la más
/// vieja cargada sea anterior a [desde], o que no queden páginas.
bool historialCubreDesde(HistorialState state, DateTime desde) {
  if (!state.hasMore) return true;
  final masVieja = fechaMasViejaVentas(state.ventas);
  return masVieja != null && masVieja.isBefore(desde);
}

/// Día de la venta más antigua con fecha legible, o null si no hay ninguna.
DateTime? fechaMasViejaVentas(List<VentaResponse> ventas) {
  DateTime? min;
  for (final v in ventas) {
    final d = DateTime.tryParse(v.fecha ?? '');
    if (d == null) continue;
    final dia = DateTime(d.year, d.month, d.day);
    if (min == null || dia.isBefore(min)) min = dia;
  }
  return min;
}

final historialProvider =
    NotifierProvider<HistorialNotifier, HistorialState>(HistorialNotifier.new);
