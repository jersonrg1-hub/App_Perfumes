import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/venta.dart';

class _FakeEstadoVenta extends EstadoVentaNotifier {
  _FakeEstadoVenta(this.resultado, {this.warning});
  final bool resultado;
  final String? warning;
  final llamadas = <(String, String, List<int>)>[];

  @override
  Future<ResultadoCambioEstado> actualizar({
    required String idVenta,
    required String nuevoEstado,
    required List<int> filasSheet,
  }) async {
    llamadas.add((idVenta, nuevoEstado, filasSheet));
    return (ok: resultado, warning: resultado ? warning : null);
  }
}

OrdenAgrupada _orden(String id) => OrdenAgrupada(
      idCompra: id,
      items: [VentaResponse(idCompra: id, filaSheet: 10)],
    );

void main() {
  late _FakeEstadoVenta fake;

  ProviderContainer crear({bool ok = true, String? warning}) {
    fake = _FakeEstadoVenta(ok, warning: warning);
    final c = ProviderContainer(overrides: [
      estadoVentaProvider.overrideWith(() => fake),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('programar oculta la orden sin llamar al API', () {
    final c = crear();
    final n = c.read(cambioEstadoDiferidoProvider.notifier);

    expect(n.programar(_orden('A1'), 'Entregado'), isTrue);

    expect(c.read(pendientesRemovidosProvider), {'A1'});
    expect(n.enEspera, {'A1'});
    expect(fake.llamadas, isEmpty);
  });

  test('doble programar de la misma orden se ignora', () {
    final c = crear();
    final n = c.read(cambioEstadoDiferidoProvider.notifier);

    n.programar(_orden('A1'), 'Entregado');
    expect(n.programar(_orden('A1'), 'Anulado'), isFalse);
  });

  test('deshacer restaura la orden y nunca llama al API', () async {
    final c = crear();
    final n = c.read(cambioEstadoDiferidoProvider.notifier);

    n.programar(_orden('A1'), 'Anulado');
    n.deshacer('A1');
    await n.confirmar('A1'); // snackbar tardío: no debe hacer nada

    expect(c.read(pendientesRemovidosProvider), isEmpty);
    expect(n.enEspera, isEmpty);
    expect(fake.llamadas, isEmpty);
  });

  test('confirmar envía el estado y las filas, la orden sigue oculta', () async {
    final c = crear();
    final n = c.read(cambioEstadoDiferidoProvider.notifier);

    n.programar(_orden('A1'), 'Entregado');
    final r = await n.confirmar('A1');

    expect(r.ok, isTrue);
    expect(r.warning, isNull);
    expect(fake.llamadas, hasLength(1));
    final (id, estado, filas) = fake.llamadas.single;
    expect((id, estado), ('A1', 'Entregado'));
    expect(filas, [10]);
    expect(n.enEspera, isEmpty);
    expect(c.read(pendientesRemovidosProvider), {'A1'});
  });

  test('confirmar fallido vuelve a mostrar la orden', () async {
    final c = crear(ok: false);
    final n = c.read(cambioEstadoDiferidoProvider.notifier);

    n.programar(_orden('A1'), 'Entregado');
    final r = await n.confirmar('A1');

    expect(r.ok, isFalse);
    expect(c.read(pendientesRemovidosProvider), isEmpty);
    expect(n.enEspera, isEmpty);
  });

  test('confirmar propaga el warning del backend (anulada sin restock)', () async {
    final c = crear(warning: 'no se pudo reponer el stock');
    final n = c.read(cambioEstadoDiferidoProvider.notifier);

    n.programar(_orden('A1'), 'Anulado');
    final r = await n.confirmar('A1');

    expect(r.ok, isTrue);
    expect(r.warning, 'no se pudo reponer el stock');
    expect(c.read(pendientesRemovidosProvider), {'A1'});
  });
}
