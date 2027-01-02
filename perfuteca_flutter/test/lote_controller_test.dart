import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/aviso_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/lote_controller.dart';
import 'package:perfuteca/features/etiquetas/lote_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/pantalla_encendida.dart';
import 'package:perfuteca/features/etiquetas/providers/continuo_etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Imp implements ImpresoraEtiquetas {
  _Imp({this.fallarEn, this.fallarConectar = false, this.bloquearEn});
  int? fallarEn;
  bool fallarConectar;

  /// Índice que se queda imprimiendo hasta completar [bloqueo].
  int? bloquearEn;
  final bloqueo = Completer<void>();
  final impresas = <int>[];
  @override
  Future<void> conectar() async {
    if (fallarConectar) {
      fallarConectar = false;
      throw const ImpresoraException('No se encontró la impresora');
    }
  }

  @override
  Future<void> imprimirUna(EtiquetaBits e) async {
    if (e.indice == bloquearEn) await bloqueo.future;
    if (e.indice == fallarEn) {
      fallarEn = null;
      throw const ImpresoraException('Sin etiquetas');
    }
    impresas.add(e.indice);
  }

  @override
  Future<void> desconectar() async {}
  @override
  void soltar() {}
}

class _Pantalla implements PantallaEncendida {
  final cambios = <bool>[];
  @override
  Future<void> mantener(bool encendida) async => cambios.add(encendida);
}

class _Avisos implements AvisoEtiquetas {
  final tipos = <TipoAviso>[];
  @override
  Future<void> avisar(TipoAviso tipo) async => tipos.add(tipo);
}

const _yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');
const _habik = Perfume(idPerfume: '13', marca: 'Lattafa', nombre: 'Habik');
const _oud = Perfume(idPerfume: '14', marca: 'Lattafa', nombre: 'Oud');
const _ana = PedidoEtiquetas(
    idCompra: 'A', cliente: 'Ana', perfumes: [_yara, _habik], claves: ['A#2', 'A#3']);
const _luis = PedidoEtiquetas(idCompra: 'B', cliente: 'Luis', perfumes: [_oud], claves: ['B#4']);
const _dos = [_ana, _luis];
const _solo = [_ana];
const _tres = [
  PedidoEtiquetas(
      idCompra: 'C', cliente: 'Carla', perfumes: [_yara, _habik, _oud], claves: ['C#5', 'C#6', 'C#7']),
];

class _Lote {
  _Lote(this.c, this.pedidos, this.preparados, this.pantalla, this.avisos);
  final ProviderContainer c;
  final List<PedidoEtiquetas> pedidos;
  final List<Perfume> preparados;
  final _Pantalla pantalla;
  final _Avisos avisos;
  LoteEtiquetasController get ctrl => c.read(loteEtiquetasProvider(pedidos).notifier);
  EstadoLote get estado => c.read(loteEtiquetasProvider(pedidos));
  Set<String> get impresos => c.read(etiquetasImpresasProvider).value ?? const {};
}

_Lote _crear(FakeAsync async, _Imp imp, List<PedidoEtiquetas> pedidos,
    {bool continuo = true, List<String> impresos = const []}) {
  SharedPreferences.setMockInitialValues({
    'etiquetas_continuo': continuo,
    'etiquetas_impresas': impresos,
    'etiquetas_avisos': true,
  });
  final preparados = <Perfume>[];
  final pantalla = _Pantalla();
  final avisos = _Avisos();
  final c = ProviderContainer(overrides: [
    prepararBitsProvider.overrideWithValue((p) async {
      preparados.add(p);
      return const [0];
    }),
    impresoraEtiquetasProvider.overrideWithValue(imp),
    impresionControllerProvider.overrideWith((ref) => ImpresionController(imp)),
    avisoEtiquetasProvider.overrideWithValue(avisos),
    pantallaEncendidaProvider.overrideWithValue(pantalla),
  ]);
  c.read(etiquetasImpresasProvider.future);
  c.read(continuoEtiquetasProvider.future);
  c.read(avisosEtiquetasActivosProvider.future);
  async.flushMicrotasks();
  c.listen(loteEtiquetasProvider(pedidos), (_, __) {}); // como la pantalla
  return _Lote(c, pedidos, preparados, pantalla, avisos);
}

