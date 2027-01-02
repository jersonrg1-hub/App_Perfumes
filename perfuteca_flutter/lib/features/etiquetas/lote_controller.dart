import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/etiquetas/aviso_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/pantalla_encendida.dart';
import 'package:perfuteca/features/etiquetas/providers/continuo_etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/models/perfume.dart';

/// Entre pedidos: sin pausa, contando para seguir solo, o detenida a mano.
enum PausaLote { ninguna, cuenta, detenida }

class EstadoLote {
  const EstadoLote({
    this.incluidas = const {},
    this.tramos = const [],
    this.total = 0,
    this.copias = 1,
    this.tramo = 0,
    this.pausa = PausaLote.ninguna,
    this.segundos = 0,
    this.preparando = false,
    this.tocado = false,
    this.errorPreparar,
  });

  /// Filas marcadas: (pedido, fila).
  final Set<(int, int)> incluidas;

  /// Un tramo por pedido con filas marcadas (sale de [incluidas]).
  final List<TramoLote> tramos;

  /// Etiquetas que salen en total (con copias).
  final int total;

  /// Copias (solo con una sola etiqueta en el lote).
  final int copias;

  /// Tramo que se imprime o se imprimió último.
  final int tramo;
  final PausaLote pausa;

  /// Segundos que faltan en la cuenta ([PausaLote.cuenta]).
  final int segundos;

  /// Pasando las etiquetas a bits (antes de que la impresora conecte).
  final bool preparando;

  /// La usuaria ya cambió la selección (no rehacerla al cargar los impresos).
  final bool tocado;

  /// "No se pudo preparar la etiqueta de X: …"; solo en el estado que lo trae.
  final String? errorPreparar;

  EstadoLote copyWith({
    Set<(int, int)>? incluidas,
    List<TramoLote>? tramos,
    int? total,
    int? copias,
    int? tramo,
    PausaLote? pausa,
    int? segundos,
    bool? preparando,
    bool? tocado,
    String? errorPreparar,
  }) =>
      EstadoLote(
        incluidas: incluidas ?? this.incluidas,
        tramos: tramos ?? this.tramos,
        total: total ?? this.total,
        copias: copias ?? this.copias,
        tramo: tramo ?? this.tramo,
        pausa: pausa ?? this.pausa,
        segundos: segundos ?? this.segundos,
        preparando: preparando ?? this.preparando,
        tocado: tocado ?? this.tocado,
        errorPreparar: errorPreparar,
      );
}

class _FalloPreparar implements Exception {
  const _FalloPreparar(this.perfume, this.error);
  final Perfume perfume;
  final Object error;
}

/// Un lote de etiquetas, pedido por pedido: selección, preparación (con el
/// pedido siguiente por adelantado), impresión, marcas de frasco impreso,
/// avisos, cuenta regresiva entre pedidos y pantalla encendida.
class LoteEtiquetasController extends StateNotifier<EstadoLote> {
  LoteEtiquetasController(
    this._ref,
    this.pedidos, {
    required PrepararBits preparar,
    required PantallaEncendida pantalla,
  })  : _preparar = preparar,
        _pantalla = pantalla,
        unaSola = pedidos.fold(0, (s, p) => s + p.perfumes.length) == 1,
        // No es autoDispose: sigue vivo para guardar aunque se salga del lote.
        _impresas = _ref.read(etiquetasImpresasProvider.notifier),
        super(const EstadoLote()) {
    final impresos = _ref.read(etiquetasImpresasProvider).valueOrNull;
    _seleccion(incluidasIniciales(pedidos, impresos ?? const {}));
    if (impresos == null && varios) {
      _ref.read(etiquetasImpresasProvider.future).then((s) {
        if (!mounted || state.tocado) return;
        _seleccion(incluidasIniciales(pedidos, s));
      }, onError: (_) {});
    }
  }

  final Ref _ref;
  final List<PedidoEtiquetas> pedidos;
  final PrepararBits _preparar;
  final PantallaEncendida _pantalla;
  final EtiquetasImpresasNotifier _impresas;

  /// Una sola etiqueta en todo el lote: se puede pedir copias.
  final bool unaSola;
  bool get varios => pedidos.length > 1;

  final _preparadas = <Perfume, Future<List<int>>>{};
  Timer? _cuenta;
  bool _pantallaActiva = false;

