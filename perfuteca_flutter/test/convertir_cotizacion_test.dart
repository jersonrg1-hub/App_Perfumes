import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/cotizaciones/providers/convertir_cotizacion_provider.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('BorradorVentaStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('guardar → cargar devuelve los mismos datos; borrar lo elimina', () async {
      const b = BorradorVenta(
        comprador: 'Ana', direccion: 'Jr. X 1', distrito: 'Lima',
        celularNuevo: '987654321', tipoEnvio: 'Shalom', metodoPago: 'Plin',
      );
      await BorradorVentaStore.guardar('C1', b);
      final r = await BorradorVentaStore.cargar('C1');
      expect(r!.toJson(), b.toJson());
      expect(await BorradorVentaStore.cargar('C2'), isNull);

      await BorradorVentaStore.borrar('C1');
      expect(await BorradorVentaStore.cargar('C1'), isNull);
    });

    test('borrador corrupto o de versión vieja → null, no lanza', () async {
      SharedPreferences.setMockInitialValues({
        'borrador_venta_C1': '{no es json',
        'borrador_venta_C2': '{"comprador": 5}',
      });
      expect(await BorradorVentaStore.cargar('C1'), isNull);
      expect(await BorradorVentaStore.cargar('C2'), isNull);
    });

    test('lee la clave usada por versiones anteriores de la app', () async {
      SharedPreferences.setMockInitialValues({
        'borrador_venta_C9': '{"comprador":"Luis","tipoEnvio":"Motorizado"}',
      });
      final r = await BorradorVentaStore.cargar('C9');
      expect(r!.comprador, 'Luis');
      expect(r.tipoEnvio, 'Motorizado');
      expect(r.metodoPago, '');
    });
  });

  test('mensajePedidoComunidad conserva el formato', () {
    const p = Perfume(idPerfume: 'P1', marca: 'Dior', nombre: 'Sauvage');
    final texto = mensajePedidoComunidad(
      idVenta: 'V10', comprador: 'Ana', celular: '987654321',
      tipoEnvio: 'Shalom', direccion: 'Jr. X 1', distrito: '',
      metodoPago: 'Yape', total: 35,
      cesta: const [ItemCesta(perfume: p, ml: 5, precio: 35, metodo: 'Yape')],
    );
    expect(texto,
        '📦 *Perfuteca — Pedido V10*\n────────────────────\n'
        '👤 *Cliente:* Ana\n📱 *Celular:* 987654321\n'
        '🚚 *Envío:* Shalom\n📍 *Dirección:* Jr. X 1\n────────────────────\n'
        '🌸 *Perfumes:*\n  *1.* *Dior — Sauvage* 5ml — S/ 35.00\n────────────────────\n'
        '💰 *Total: S/ 35.00*\n'
        '💳 *Pago:* Yape');
  });
}
