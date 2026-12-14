import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/antiguedad_venta.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/venta.dart';

String _haceDias(int n) => DateTime.now()
    .subtract(Duration(days: n))
    .toIso8601String()
    .substring(0, 10);

void main() {
  test('agrupa, excluye removidos, ordena reciente primero y marca vencidas',
      () async {
    final ventas = [
      VentaResponse(idCompra: 'V1', fecha: _haceDias(2), filaSheet: 2),
      VentaResponse(idCompra: 'V1', fecha: _haceDias(2), filaSheet: 3),
      VentaResponse(
          idCompra: 'V2',
          fecha: _haceDias(diasAgradecimientoVencido + 1),
          filaSheet: 4),
      VentaResponse(idCompra: 'V3', fecha: _haceDias(0), filaSheet: 5),
    ];
    final container = ProviderContainer(overrides: [
      porAgradecerProvider.overrideWith((ref) async => ventas),
    ]);
    addTearDown(container.dispose);

    // Escuchar mantiene vivo el provider mientras carga.
    container.listen(agradecerOrdenesProvider, (_, __) {});
    await container.read(porAgradecerProvider.future);

    var datos = container.read(agradecerOrdenesProvider).requireValue;
    expect(datos.ordenes.map((o) => o.idCompra), ['V3', 'V1', 'V2']);
    expect(datos.ordenes[1].filas, [2, 3]);
    expect(datos.vencidas.map((o) => o.idCompra), ['V2']);

    container.read(agradecimientoRemovidosProvider.notifier).state = {'V2'};
    datos = container.read(agradecerOrdenesProvider).requireValue;
    expect(datos.ordenes.map((o) => o.idCompra), ['V3', 'V1']);
    expect(datos.vencidas, isEmpty);
  });

  test('separa por tipo de envío con datos Shalom', () async {
    final ventas = [
      VentaResponse(
          idCompra: 'M1',
          fecha: _haceDias(1),
          filaSheet: 2,
          tipoEnvio: 'Motorizado'),
      VentaResponse(
          idCompra: 'S1',
          fecha: _haceDias(2),
          filaSheet: 3,
          tipoEnvio: 'Shalom',
          shalomOrden: '123',
          shalomCodigo: 'AB1'),
    ];
    final container = ProviderContainer(overrides: [
      porAgradecerProvider.overrideWith((ref) async => ventas),
    ]);
    addTearDown(container.dispose);
    container.listen(agradecerOrdenesProvider, (_, __) {});
    await container.read(porAgradecerProvider.future);

    final porEnvio =
        container.read(agradecerOrdenesProvider).requireValue.porEnvio;
    expect(porEnvio.de(GrupoEnvio.motorizado).map((o) => o.idCompra), ['M1']);
    final shalom = porEnvio.de(GrupoEnvio.shalom);
    expect(shalom.map((o) => o.idCompra), ['S1']);
    expect(shalom.first.shalomOrden, '123');
    expect(shalom.first.shalomCodigo, 'AB1');
    expect(porEnvio.grupos, [GrupoEnvio.motorizado, GrupoEnvio.shalom]);
  });
}