  /// Tramo que se está imprimiendo y hasta qué etiqueta ya se guardó: los
  /// frascos se marcan a medida que salen (salir a mitad no los pierde).
  TramoLote? _enCurso;
  int _marcadasHasta = 0;

  ImpresionController get _impresion => _ref.read(impresionControllerProvider.notifier);
  EstadoImpresion get _estadoImpresion => _ref.read(impresionControllerProvider);

  /// Preparando, conectando o imprimiendo.
  bool get ocupado => state.preparando || _impresion.ocupado;

  /// No se puede cambiar la selección: ocupado, entre pedidos o tras un error.
  bool get bloqueado =>
      ocupado ||
      state.pausa != PausaLote.ninguna ||
      _estadoImpresion.fase == FaseImpresion.error;

  PedidoEtiquetas? get pedidoActual =>
      state.tramo < state.tramos.length ? pedidos[state.tramos[state.tramo].pedido] : null;

  int get _porFila => unaSola ? state.copias : 1;

  /// Lo que sale en el tramo [t], en orden (con copias).
  List<Perfume> perfumesDe(TramoLote t) => [
        for (final f in t.filas)
          for (var c = 0; c < _porFila; c++) pedidos[t.pedido].perfumes[f],
      ];

  /// Clave de frasco de cada etiqueta de [t] (vacía si el pedido no tiene).
  List<String> clavesDe(TramoLote t) {
    final claves = pedidos[t.pedido].claves;
    if (claves.isEmpty) return const [];
    return [
      for (final f in t.filas)
        for (var c = 0; c < _porFila; c++) claves[f],
    ];
  }

  @override
  set state(EstadoLote value) {
    super.state = value;
    _actualizarPantalla();
  }

  // ── Selección ──────────────────────────────────────────────────────────────

  void alternarFila(int pedido, int fila, bool incluir) {
    if (bloqueado) return;
    final s = {...state.incluidas};
    incluir ? s.add((pedido, fila)) : s.remove((pedido, fila));
    _cambiarLote(s);
  }

  /// Casilla del pedido: si estaban todas, las quita; si no, las pone.
  void alternarPedido(int pedido) {
    if (bloqueado) return;
    final n = pedidos[pedido].perfumes.length;
    final todas = [for (var f = 0; f < n; f++) f].every((f) => state.incluidas.contains((pedido, f)));
    final s = {...state.incluidas};
    for (var f = 0; f < n; f++) {
      todas ? s.remove((pedido, f)) : s.add((pedido, f));
    }
    _cambiarLote(s);
  }

  void cambiarCopias(int delta) {
    if (bloqueado || !unaSola) return;
    final c = state.copias + delta;
    if (c < 1) return;
    _cambiarLote(state.incluidas, copias: c);
  }

  void _cambiarLote(Set<(int, int)> incluidas, {int? copias}) {
    state = state.copyWith(tocado: true);
    _seleccion(incluidas, copias: copias);
    _alInicio();
  }

  void _seleccion(Set<(int, int)> incluidas, {int? copias}) {
    final c = copias ?? state.copias;
    final tramos = tramosLote(pedidos, incluidas);
    final porFila = unaSola ? c : 1;
    state = state.copyWith(
      incluidas: incluidas,
      copias: c,
      tramos: tramos,
      total: tramos.fold<int>(0, (s, t) => s + t.filas.length * porFila),
    );
  }

  /// Vuelve al primer pedido sin marcas de "impresa".
  void _alInicio() {
    _cancelarCuenta();
    state = state.copyWith(tramo: 0, pausa: PausaLote.ninguna);
    _impresion.reiniciar();
  }

  // ── Impresión ──────────────────────────────────────────────────────────────

  Future<void> imprimirTodo() async {
    if (ocupado) return;
    state = state.copyWith(tocado: true); // los impresos que lleguen tarde ya no cambian la selección
    _alInicio();
    await _imprimirTramo();
  }

  Future<void> siguientePedido() async {
    _cancelarCuenta();
    if (ocupado || state.tramo + 1 >= state.tramos.length) {
      // Que la cuenta no quede congelada si no se pudo seguir.
      if (state.pausa == PausaLote.cuenta) state = state.copyWith(pausa: PausaLote.detenida);
      return;
    }
    state = state.copyWith(tramo: state.tramo + 1, pausa: PausaLote.ninguna);
    _impresion.reiniciar();
    await _imprimirTramo();
  }

