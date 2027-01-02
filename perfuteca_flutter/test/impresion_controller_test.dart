import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';

class ImpresoraFalsa implements ImpresoraEtiquetas {
  ImpresoraFalsa({this.fallaEn});
  int? fallaEn; // índice global que falla una vez
  final impresas = <int>[];
  int conexiones = 0;

  @override
  Future<void> conectar() async => conexiones++;
  @override
  Future<void> imprimirUna(EtiquetaBits e) async {
    if (e.indice == fallaEn) {
      fallaEn = null;
      throw const ImpresoraException('Sin etiquetas');
    }
    impresas.add(e.indice);
  }

  @override
  Future<void> desconectar() async {}
  @override
  void soltar() {}
}

List<EtiquetaBits> lote(int n) =>
    [for (var i = 0; i < n; i++) EtiquetaBits(indice: i, bits: const [], ancho: 0, alto: 0)];

void main() {
  group('lotes', _lotes);

  test('imprime todas y termina', () async {
    final imp = ImpresoraFalsa();
    final c = ImpresionController(imp);
    await c.imprimir(lote(3));
    expect(imp.impresas, [0, 1, 2]);
    expect(c.state.fase, FaseImpresion.terminada);
    expect(c.state.hechas, 3);
  });

  test('si falla la 3, se detiene y reintentar sigue desde la 3', () async {
    final imp = ImpresoraFalsa(fallaEn: 2);
    final c = ImpresionController(imp);
    await c.imprimir(lote(5));
    expect(c.state.fase, FaseImpresion.error);
    expect(c.state.fallaEn, 2);
    expect(c.state.mensaje, 'Sin etiquetas');
    expect(imp.impresas, [0, 1]);

    await c.reintentar();
    expect(imp.impresas, [0, 1, 2, 3, 4]);
    expect(c.state.fase, FaseImpresion.terminada);
  });

  test('error al conectar → fase error sin imprimir nada', () async {
    final c = ImpresionController(_NoConecta());
    await c.imprimir(lote(2));
    expect(c.state.fase, FaseImpresion.error);
    expect(c.state.fallaEn, 0);
  });

  test('un segundo imprimir/reintentar mientras imprime no arranca otro lote', () async {
    final imp = _ConectaLento();
    final c = ImpresionController(imp);
    final primero = c.imprimir(lote(2));
    expect(c.state.fase, FaseImpresion.conectando);

    await c.imprimir(lote(2)); // doble toque
    await c.reintentar();
    imp.listo.complete();
    await primero;

    expect(imp.conexiones, 1);
    expect(imp.impresas, [0, 1]);
    expect(c.state.fase, FaseImpresion.terminada);
  });
}

void _lotes() {
  test('imprimir desde la 3 no repite las anteriores', () async {
    final imp = ImpresoraFalsa();
    final c = ImpresionController(imp);
    await c.imprimir(lote(4), desde: 2);
    expect(imp.impresas, [2, 3]);
    expect(c.state.fase, FaseImpresion.terminada);
  });

  test('saltar la última que falló termina sin volver a conectar', () async {
    final imp = ImpresoraFalsa();
    final c = ImpresionController(imp);
    await c.imprimir(lote(2), desde: 2);
    expect(imp.conexiones, 0);
    expect(c.state.fase, FaseImpresion.terminada);
    expect(estadoEtiqueta(c.state, 1), EstadoEtiqueta.impresa);
  });

  test('fallaAlConectar distingue el error de conexión del de una etiqueta', () async {
    final c1 = ImpresionController(_NoConecta());
    await c1.imprimir(lote(2));
    expect(c1.state.fallaAlConectar, isTrue);

    final c2 = ImpresionController(ImpresoraFalsa(fallaEn: 1));
    await c2.imprimir(lote(2));
    expect(c2.state.fallaAlConectar, isFalse);
  });

  test('estadoEtiqueta marca impresas, la que falló y las pendientes', () async {
    final c = ImpresionController(ImpresoraFalsa(fallaEn: 1));
    await c.imprimir(lote(3));
    expect([for (var i = 0; i < 3; i++) estadoEtiqueta(c.state, i)],
        [EstadoEtiqueta.impresa, EstadoEtiqueta.fallo, EstadoEtiqueta.pendiente]);
  });

  test('estadoEtiqueta mientras imprime: la actual va "imprimiendo"', () {
    const e = EstadoImpresion(fase: FaseImpresion.imprimiendo, hechas: 1, total: 3);
    expect([for (var i = 0; i < 3; i++) estadoEtiqueta(e, i)],
        [EstadoEtiqueta.impresa, EstadoEtiqueta.imprimiendo, EstadoEtiqueta.pendiente]);
  });

  test('reiniciar tras terminar borra las marcas', () async {
    final c = ImpresionController(ImpresoraFalsa());
    await c.imprimir(lote(2));
    c.reiniciar();
    expect(c.state.fase, FaseImpresion.inactiva);
    expect(estadoEtiqueta(c.state, 0), EstadoEtiqueta.pendiente);
  });
}

class _ConectaLento extends ImpresoraFalsa {
  final listo = Completer<void>();
  @override
  Future<void> conectar() async {
    conexiones++;
    await listo.future;
  }
}

class _NoConecta extends ImpresoraFalsa {
  @override
  Future<void> conectar() async =>
      throw const ImpresoraException('No encontré la impresora');
}
