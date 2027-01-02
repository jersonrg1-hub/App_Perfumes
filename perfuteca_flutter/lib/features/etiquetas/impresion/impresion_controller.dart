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
  });
  final FaseImpresion fase;
  final int hechas;
  final int total;
  final String? mensaje;

  /// Índice (0-based) de la etiqueta que falló; "Reintentar desde la N+1".
  final int? fallaEn;

  EstadoImpresion copyWith({
    FaseImpresion? fase,
    int? hechas,
    int? total,
    String? mensaje,
    int? fallaEn,
  }) =>
      EstadoImpresion(
        fase: fase ?? this.fase,
        hechas: hechas ?? this.hechas,
        total: total ?? this.total,
        mensaje: mensaje,
        fallaEn: fallaEn,
      );
}

class ImpresionController extends StateNotifier<EstadoImpresion> {
  ImpresionController(this._impresora) : super(const EstadoImpresion());
  final ImpresoraEtiquetas _impresora;
  List<EtiquetaBits> _lote = const [];

  /// Conectando o imprimiendo: un segundo toque no arranca otro lote.
  bool get ocupado =>
      state.fase == FaseImpresion.conectando || state.fase == FaseImpresion.imprimiendo;

  Future<void> imprimir(List<EtiquetaBits> lote) async {
    if (ocupado) return;
    _lote = lote;
    await _desde(0);
  }

  Future<void> reintentar() async {
    if (ocupado) return;
    await _desde(state.fallaEn ?? 0);
  }

  Future<void> _desde(int inicio) async {
    state = EstadoImpresion(
        fase: FaseImpresion.conectando, hechas: inicio, total: _lote.length);
    try {
      await _impresora.conectar();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(fase: FaseImpresion.error, mensaje: _msg(e), fallaEn: inicio);
      return;
    }
    for (var i = inicio; i < _lote.length; i++) {
      if (!mounted) return;
      state = state.copyWith(fase: FaseImpresion.imprimiendo, hechas: i);
      try {
        await _impresora.imprimirUna(_lote[i]);
      } catch (e) {
        if (!mounted) return;
        state = state.copyWith(fase: FaseImpresion.error, hechas: i, mensaje: _msg(e), fallaEn: i);
        return;
      }
    }
    if (!mounted) return;
    state = state.copyWith(fase: FaseImpresion.terminada, hechas: _lote.length);
  }

  String _msg(Object e) =>
      e is ImpresoraException ? e.mensaje : 'No se pudo imprimir: $e';
}
