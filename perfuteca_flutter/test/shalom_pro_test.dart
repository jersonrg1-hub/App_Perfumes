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

    test('limpia "N° Orden:" y "Cód:" (vista de tarjetas) sin adivinar', () {
      final e = enviosDeShalomPro(jsonEncode([
        _fila('N° Orden: 107000004', 'Cód: hwjk', 'Con rótulos'),
        // 10 dígitos: no se recorta a 9.
        _fila('1070000051', 'NHJH', 'Orden larga'),
        // Rótulo sin código: no se inventa uno con las letras del rótulo.
        _fila('107000006', 'Cód:', 'Sin código'),
      ]));
      expect(e.map((x) => (x.orden, x.codigo)), [('107000004', 'HWJK')]);
    });
  });

  group('lecturaDeShalomPro', () {
    test('formato con datos de la página', () {
      final l = lecturaDeShalomPro(jsonEncode({
        'sesion': true,
        'vista': 'tabla',
        'filas': 3,
        'envios': [
          _fila('107000001', 'JPWW', 'Ana', celular: '911111111'),
          _fila('107000002', 'NHJH', 'Bea'),
          _fila('', '', 'Sin datos'),
        ],
      }));
      expect(l.envios, hasLength(2));
      expect(l.filas, 3);
      expect(l.conDetalle, 1);
      expect(l.sesionCerrada, isFalse);
    });

    test('sesión cerrada', () {
      final l = lecturaDeShalomPro('{"sesion":false,"filas":0,"envios":[]}');
      expect(l.sesionCerrada, isTrue);
      expect(mensajeLecturaVacia(l, enSeguimiento: true), contains('iniciar sesión'));
    });

    test('mensajes cuando no se leyó ningún envío', () {
      const cambio = LecturaShalomPro(filas: 4);
      expect(mensajeLecturaVacia(cambio, enSeguimiento: true),
          contains('Shalom cambió su página'));
      expect(mensajeLecturaVacia(const LecturaShalomPro(), enSeguimiento: true, fallo: true),
          contains('Recárgala'));
      expect(mensajeLecturaVacia(const LecturaShalomPro(), enSeguimiento: false),
          contains('Abre "Seguimiento de envíos"'));
      expect(mensajeLecturaVacia(const LecturaShalomPro(), enSeguimiento: true),
          'No hay envíos en Seguimiento de envíos.');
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

    test('lleva la venta propuesta de cada envío y reserva las de los demás', () {
      final t = TandaShalom.dePro(const [
        EnvioShalomPro(orden: '107000040', codigo: 'JPWW'),
        EnvioShalomPro(orden: '107000041', codigo: 'NHJH'),
        EnvioShalomPro(orden: '107000042', codigo: '9KJ3'),
      ], ventas: const {'107000040': 'V1', '107000042': 'V2'})!;
      expect(t.ventaPropuesta, 'V1');
      expect(t.ventasReservadas, {'V2'});
      final s = t.siguiente(guardada: 'V1')!;
      expect(s.ventaPropuesta, isNull);
      expect(s.ventasReservadas, {'V2'});
      final u = s.siguiente()!;
      expect(u.ventaPropuesta, 'V2');
      expect(u.ventasReservadas, isEmpty);
    });

    test('un solo envío también abre el sheet; ninguno no', () {
      expect(TandaShalom.dePro(const [EnvioShalomPro(orden: '107000032', codigo: 'JPWW')]),
          isNotNull);
      expect(TandaShalom.dePro(const []), isNull);
    });
  });

  group('ventasPropuestas / ventaParaEnvioPro', () {
    final v1 = _venta('V1', 'Rosa Elena Quispe Mamani', 'Tarapoto Jr Leoncio Prado');
    final v2 = _venta('V2', 'Rosa Maria Quispe Rojas', 'Tarapoto Jr Leoncio Prado');
    final v3 = _venta('V3', 'Nelly Condori Apaza', 'Tumbes Puyango');
    const rosa = EnvioShalomPro(orden: '107000050', codigo: 'HCWM', nombre: 'Rosa',
        destino: 'Jr Leoncio Prado / Tarapoto');

    test('solo las propuestas con venta van al mapa', () {
      expect(
        ventasPropuestas([
          PropuestaShalomPro(rosa, v1, probable: true),
          const PropuestaShalomPro(
              EnvioShalomPro(orden: '107000051', codigo: 'NHJH'), null, probable: false),
        ]),
        {'107000050': 'V1'},
      );
    });

    test('la propuesta gana aunque haya otra igual de parecida', () {
      final c = candidatasShalom(rosa.comoComprobante, [v1, v2, v3]);
      // Dos Rosa en la misma agencia: sola no elegiría ninguna.
      expect(eleccionAutomatica(c), isNull);
      expect(ventaParaEnvioPro(candidatas: c, propuesta: 'V2')?.idCompra, 'V2');
    });

    test('propuesta ya no pendiente: elección automática', () {
      final c = candidatasShalom(rosa.comoComprobante, [v1, v3]);
      expect(ventaParaEnvioPro(candidatas: c, propuesta: 'V9')?.idCompra, 'V1');
    });

    test('no elige sola una venta que ya tiene comprobante', () {
      final conComprobante = _venta('V1', 'Rosa Elena Quispe Mamani',
          'Tarapoto Jr Leoncio Prado', shalomOrden: '107000070');
      final c = candidatasShalom(rosa.comoComprobante, [conComprobante, v3]);
      expect(ventaParaEnvioPro(candidatas: c), isNull);
    });

    test('no elige sola una venta reservada para otro envío', () {
      final c = candidatasShalom(rosa.comoComprobante, [v1, v3]);
      expect(ventaParaEnvioPro(candidatas: c, reservadas: {'V1'}), isNull);
    });
  });

  test('ordenesYaGuardadas junta Pendientes y las recordadas', () {
    expect(
      ordenesYaGuardadas([
        _venta('V1', 'A', 'B', shalomOrden: ' 107000060 '),
        _venta('V2', 'C', 'D'),
      ], {'107000061'}),
      {'107000060', '107000061'},
    );
  });

  group('tanda: saltados y resumen', () {
    const a = EnvioShalomPro(orden: '107000080', codigo: 'JPWW', nombre: 'Rosa');
    const b = EnvioShalomPro(orden: '107000081', codigo: 'NHJH', nombre: 'Nelly');
    const c = EnvioShalomPro(orden: '107000082', codigo: '9KJ3');

    test('guardar, saltar y terminar: resumen con los que faltan', () {
      final t = TandaShalom.dePro(const [a, b, c], ventas: const {'107000081': 'V2'})!;
      final fin = t.avanzar(guardada: 'V1').avanzar().avanzar(guardada: 'V3');
      expect(fin.terminada, isTrue);
      expect(fin.sinGuardar.map((e) => e.orden), ['107000081']);
      expect(resumenTandaPro(fin), '2 guardados · 1 quedó sin guardar: Nelly.');
      // Reabrir conserva la venta propuesta.
      final otra = TandaShalom.dePro(fin.sinGuardar, ventas: fin.ventas)!;
      expect(otra.ventaPropuesta, 'V2');
    });

    test('cerrada a medias: cuentan también los no vistos (sin nombre: la orden)', () {
      final t = TandaShalom.dePro(const [a, b, c])!.avanzar(guardada: 'V1');
      expect(resumenTandaPro(t), '1 guardado · 2 quedaron sin guardar: Nelly, 107000082.');
    });

    test('todo guardado, un solo envío o tanda de fotos: sin resumen', () {
      final todo = TandaShalom.dePro(const [a, b])!.avanzar(guardada: 'V1').avanzar(guardada: 'V2');
      expect(resumenTandaPro(todo), isNull);
      expect(resumenTandaPro(TandaShalom.dePro(const [a])!.avanzar()), isNull);
      expect(resumenTandaPro(TandaShalom.desde(['x.jpg', 'y.jpg'])!.avanzar()), isNull);
    });
  });

  group('conDetalleDe', () {
    const sin = EnvioShalomPro(orden: '107000090', codigo: 'JPWW', nombre: 'Rosa');
    const con = EnvioShalomPro(
        orden: '107000090', codigo: 'JPWW', celular: '900000001', destino: 'Tarapoto');

    test('completa celular y destino de la misma orden', () {
      final e = sin.conDetalleDe(con);
      expect((e.celular, e.destino, e.nombre), ('900000001', 'Tarapoto', 'Rosa'));
      expect(e.tieneDetalle, isTrue);
    });

    test('otra orden o sin dato previo: igual', () {
      expect(sin.conDetalleDe(null), same(sin));
      expect(
        sin.conDetalleDe(const EnvioShalomPro(orden: '107000091', codigo: 'X', celular: '1')),
        same(sin),
      );
      expect(sin.tieneDetalle, isFalse);
    });
  });

  group('navegación del navegador interno', () {
    test('solo https de Shalom y subdominios', () {
      for (final u in [
        'https://pro.shalom.pe/seguimientoenvios',
        'https://shalom.pe/',
        'https://www.shalom.com.pe/rastrea',
        'about:blank',
      ]) {
        expect(navegacionPermitidaShalomPro(Uri.parse(u)), isTrue, reason: u);
      }
      for (final u in [
        'http://pro.shalom.pe/',
        'https://evilshalom.pe/',
        'https://pro.shalom.pe.ejemplo.com/',
        'https://ejemplo.com/?r=shalom.pe',
        'intent://abrir#Intent;end',
        'tel:900000000',
        'file:///sdcard/x.html',
      ]) {
        expect(navegacionPermitidaShalomPro(Uri.parse(u)), isFalse, reason: u);
      }
      expect(navegacionPermitidaShalomPro(null), isFalse);
    });

    test('la lectura solo se inyecta en pro.shalom.pe por https', () {
      expect(esPaginaShalomPro(Uri.parse(urlSeguimientoShalomPro)), isTrue);
      expect(esPaginaShalomPro(Uri.parse('https://PRO.SHALOM.PE/login')), isTrue);
      expect(esPaginaShalomPro(Uri.parse('http://pro.shalom.pe/')), isFalse);
      expect(esPaginaShalomPro(Uri.parse('https://shalom.pe/')), isFalse);
      expect(esPaginaShalomPro(null), isFalse);
    });
  });
}