  /// Desde la que falló, preparando todo otra vez (toma lo editado).
  Future<void> reintentar() async {
    if (!_enError) return;
    await _imprimirTramo(desde: _estadoImpresion.fallaEn ?? 0, rehacer: true);
  }

  /// La que falló sí salió: se marca y se sigue con la siguiente. No aplica
  /// si falló al conectar (esa seguro no salió).
  Future<void> siSalio() async {
    if (!_enError || _estadoImpresion.fallaAlConectar) return;
    final f = _estadoImpresion.fallaEn ?? 0;
    if (state.tramo < state.tramos.length) _marcar(state.tramos[state.tramo], f, f + 1);
    await _imprimirTramo(desde: f + 1);
  }

  /// El pedido actual desde la primera, preparando todo otra vez.
  Future<void> empezarDeNuevo() async {
    if (!_enError) return;
    await _imprimirTramo(rehacer: true);
  }

  bool get _enError => !ocupado && _estadoImpresion.fase == FaseImpresion.error;

  void pausar() {
    if (state.pausa != PausaLote.cuenta) return;
    _cancelarCuenta();
    state = state.copyWith(pausa: PausaLote.detenida);
  }

  /// Cambió "Seguir solo entre pedidos": apagarlo detiene la cuenta en curso.
  void alCambiarContinuo(bool continuo) {
    if (!continuo) pausar();
  }

  /// Deja los pedidos que faltan para después.
  void terminarAqui() {
    if (ocupado) return;
    _alInicio();
  }

  /// Se guardó un ajuste de etiqueta: lo preparado ya no sirve.
  void olvidarPreparadas() => _preparadas.clear();

  Future<void> _imprimirTramo({int desde = 0, bool rehacer = false}) async {
    if (ocupado || state.tramo >= state.tramos.length) return;
    if (rehacer) _preparadas.clear();
    final tramo = state.tramos[state.tramo];
    state = state.copyWith(preparando: true);
    final List<EtiquetaBits> bits;
    try {
      bits = await _bitsDe(perfumesDe(tramo));
    } on _FalloPreparar catch (e) {
      if (!mounted) return;
      final msg = 'No se pudo preparar la etiqueta de ${e.perfume.nombre}: ${e.error}';
      if (state.tramo > 0 && _estadoImpresion.fase == FaseImpresion.inactiva) {
        // El pedido no llegó a imprimirse (p. ej. tras la cuenta): vuelve a la
        // pausa del anterior; "Imprimir siguiente pedido" reintenta este. Si
        // venía de Reintentar / Sí salió / Empezar de nuevo, se queda aquí
        // con el error de impresión y sus botones.
        state = state.copyWith(
            preparando: false,
            errorPreparar: msg,
            tramo: state.tramo - 1,
            pausa: PausaLote.detenida);
        _avisar(TipoAviso.fallo);
      } else {
        state = state.copyWith(preparando: false, errorPreparar: msg);
      }
      return;
    }
    if (!mounted) return;
    final quedan = state.tramo + 1 < state.tramos.length;
    if (quedan) _adelantar(state.tramos[state.tramo + 1]);
    // imprimir() pasa a "conectando" antes de su primer await: la pantalla
    // no se apaga entre preparar e imprimir.
    _enCurso = tramo;
    _marcadasHasta = desde;
    final impresion = _impresion.imprimir(bits, desde: desde);
    state = state.copyWith(preparando: false);
    await impresion;
    if (!mounted) return;
    final e = _estadoImpresion;
    _marcarAvance(e.hechas);
    _enCurso = null;
    _avisar(avisoAlTerminar(fase: e.fase, quedanPedidos: quedan, etiquetasLote: state.total));
    if (e.fase == FaseImpresion.terminada && quedan) _trasTramo();
  }

  Future<List<EtiquetaBits>> _bitsDe(List<Perfume> lista) async {
    final out = <EtiquetaBits>[];
    for (var i = 0; i < lista.length; i++) {
      final List<int> bits;
      try {
        bits = await _preparada(lista[i]);
      } catch (e) {
        throw _FalloPreparar(lista[i], e);
      }
      out.add(EtiquetaBits(indice: i, bits: bits, ancho: kAnchoEtiqueta, alto: kAltoEtiqueta));
    }
    return out;
  }

