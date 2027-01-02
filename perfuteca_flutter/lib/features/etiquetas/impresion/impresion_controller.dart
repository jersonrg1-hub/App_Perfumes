import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';

enum FaseImpresion { inactiva, conectando, imprimiendo, terminada, error }

class EstadoImpresion {
  const EstadoImpresion({
    this.fase = FaseImpresion.inactiva,
    this.hechas = 0,
    this.total = 0,
    this.mensaje,
    this.fallaEn,
    this.fallaAlConectar = false,
  });
  final FaseImpresion fase;

  /// Etiquetas del lote ya impresas (las de índice < hechas).
  final int hechas;
  final int total;
  final String? mensaje;

  /// Índice (0-based) de la etiqueta que falló; "Reintentar desde la N+1".
  final int? fallaEn;

  /// El error fue al conectar: la etiqueta [fallaEn] seguro no salió.
  final bool fallaAlConectar;

  EstadoImpresion copyWith({
    FaseImpresion? fase,
    int? hechas,
    int? total,
    String? mensaje,
    int? fallaEn,
    bool fallaAlConectar = false,
  }) =>
      EstadoImpresion(
        fase: fase ?? this.fase,
        hechas: hechas ?? this.hechas,
        total: total ?? this.total,
        mensaje: mensaje,
        fallaEn: fallaEn,
        fallaAlConectar: fallaAlConectar,
      );
}

enum EstadoEtiqueta { pendiente, imprimiendo, impresa, fallo }

/// Cómo va la etiqueta [i] del lote (para marcarla en la lista).
EstadoEtiqueta estadoEtiqueta(EstadoImpresion e, int i) => switch (e.fase) {
      FaseImpresion.inactiva => EstadoEtiqueta.pendiente,
      FaseImpresion.terminada =>
        i < e.total ? EstadoEtiqueta.impresa : EstadoEtiqueta.pendiente,
      FaseImpresion.conectando =>
        i < e.hechas ? EstadoEtiqueta.impresa : EstadoEtiqueta.pendiente,
      FaseImpresion.imprimiendo => i < e.hechas
          ? EstadoEtiqueta.impresa
          : i == e.hechas
              ? EstadoEtiqueta.imprimiendo
              : EstadoEtiqueta.pendiente,
      FaseImpresion.error => i < e.hechas
          ? EstadoEtiqueta.impresa
          : i == e.fallaEn
              ? EstadoEtiqueta.fallo
              : EstadoEtiqueta.pendiente,
    };

class ImpresionController extends StateNotifier<EstadoImpresion> {
  ImpresionController(this._impresora) : super(const EstadoImpresion());
  final ImpresoraEtiquetas _impresora;
  List<EtiquetaBits> _lote = const [];

  /// Conectando o imprimiendo: un segundo toque no arranca otro lote.
  bool get ocupado =>
      state.fase == FaseImpresion.conectando ||
      state.fase == FaseImpresion.imprimiendo;

  /// Imprime [lote] desde la etiqueta [desde] (las anteriores ya salieron).
  Future<void> imprimir(List<EtiquetaBits> lote, {int desde = 0}) async {
    if (ocupado) return;
    _lote = lote;
    await _desde(desde);
  }

  /// Sigue el último lote desde la que falló, con las mismas etiquetas.
  Future<void> reintentar() async {
    if (ocupado) return;
    await _desde(state.fallaEn ?? 0);
  }

  /// El lote cambió tras terminar: las marcas de "impresa" ya no aplican.
  void reiniciar() {
    if (ocupado || state.fase == FaseImpresion.inactiva) return;
    state = const EstadoImpresion();
  }

  Future<void> _desde(int inicio) async {
    if (inicio >= _lote.length) {
      // Se saltó la última: no hay nada más que imprimir.
      state = EstadoImpresion(
          fase: FaseImpresion.terminada,
          hechas: _lote.length,
          total: _lote.length);
      return;
    }
    state = EstadoImpresion(
        fase: FaseImpresion.conectando, hechas: inicio, total: _lote.length);
    try {
      await _impresora.conectar();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
          fase: FaseImpresion.error,
          mensaje: _msg(e),
          fallaEn: inicio,
          fallaAlConectar: true);
      return;
    }
    for (var i = inicio; i < _lote.length; i++) {
      if (!mounted) return;
      state = state.copyWith(fase: FaseImpresion.imprimiendo, hechas: i);
      try {
        await _impresora.imprimirUna(_lote[i]);
      } catch (e) {
        if (!mounted) return;
        state = state.copyWith(
            fase: FaseImpresion.error, hechas: i, mensaje: _msg(e), fallaEn: i);
        return;
      }
    }
    if (!mounted) return;
    state = state.copyWith(fase: FaseImpresion.terminada, hechas: _lote.length);
  }

  String _msg(Object e) =>
      e is ImpresoraException ? e.mensaje : 'No se pudo imprimir: $e';
}