void main() {
  test('continuo: al terminar un pedido cuenta 5 s y sigue solo', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(imp.impresas, [0, 1]);
      expect(l.estado.pausa, PausaLote.cuenta);
      expect(l.estado.segundos, kSegundosContinuo);
      expect(l.avisos.tipos, [TipoAviso.pedidoListo]);

      async.elapse(const Duration(seconds: 4));
      expect(l.estado.segundos, 1);
      expect(imp.impresas, [0, 1]);

      async.elapse(const Duration(seconds: 1));
      async.flushMicrotasks();
      expect(imp.impresas, [0, 1, 0]);
      expect(l.estado.tramo, 1);
      expect(l.estado.pausa, PausaLote.ninguna);
      l.c.dispose();
    });
  });

  test('Pausar detiene la cuenta; "siguiente" sigue a mano', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.ctrl.pausar();
      async.elapse(const Duration(seconds: 10));
      expect(imp.impresas, [0, 1]);
      expect(l.estado.pausa, PausaLote.detenida);

      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(imp.impresas, [0, 1, 0]);
      l.c.dispose();
    });
  });

  test('continuo apagado: pausa como antes', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.estado.pausa, PausaLote.detenida);
      async.elapse(const Duration(seconds: 10));
      expect(imp.impresas, [0, 1]);
      l.c.dispose();
    });
  });

  test('apagar "seguir solo" durante la cuenta la detiene', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.estado.pausa, PausaLote.cuenta);
      l.c.read(continuoEtiquetasProvider.notifier).cambiar(false);
      async.flushMicrotasks();
      expect(l.estado.pausa, PausaLote.detenida);
      async.elapse(const Duration(seconds: 10));
      expect(imp.impresas, [0, 1]);
      l.c.dispose();
    });
  });

  test('"Terminar aquí" en la cuenta no imprime el siguiente', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.ctrl.terminarAqui();
      async.elapse(const Duration(seconds: 10));
      expect(imp.impresas, [0, 1]);
      expect(l.estado.tramo, 0);
      expect(l.estado.pausa, PausaLote.ninguna);
      l.c.dispose();
    });
  });

  test('salir en la cuenta no imprime el siguiente', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.c.dispose();
      async.elapse(const Duration(seconds: 10));
      expect(imp.impresas, [0, 1]);
    });
  });

  test('prepara el pedido siguiente mientras imprime el actual', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.preparados, [_yara, _habik, _oud]);
      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(l.preparados, [_yara, _habik, _oud]); // Oud ya estaba lista
      l.c.dispose();
    });
  });

  test('reintentar vuelve a preparar (toma lo editado)', () {
    fakeAsync((async) {
      final imp = _Imp(fallarEn: 1);
      final l = _crear(async, imp, _solo);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.preparados.length, 2);
      l.ctrl.reintentar();
      async.flushMicrotasks();
      expect(l.preparados.length, 4);
      expect(imp.impresas, [0, 1]);
      l.c.dispose();
    });
  });

  test('olvidarPreparadas (se editó una etiqueta) hace preparar de nuevo', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.ctrl.olvidarPreparadas();
      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(l.preparados, [_yara, _habik, _oud, _oud]);
      l.c.dispose();
    });
  });

  test('marca cada frasco que sale, aunque después falle otro', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(fallarEn: 1), _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.impresos, {'A#2'});

      l.ctrl.siSalio(); // la 2 sí salió
      async.flushMicrotasks();
      expect(l.impresos, {'A#2', 'A#3'});

      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(l.impresos, {'A#2', 'A#3', 'B#4'});
      l.c.dispose();
    });
  });

  test('al abrir con varios pedidos, solo vienen marcados los frascos que faltan', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos, impresos: ['A#2']);
      expect(l.estado.incluidas, {(0, 1), (1, 0)});
      expect(l.estado.total, 2);
      l.c.dispose();
    });
  });

  test('error al preparar: mensaje y no imprime', () {
    fakeAsync((async) {
      SharedPreferences.setMockInitialValues({});
      final imp = _Imp();
      final c = ProviderContainer(overrides: [
        prepararBitsProvider.overrideWithValue(
            (p) async => p == _habik ? throw StateError('sin fuente') : const [0]),
        impresoraEtiquetasProvider.overrideWithValue(imp),
        impresionControllerProvider.overrideWith((ref) => ImpresionController(imp)),
        avisoEtiquetasProvider.overrideWithValue(_Avisos()),
        pantallaEncendidaProvider.overrideWithValue(_Pantalla()),
      ]);
      c.listen(loteEtiquetasProvider(_solo), (_, __) {});
      c.read(loteEtiquetasProvider(_solo).notifier).imprimirTodo();
      async.flushMicrotasks();
      final e = c.read(loteEtiquetasProvider(_solo));
      expect(e.errorPreparar, contains('No se pudo preparar la etiqueta de Habik'));
      expect(e.preparando, isFalse);
      expect(imp.impresas, isEmpty);
      c.dispose();
    });
  });

  test('pantalla encendida al imprimir y en la cuenta; se apaga al pausar y al terminar', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.pantalla.cambios.first, isTrue);
      expect(l.pantalla.cambios.last, isTrue); // en la cuenta
      l.ctrl.pausar();
      expect(l.pantalla.cambios.last, isFalse);
      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(l.pantalla.cambios.last, isFalse); // terminó todo
      l.c.dispose();
    });
  });

  test('con la selección bloqueada (en pausa) no se cambia el lote', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.ctrl.alternarFila(1, 0, false);
      expect(l.estado.incluidas, {(0, 0), (0, 1), (1, 0)});
      l.c.dispose();
    });
  });

  test('copias solo con una etiqueta; total las cuenta', () {
    fakeAsync((async) {
      const una = [PedidoEtiquetas(perfumes: [_yara])];
      final imp = _Imp();
      final l = _crear(async, imp, una);
      l.ctrl.cambiarCopias(2);
      expect(l.estado.copias, 3);
      expect(l.estado.total, 3);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(imp.impresas, [0, 1, 2]);
      expect(l.impresos, isEmpty); // sin claves: no se recuerda
      l.c.dispose();
    });
  });
  test('salir a mitad del pedido guarda los frascos que ya salieron', () {
    fakeAsync((async) {
      final imp = _Imp(bloquearEn: 2);
      final l = _crear(async, imp, _tres);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(imp.impresas, [0, 1]);
      expect(l.impresos, {'C#5', 'C#6'}); // sin esperar a que termine el pedido
      expect(l.pantalla.cambios.last, isTrue);
      l.c.dispose(); // sale de la pantalla con la 3 imprimiendo
      imp.bloqueo.complete();
      async.flushMicrotasks();
      List<String>? guardadas;
      SharedPreferences.getInstance().then((p) => guardadas = p.getStringList('etiquetas_impresas'));
      async.flushMicrotasks();
      expect(guardadas, ['C#5', 'C#6']);
      expect(l.pantalla.cambios.last, isFalse);
    });
  });

  test('falla al preparar el pedido siguiente: se detiene en la pausa y avisa', () {
    fakeAsync((async) {
      SharedPreferences.setMockInitialValues({'etiquetas_avisos': true});
      final imp = _Imp();
      final avisos = _Avisos();
      var fallosOud = 2; // el adelanto y el intento tras la cuenta
      final c = ProviderContainer(overrides: [
        prepararBitsProvider.overrideWithValue((p) async {
          if (p == _oud && fallosOud > 0) {
            fallosOud--;
            throw StateError('sin fuente');
          }
          return const [0];
        }),
        impresoraEtiquetasProvider.overrideWithValue(imp),
        impresionControllerProvider.overrideWith((ref) => ImpresionController(imp)),
        avisoEtiquetasProvider.overrideWithValue(avisos),
        pantallaEncendidaProvider.overrideWithValue(_Pantalla()),
      ]);
      c.read(etiquetasImpresasProvider.future);
      c.read(continuoEtiquetasProvider.future);
      c.read(avisosEtiquetasActivosProvider.future);
      async.flushMicrotasks();
      c.listen(loteEtiquetasProvider(_dos), (_, __) {});
      final ctrl = c.read(loteEtiquetasProvider(_dos).notifier);
      ctrl.imprimirTodo();
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: kSegundosContinuo));
      async.flushMicrotasks();
      final e = c.read(loteEtiquetasProvider(_dos));
      expect(e.tramo, 0);
      expect(e.pausa, PausaLote.detenida);
      expect(e.errorPreparar, contains('Oud'));
      expect(avisos.tipos, [TipoAviso.pedidoListo, TipoAviso.fallo]);
      expect(imp.impresas, [0, 1]);

      ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(imp.impresas, [0, 1, 0]);
      expect(c.read(loteEtiquetasProvider(_dos)).tramo, 1);
      c.dispose();
    });
  });

  test('"sí salió" fuera de un error no marca ni imprime', () {
    fakeAsync((async) {
      final imp = _Imp();
      final l = _crear(async, imp, _solo);
      l.ctrl.siSalio();
      async.flushMicrotasks();
      expect(imp.impresas, isEmpty);
      expect(l.impresos, isEmpty);
      l.c.dispose();
    });
  });

  test('guardar un ajuste de etiqueta hace preparar de nuevo el pedido siguiente', () {
    fakeAsync((async) {
      final l = _crear(async, _Imp(), _dos, continuo: false);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      l.c.read(ajustesEtiquetasVersionProvider.notifier).state++;
      l.ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(l.preparados, [_yara, _habik, _oud, _oud]);
      l.c.dispose();
    });
  });

  test('un error al conectar no marca nada (ni con "sí salió")', () {
    fakeAsync((async) {
      final imp = _Imp(fallarConectar: true);
      final l = _crear(async, imp, _solo);
      l.ctrl.imprimirTodo();
      async.flushMicrotasks();
      expect(l.c.read(impresionControllerProvider).fallaAlConectar, isTrue);
      expect(l.impresos, isEmpty);
      l.ctrl.siSalio();
      async.flushMicrotasks();
      expect(imp.impresas, isEmpty);
      expect(l.impresos, isEmpty);
      l.c.dispose();
    });
  });
  test('falla al preparar al reintentar: no vuelve atrás y sigue ofreciendo reintentar', () {
    fakeAsync((async) {
      SharedPreferences.setMockInitialValues({'etiquetas_continuo': false});
      const lote = [_luis, _ana]; // falla la 2 del segundo pedido
      final imp = _Imp(fallarEn: 1);
      var fallarHabik = false;
      final c = ProviderContainer(overrides: [
        prepararBitsProvider.overrideWithValue(
            (p) async => fallarHabik && p == _habik ? throw StateError('sin fuente') : const [0]),
        impresoraEtiquetasProvider.overrideWithValue(imp),
        impresionControllerProvider.overrideWith((ref) => ImpresionController(imp)),
        avisoEtiquetasProvider.overrideWithValue(_Avisos()),
        pantallaEncendidaProvider.overrideWithValue(_Pantalla()),
      ]);
      c.read(continuoEtiquetasProvider.future);
      async.flushMicrotasks();
      c.listen(loteEtiquetasProvider(lote), (_, __) {});
      final ctrl = c.read(loteEtiquetasProvider(lote).notifier);
      ctrl.imprimirTodo();
      async.flushMicrotasks();
      ctrl.siguientePedido();
      async.flushMicrotasks();
      expect(c.read(impresionControllerProvider).fallaEn, 1);

      fallarHabik = true;
      ctrl.reintentar();
      async.flushMicrotasks();
      final e = c.read(loteEtiquetasProvider(lote));
      expect(e.tramo, 1);
      expect(e.pausa, PausaLote.ninguna);
      expect(e.errorPreparar, contains('Habik'));
      final i = c.read(impresionControllerProvider);
      expect(i.fase, FaseImpresion.error);
      expect(i.fallaEn, 1);
      c.dispose();
    });
  });
}