  /// Bits de [p], del caché o preparándolos. Si fallan, se sacan del caché
  /// (el próximo intento prepara de nuevo) y el error no queda sin atender.
  Future<List<int>> _preparada(Perfume p) {
    final f = _preparadas[p] ??= _preparar(p);
    f.then((_) {}, onError: (Object _) {
      if (identical(_preparadas[p], f)) _preparadas.remove(p);
    });
    return f;
  }

  void _adelantar(TramoLote t) {
    for (final p in perfumesDe(t).toSet()) {
      _preparada(p);
    }
  }

  /// Guarda como impresos los frascos de las etiquetas [desde, hasta) de [t].
  void _marcar(TramoLote t, int desde, int hasta) {
    final claves = clavesDe(t);
    final nuevas = [for (var i = desde; i < hasta && i < claves.length; i++) claves[i]];
    if (nuevas.isEmpty) return;
    unawaited(_impresas.marcar(nuevas));
  }

  /// Guarda las etiquetas del tramo en curso que ya salieron (las < [hechas]).
  void _marcarAvance(int hechas) {
    final t = _enCurso;
    if (t == null || hechas <= _marcadasHasta) return;
    _marcar(t, _marcadasHasta, hechas);
    _marcadasHasta = hechas;
  }

  /// Sonido + vibración para no tener que mirar la pantalla (se apaga en ⋮).
  void _avisar(TipoAviso? tipo) {
    if (tipo == null) return;
    if (!(_ref.read(avisosEtiquetasActivosProvider).valueOrNull ?? true)) return;
    unawaited(_ref.read(avisoEtiquetasProvider).avisar(tipo));
  }

  // ── Entre pedidos ──────────────────────────────────────────────────────────

  void _trasTramo() {
    if (!(_ref.read(continuoEtiquetasProvider).valueOrNull ?? true)) {
      state = state.copyWith(pausa: PausaLote.detenida);
      return;
    }
    state = state.copyWith(pausa: PausaLote.cuenta, segundos: kSegundosContinuo);
    _cuenta = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (state.segundos > 1) {
        state = state.copyWith(segundos: state.segundos - 1);
      } else {
        _cancelarCuenta();
        unawaited(siguientePedido());
      }
    });
  }

  void _cancelarCuenta() {
    _cuenta?.cancel();
    _cuenta = null;
  }

  // ── Pantalla ───────────────────────────────────────────────────────────────

  /// Lo llama el provider cuando cambia la impresión.
  void alCambiarImpresion() {
    if (!mounted) return;
    final e = _estadoImpresion;
    // En "imprimiendo", hechas == i: ya salieron las anteriores a i.
    if (e.fase == FaseImpresion.imprimiendo ||
        e.fase == FaseImpresion.terminada ||
        e.fase == FaseImpresion.error) {
      _marcarAvance(e.hechas);
    }
    _actualizarPantalla();
  }

  void _actualizarPantalla() {
    final activa = state.preparando || state.pausa == PausaLote.cuenta || _impresion.ocupado;
    if (activa == _pantallaActiva) return;
    _pantallaActiva = activa;
    unawaited(_pantalla.mantener(activa));
  }

  @override
  void dispose() {
    _cancelarCuenta();
    if (_pantallaActiva) unawaited(_pantalla.mantener(false));
    super.dispose();
  }
}

/// Un controlador por lista de pedidos (la pantalla pasa siempre la misma).
/// autoDispose: al salir de la pantalla se corta como antes.
final loteEtiquetasProvider = StateNotifierProvider.autoDispose
    .family<LoteEtiquetasController, EstadoLote, List<PedidoEtiquetas>>((ref, pedidos) {
  final c = LoteEtiquetasController(
    ref,
    pedidos,
    preparar: ref.read(prepararBitsProvider),
    pantalla: ref.read(pantallaEncendidaProvider),
  );
  // Mantiene viva la impresión y sigue sus cambios (pantalla encendida).
  ref.listen(impresionControllerProvider, (_, __) => c.alCambiarImpresion());
  ref.listen(ajustesEtiquetasVersionProvider, (_, __) => c.olvidarPreparadas());
  // Que las preferencias estén cargadas cuando se lean.
  ref.listen(continuoEtiquetasProvider, (_, next) => c.alCambiarContinuo(next.valueOrNull ?? true));
  ref.listen(avisosEtiquetasActivosProvider, (_, __) {});
  return c;
});
