// Envíos de Shalom Pro: datos inventados (repo público). La forma del JSON
// es la que devuelve jsLeerShalomPro sobre la página real.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/venta.dart';

OrdenAgrupada _venta(String id, String comprador, String direccion,
        {String? shalomOrden, String celular = '900000000'}) =>
    OrdenAgrupada(idCompra: id, items: [
      VentaResponse(
        idCompra: id,
        comprador: comprador,
        direccion: direccion,
        celular: celular,
        tipoEnvio: 'Shalom',
        shalomOrden: shalomOrden,
      ),
    ]);

Map<String, String> _fila(String orden, String codigo, String nombre,
        {String destino = '', String celular = '', String estado = 'En transito'}) =>
    {
      'estado': estado,
      'orden': orden,
      'codigo': codigo,
      'nombre': nombre,
      'dni': '00000000',
      'fecha': '11-12-2026',
      'celular': celular,
      'destino': destino,
    };

void main() {
  group('enviosDeShalomPro', () {
    test('lee las filas tal cual vienen de la página', () {
      final e = enviosDeShalomPro(jsonEncode([
        _fila(' 107000001 ', 'jpww', 'Ana  Lucia',
            destino: 'Urb. Ejemplo Av. Uno / Cusco / Cusco / Santiago',
            celular: 'CEL: 911 111 111'),
      ]));
      expect(e, hasLength(1));
      expect(e.first.orden, '107000001');
      expect(e.first.codigo, 'JPWW');
      expect(e.first.nombre, 'Ana Lucia');
      expect(e.first.celular, '911111111');
      expect(e.first.destino, contains('Santiago'));
    });

    test('descarta filas sin orden de 9 dígitos o código de 4, y repetidas', () {
      final e = enviosDeShalomPro(jsonEncode([
        _fila('10700000', 'JPWW', 'Corta'),
        _fila('107000002', 'JP', 'Sin código'),
        _fila('107000003', 'NHJH', 'Buena'),
        _fila('107000003', 'NHJH', 'Repetida'),
      ]));
      expect(e.map((x) => x.nombre), ['Buena']);
    });

    test('JSON vacío, inválido o de otra forma: lista vacía', () {
      expect(enviosDeShalomPro(null), isEmpty);
      expect(enviosDeShalomPro(''), isEmpty);
      expect(enviosDeShalomPro('no es json'), isEmpty);
      expect(enviosDeShalomPro('{"a":1}'), isEmpty);
    });

    test('como comprobante: orden y código ya confirmados', () {
      const e = EnvioShalomPro(orden: '107000004', codigo: '9KJ3', nombre: 'Rosa');
      final c = e.comoComprobante;
      expect(c.ordenConfirmada, isTrue);
      expect(c.codigoConfirmado, isTrue);
      expect(avisoCodigoShalom(c.codigo, c), isNull);
    });
  });

  group('propuestasShalomPro', () {
    final pendientes = [
      _venta('V1', 'Rosa Elena Quispe Mamani', 'Tarapoto Jr Leoncio Prado'),
      _venta('V2', 'Nelly Condori Apaza', 'Tumbes Puyango'),
      _venta('V3', 'Luz Huaman Rios', 'Cañete San Vicente', shalomOrden: '107000099'),
    ];

    test('propone la venta por nombre y agencia; marca solo las probables', () {
      final p = propuestasShalomPro([
        const EnvioShalomPro(orden: '107000010', codigo: 'HCWM', nombre: 'Rosa Elena',
            destino: 'Jr Leoncio Prado / San Martin / Tarapoto'),
        const EnvioShalomPro(orden: '107000011', codigo: 'CT7T', nombre: 'Pedro Jose',
            destino: 'Av Lima / Arequipa'),
      ], pendientes: pendientes, ordenesGuardadas: const {});
      expect(p.first.envio.orden, '107000010');
      expect(p.first.venta?.idCompra, 'V1');
      expect(p.first.probable, isTrue);
      expect(p.last.venta, isNull);
      expect(p.last.probable, isFalse);
    });

    test('no propone envíos ya guardados (en Pendientes o recordados)', () {
      final p = propuestasShalomPro([
        const EnvioShalomPro(orden: '107000099', codigo: 'NHJH', nombre: 'Luz'),
        const EnvioShalomPro(orden: '107000098', codigo: '9KJ3', nombre: 'Otra'),
        const EnvioShalomPro(orden: '107000012', codigo: '799T', nombre: 'Nelly',
            destino: 'Tumbes Puyango'),
      ], pendientes: pendientes, ordenesGuardadas: const {'107000098'});
      expect(p.map((x) => x.envio.orden), ['107000012']);
      expect(p.single.venta?.idCompra, 'V2');
    });

    test('una venta no se propone a dos envíos', () {
      final p = propuestasShalomPro([
        const EnvioShalomPro(orden: '107000020', codigo: 'JPWW', nombre: 'Nelly',
            destino: 'Tumbes Puyango'),
        const EnvioShalomPro(orden: '107000021', codigo: 'NHJH', nombre: 'Nelly',
            destino: 'Tumbes Puyango'),
      ], pendientes: pendientes, ordenesGuardadas: const {});
      expect(p.where((x) => x.probable), hasLength(1));
      expect(p.where((x) => x.venta?.idCompra == 'V2' && x.probable), hasLength(1));
    });
  });

  group('TandaShalom.dePro', () {
    test('recorre los envíos y recuerda las ventas guardadas', () {
      final t = TandaShalom.dePro(const [
        EnvioShalomPro(orden: '107000030', codigo: 'JPWW'),
        EnvioShalomPro(orden: '107000031', codigo: 'NHJH'),
      ])!;
      expect((t.envioActual?.orden, t.numero, t.total), ('107000030', 1, 2));
      final s = t.siguiente(guardada: 'V1')!;
      expect((s.envioActual?.orden, s.numero), ('107000031', 2));
      expect(s.guardadas, {'V1'});
      expect(s.siguiente(), isNull);
    });

    test('un solo envío también abre el sheet; ninguno no', () {
      expect(TandaShalom.dePro(const [EnvioShalomPro(orden: '107000032', codigo: 'JPWW')]),
          isNotNull);
      expect(TandaShalom.dePro(const []), isNull);
    });
  });
}
