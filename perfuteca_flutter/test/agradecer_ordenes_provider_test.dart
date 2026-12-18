import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/agradecer_cuando.dart';
import 'package:perfuteca/core/utils/antiguedad_venta.dart';
import 'package:perfuteca/features/ventas/providers/agradecer_shalom_provider.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _haceDias(int n) => DateTime.now()
    .subtract(Duration(days: n))
    .toIso8601String()
    .substring(0, 10);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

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

  test('espera por orden y badge cuenta solo las de hoy', () async {
    const ventas = [
      // Entregado al motorizado el jueves 17 → se agradece desde el 18.
      VentaResponse(
          idCompra: 'M1',
          fecha: '2026-12-16',
          fechaEntregado: '2026-12-17',
          filaSheet: 2,
          tipoEnvio: 'Motorizado'),
      // Entregado el martes 15 → listo el 17.
      VentaResponse(
          idCompra: 'M2',
          fecha: '2026-12-14',
          fechaEntregado: '2026-12-15',
          filaSheet: 3,
          tipoEnvio: 'Motorizado'),
      VentaResponse(
          idCompra: 'S1',
          fecha: '2026-12-15',
          filaSheet: 4,
          tipoEnvio: 'Shalom',
          shalomOrden: '100000001'),
    ];
    final container = ProviderContainer(overrides: [
      porAgradecerProvider.overrideWith((ref) async => ventas),
      relojProvider.overrideWithValue(() => DateTime(2026, 12, 17, 18)),
    ]);
    addTearDown(container.dispose);
    container.listen(agradecerOrdenesProvider, (_, __) {});
    await container.read(porAgradecerProvider.future);
    await container.read(revisionShalomProvider.future);

    var espera = container.read(agradecerOrdenesProvider).requireValue.espera;
    expect(espera['M1']!.tipo, EsperaAgradecer.desde);
    expect(espera['M1']!.desde, DateTime(2026, 12, 18));
    expect(espera['M2']!.tipo, EsperaAgradecer.listo);
    expect(espera['S1']!.tipo, EsperaAgradecer.sinRevisar);
    expect(container.read(agradecerHoyConteoProvider), 1);

    await container.read(revisionShalomProvider.notifier).aplicar(
      const ResultadoRevisionShalom(recogidas: {'100000001'}),
      vigentes: {'100000001'},
    );
    espera = container.read(agradecerOrdenesProvider).requireValue.espera;
    expect(espera['S1']!.tipo, EsperaAgradecer.listo);
    expect(container.read(agradecerHoyConteoProvider), 2);
  });

  test('vencidas y antigüedad cuentan desde que el cliente lo recibió',
      () async {
    const ventas = [
      // Vendida hace mucho, recogida ayer en Shalom: no está vencida.
      VentaResponse(
          idCompra: 'S1',
          fecha: '2026-11-20',
          filaSheet: 2,
          tipoEnvio: 'Shalom',
          shalomOrden: '100000001'),
      // Entregada al motorizado hace 16 días: vencida.
      VentaResponse(
          idCompra: 'M1',
          fecha: '2026-11-30',
          fechaEntregado: '2026-12-01',
          filaSheet: 3,
          tipoEnvio: 'Motorizado'),
      // Vendida hace 20 días pero entregada al motorizado hoy: no vencida.
      VentaResponse(
          idCompra: 'M2',
          fecha: '2026-11-27',
          fechaEntregado: '2026-12-17',
          filaSheet: 4,
          tipoEnvio: 'Motorizado'),
    ];
    final container = ProviderContainer(overrides: [
      porAgradecerProvider.overrideWith((ref) async => ventas),
      relojProvider.overrideWithValue(() => DateTime(2026, 12, 17, 18)),
    ]);
    addTearDown(container.dispose);
    container.listen(agradecerOrdenesProvider, (_, __) {});
    await container.read(porAgradecerProvider.future);
    await container.read(revisionShalomProvider.future);
    await container.read(revisionShalomProvider.notifier).aplicar(
      const ResultadoRevisionShalom(recogidas: {'100000001'}),
      vigentes: {'100000001'},
      ahora: DateTime(2026, 12, 16, 9),
    );

    final datos = container.read(agradecerOrdenesProvider).requireValue;
    expect(datos.vencidas.map((o) => o.idCompra), ['M1']);
    expect(datos.antiguedad['S1']!.dias, 1);
    expect(datos.antiguedad['S1']!.desde, DesdeCuando.recogio);
    expect(datos.antiguedad['M1']!.dias, 16);
    expect(datos.antiguedad['M2']!.dias, 0);
  });

  test('vencidas no incluye Shalom que el cliente aún no recoge', () async {
    const ventas = [
      // Vendida hace casi un mes y sigue en camino: no se puede omitir en
      // lote, todavía toca agradecerla cuando la recoja.
      VentaResponse(
          idCompra: 'S1',
          fecha: '2026-11-20',
          filaSheet: 2,
          tipoEnvio: 'Shalom',
          shalomOrden: '100000001'),
      // Sin revisar y sin N° de orden: tampoco.
      VentaResponse(
          idCompra: 'S2',
          fecha: '2026-11-21',
          filaSheet: 3,
          tipoEnvio: 'Shalom',
          shalomOrden: '100000002'),
      VentaResponse(
          idCompra: 'S3',
          fecha: '2026-11-22',
          filaSheet: 4,
          tipoEnvio: 'Shalom'),
    ];
    final container = ProviderContainer(overrides: [
      porAgradecerProvider.overrideWith((ref) async => ventas),
      relojProvider.overrideWithValue(() => DateTime(2026, 12, 17, 18)),
    ]);
    addTearDown(container.dispose);
    container.listen(agradecerOrdenesProvider, (_, __) {});
    await container.read(porAgradecerProvider.future);
    await container.read(revisionShalomProvider.future);
    await container.read(revisionShalomProvider.notifier).aplicar(
      const ResultadoRevisionShalom(enCamino: {'100000001'}),
      vigentes: {'100000001', '100000002'},
    );

    final datos = container.read(agradecerOrdenesProvider).requireValue;
    expect(datos.vencidas, isEmpty);
  });

  group('agradecerVistaProvider', () {
    Future<ProviderContainer> contenedor(List<VentaResponse> ventas,
        {GrupoEnvio? elegido}) async {
      final container = ProviderContainer(overrides: [
        porAgradecerProvider.overrideWith((ref) async => ventas),
        relojProvider.overrideWithValue(() => DateTime(2026, 12, 17, 18)),
      ]);
      addTearDown(container.dispose);
      container.listen(agradecerVistaProvider, (_, __) {});
      await container.read(porAgradecerProvider.future);
      await container.read(revisionShalomProvider.future);
      if (elegido != null) {
        container.read(grupoAgradecerElegidoProvider.notifier).state = elegido;
      }
      return container;
    }

    VentaResponse moto(String id, String entregado, int fila) => VentaResponse(
        idCompra: id,
        fecha: entregado,
        fechaEntregado: entregado,
        filaSheet: fila,
        tipoEnvio: 'Motorizado');

    test('Para hoy: primero las más cerca de vencer, las vencidas al final',
        () async {
      final c = await contenedor([
        moto('M1', '2026-12-15', 2), // 2 días
        moto('M2', '2026-12-01', 3), // 16 días: vencida
        moto('M3', '2026-12-08', 4), // 9 días
        moto('M4', '2026-12-17', 5), // hoy: más adelante (desde mañana)
      ]);
      final v = c.read(agradecerVistaProvider).requireValue;
      expect(v.grupo, GrupoEnvio.motorizado);
      expect(v.paraHoy.map((o) => o.idCompra), ['M3', 'M1', 'M2']);
      expect(v.masAdelante.map((o) => o.idCompra), ['M4']);
      expect(v.vencidas.map((o) => o.idCompra), ['M2']);
      expect(v.conteoHoy[GrupoEnvio.motorizado], 3);
      expect(v.conteoHoy[GrupoEnvio.shalom], 0);
    });

    test('sin elección: primer grupo con algo para hoy', () async {
      final c = await contenedor([
        moto('M4', '2026-12-17', 2), // desde mañana
        const VentaResponse(
            idCompra: 'X1', fecha: '2026-12-16', filaSheet: 3),
      ]);
      final v = c.read(agradecerVistaProvider).requireValue;
      expect(v.grupo, GrupoEnvio.otros);
      expect(v.paraHoy.map((o) => o.idCompra), ['X1']);
    });

    test('Shalom: por revisar solo las que tienen orden y no se recogieron',
        () async {
      final c = await contenedor([
        const VentaResponse(
            idCompra: 'S1',
            fecha: '2026-12-15',
            filaSheet: 2,
            tipoEnvio: 'Shalom',
            shalomOrden: '100000001',
            shalomCodigo: 'CD7K'),
        const VentaResponse(
            idCompra: 'S2',
            fecha: '2026-12-15',
            filaSheet: 3,
            tipoEnvio: 'Shalom'),
      ], elegido: GrupoEnvio.shalom);
      final v = c.read(agradecerVistaProvider).requireValue;
      expect(v.grupo, GrupoEnvio.shalom);
      expect(v.porRevisar, {'100000001': 'CD7K'});
      expect(v.paraHoy, isEmpty);
      expect(v.masAdelante.map((o) => o.idCompra), ['S1', 'S2']);
    });

    test('sin órdenes: vacia', () async {
      final c = await contenedor(const []);
      expect(c.read(agradecerVistaProvider).requireValue.vacia, isTrue);
    });
  });
}
