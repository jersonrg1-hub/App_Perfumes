import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';

void main() {
  group('validarOrdenShalom', () {
    test('vacío', () => expect(validarOrdenShalom(''), 'Falta el Nro. de orden'));
    test('8 dígitos', () =>
        expect(validarOrdenShalom('10739594'), 'El Nro. de orden son 9 números'));
    test('10 dígitos', () =>
        expect(validarOrdenShalom('1073959450'), 'El Nro. de orden son 9 números'));
    test('9 dígitos con espacios', () => expect(validarOrdenShalom(' 107395945 '), isNull));
  });

  group('claveDelMes', () {
    test('enero', () => expect(claveDelMes(1), '0102'));
    test('junio', () => expect(claveDelMes(6), '0612'));
    test('diciembre', () => expect(claveDelMes(12), '1224'));
  });

  group('claveSugerida', () {
    final hoy = DateTime(2026, 12, 14, 18, 30);
    test('sin dato → 0240', () => expect(claveSugerida(hoy: hoy), '0240'));
    test('hoy mismo → la de hoy', () => expect(
        claveSugerida(hoy: hoy, ultimaClave: '1224', ultimaFecha: DateTime(2026, 12, 14, 8)),
        '1224'));
    test('ayer 0240 → la del mes', () => expect(
        claveSugerida(hoy: hoy, ultimaClave: '0240', ultimaFecha: DateTime(2026, 12, 13, 23)),
        '1224'));
    test('ayer la del mes → 0240', () => expect(
        claveSugerida(hoy: hoy, ultimaClave: '1224', ultimaFecha: DateTime(2026, 12, 13)),
        '0240'));
    test('hace 2 días → 0240', () => expect(
        claveSugerida(hoy: hoy, ultimaClave: '0240', ultimaFecha: DateTime(2026, 12, 12)),
        '0240'));
    test('cambio de mes: 30-nov 0240 → 1-dic usa diciembre', () => expect(
        claveSugerida(
            hoy: DateTime(2026, 12, 1), ultimaClave: '0240', ultimaFecha: DateTime(2026, 11, 30)),
        '1224'));
    test('fecha futura (reloj cambiado) → 0240', () => expect(
        claveSugerida(hoy: hoy, ultimaClave: '1224', ultimaFecha: DateTime(2026, 12, 20)),
        '0240'));
  });

  group('agenciaDeZona', () {
    test('primera línea no vacía de la cabecera', () => expect(
        agenciaDeZona('\nCAÑETE - SAN VICENTE DE CANET\nTERRESTRE'),
        'CAÑETE - SAN VICENTE DE CANET'));
    test('sin cabecera quita "DESTINO:"', () =>
        expect(agenciaDeZona('DESTINO: JR. INVENTADO 9,\nSAN VICENTE'), 'JR. INVENTADO 9,'));
    test('vacía', () => expect(agenciaDeZona(''), ''));
    test('recorta a 40', () => expect(agenciaDeZona('A' * 60).length, 40));
  });

  group('TandaShalom', () {
    test('una sola foto no es tanda', () => expect(TandaShalom.desde(['a']), isNull));
    test('desde varias', () {
      final t = TandaShalom.desde(['a', 'b', 'c'])!;
      // Los Set no se comparan por contenido dentro de un record: por separado.
      expect((t.actual, t.numero, t.total), ('a', 1, 3));
      expect(t.guardadas, isEmpty);
    });
    test('siguiente acumula guardadas', () {
      final t = TandaShalom.desde(['a', 'b', 'c'])!
          .siguiente(guardada: 'V1')!
          .siguiente()!;
      expect((t.actual, t.numero, t.total), ('c', 3, 3));
      expect(t.guardadas, {'V1'});
    });
    test('última → null', () {
      final t = TandaShalom.desde(['a', 'b'])!.siguiente()!;
      expect(t.siguiente(guardada: 'V2'), isNull);
    });
  });
}
