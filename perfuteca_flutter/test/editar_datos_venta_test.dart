import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:perfuteca/repositories/ventas_repository.dart';

OrdenAgrupada _orden() => OrdenAgrupada(
      idCompra: 'V001',
      items: [
        const VentaResponse(
            idCompra: 'V001', filaSheet: 10, comprador: 'Ana Perez', direccion: 'Av Sol 1'),
        const VentaResponse(
            idCompra: 'V001', filaSheet: 11, comprador: 'Ana Perez', direccion: 'Av Sol 1'),
      ],
    );

class _FakeRepo implements VentasRepository {
  final llamadas = <Map<String, Object?>>[];
  bool falla = false;

  @override
  Future<void> editarDatosVenta({
    required String idVenta,
    required List<int> filasSheet,
    String? comprador,
    String? direccion,
  }) async {
    if (falla) throw Exception('caido');
    llamadas.add({
      'id': idVenta,
      'filas': filasSheet,
      'comprador': comprador,
      'direccion': direccion,
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('cambiosEdicionVenta', () {
    test('sin cambios (ignora espacios y mayúsculas) → null', () {
      expect(
        cambiosEdicionVenta(
            orden: _orden(), comprador: '  ana perez ', direccion: 'AV SOL 1'),
        isNull,
      );
    });

    test('solo envía el campo que cambió', () {
      final c = cambiosEdicionVenta(
          orden: _orden(), comprador: 'Ana Perez', direccion: ' Jr Luna 5 ');
      expect(c!.comprador, isNull);
      expect(c.direccion, 'Jr Luna 5');
    });

    test('campo vacío no se envía', () {
      final c = cambiosEdicionVenta(
          orden: _orden(), comprador: 'Ana María', direccion: '   ');
      expect(c!.comprador, 'Ana María');
      expect(c.direccion, isNull);
    });
  });

  group('EdicionVentaNotifier', () {
    late _FakeRepo repo;

    ProviderContainer crear() {
      repo = _FakeRepo();
      final c = ProviderContainer(overrides: [
        ventasRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('sin cambios no llama al API', () async {
      final c = crear();
      final ok = await c.read(edicionVentaProvider.notifier).guardar(
          orden: _orden(), comprador: 'Ana Perez', direccion: 'Av Sol 1');
      expect(ok, isTrue);
      expect(repo.llamadas, isEmpty);
    });

    test('envía id, todas las filas y solo lo cambiado', () async {
      final c = crear();
      final ok = await c.read(edicionVentaProvider.notifier).guardar(
          orden: _orden(), comprador: 'Ana María', direccion: 'Av Sol 1');
      expect(ok, isTrue);
      expect(repo.llamadas.single, {
        'id': 'V001',
        'filas': [10, 11],
        'comprador': 'Ana María',
        'direccion': null,
      });
    });

    test('error del API → false', () async {
      final c = crear();
      repo.falla = true;
      final ok = await c.read(edicionVentaProvider.notifier).guardar(
          orden: _orden(), comprador: 'Otra', direccion: 'Otra dir');
      expect(ok, isFalse);
    });
  });
}
