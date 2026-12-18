import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/agradecer_cuando.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/venta.dart';

// Semana de referencia: lun 14-12-2026 … dom 20-12-2026.
DateTime _d(int dia) => DateTime(2026, 12, dia);

OrdenAgrupada _orden({
  String id = 'V1',
  String tipo = 'Motorizado',
  String? fecha,
  String? fechaEntregado,
  String? shalomOrden,
}) =>
    OrdenAgrupada(idCompra: id, items: [
      VentaResponse(
        idCompra: id,
        tipoEnvio: tipo,
        fecha: fecha,
        fechaEntregado: fechaEntregado,
        shalomOrden: shalomOrden,
      ),
    ]);

EnvioShalomPro _envio(String orden, [String codigo = 'ZZ99']) =>
    EnvioShalomPro(orden: orden, codigo: codigo);

void main() {
  group('diaAgradecerMotorizado sin fecha de entrega (regla por venta)', () {
    final casos = {
      '2026-12-14': _d(16), // lunes → envío martes → agradecer miércoles
      '2026-12-17': _d(19), // jueves → viernes → sábado
      '2026-12-18': _d(20), // viernes → sábado → domingo
      '2026-12-19': _d(22), // sábado → lunes → martes
      '2026-12-20': _d(22), // domingo → lunes → martes
    };
    casos.forEach((venta, esperado) {
      test('venta $venta → $esperado', () {
        expect(diaAgradecerMotorizado(fechaVenta: venta), esperado);
      });
    });

    test('acepta fecha con hora', () {
      expect(diaAgradecerMotorizado(fechaVenta: '2026-12-14T10:30:00'), _d(16));
    });
  });

  test('la fecha de entrega real manda sobre la estimada (envío tardío)', () {
    expect(
      diaAgradecerMotorizado(
          fechaEntregado: '2026-12-17', fechaVenta: '2026-12-14'),
      _d(18),
    );
  });

  test('fecha de entrega vacía usa la de venta', () {
    expect(
      diaAgradecerMotorizado(fechaEntregado: '', fechaVenta: '2026-12-14'),
      _d(16),
    );
  });

  test('sin fechas legibles → null', () {
    expect(diaAgradecerMotorizado(fechaVenta: 'basura'), isNull);
    expect(diaAgradecerMotorizado(), isNull);
  });

  group('esperaAgradecer', () {
    Espera espera(OrdenAgrupada o, DateTime hoy,
            {Set<String> recogidas = const {},
            Set<String> enCamino = const {}}) =>
        esperaAgradecer(o, hoy: hoy, recogidas: recogidas, enCamino: enCamino);

    test('motorizado: antes del día espera, el día y después listo', () {
      final o = _orden(fechaEntregado: '2026-12-15');
      final antes = espera(o, DateTime(2026, 12, 15, 22));
      expect(antes.tipo, EsperaAgradecer.desde);
      expect(antes.desde, _d(16));
      expect(
          espera(o, DateTime(2026, 12, 16, 0, 5)).tipo, EsperaAgradecer.listo);
      expect(espera(o, _d(20)).tipo, EsperaAgradecer.listo);
    });

    test('motorizado sin fechas → listo (no se esconde)', () {
      expect(espera(_orden(), _d(14)).tipo, EsperaAgradecer.listo);
    });

    test('otros siempre listo', () {
      final o = _orden(tipo: 'Recojo', fecha: '2026-12-17');
      expect(espera(o, _d(17)).tipo, EsperaAgradecer.listo);
    });

    test('shalom: recogida, en camino, sin revisar, sin orden', () {
      final s = _orden(tipo: 'Shalom', shalomOrden: '107684526');
      expect(espera(s, _d(17)).tipo, EsperaAgradecer.sinRevisar);
      expect(espera(s, _d(17), enCamino: {'107684526'}).tipo,
          EsperaAgradecer.enCamino);
      expect(espera(s, _d(17), recogidas: {'107684526'}).tipo,
          EsperaAgradecer.listo);

      final sinOrden = _orden(id: 'V9', tipo: 'Shalom');
      expect(espera(sinOrden, _d(17)).tipo, EsperaAgradecer.sinOrden);
      expect(espera(sinOrden, _d(17), recogidas: {'id:V9'}).tipo,
          EsperaAgradecer.listo);
    });
  });

  test('claveShalom: orden o id:', () {
    expect(claveShalom(_orden(shalomOrden: ' 107684526 ')), '107684526');
    expect(claveShalom(_orden(id: 'V3')), 'id:V3');
  });

  group('revisarRecogidos', () {
    const ordenes = {
      '100000001': 'AAA1',
      '100000002': 'AAA2',
      '100000003': 'AAA3',
    };

    test('separa recogidas (no están) y en camino (sí están)', () {
      final r = revisarRecogidos(
        LecturaShalomPro(
            envios: [_envio('100000002'), _envio('999999999')],
            filas: 2,
            total: 2),
        ordenes: ordenes,
      );
      expect(r.ok, isTrue);
      expect(r.requiereConfirmar, isFalse);
      expect(r.recogidas, {'100000001', '100000003'});
      expect(r.enCamino, {'100000002'});
    });

    test('sin contadores en la página (total null) igual decide', () {
      final r = revisarRecogidos(
        LecturaShalomPro(envios: [_envio('100000001')], filas: 1),
        ordenes: ordenes,
      );
      expect(r.recogidas, {'100000002', '100000003'});
    });

    test('sesión cerrada: error, no marca nada', () {
      final r = revisarRecogidos(const LecturaShalomPro(sesionCerrada: true),
          ordenes: ordenes);
      expect(r.ok, isFalse);
      expect(r.recogidas, isEmpty);
    });

    test('orden guardada con un dígito mal pero mismo código: en camino', () {
      final r = revisarRecogidos(
        LecturaShalomPro(
            envios: [_envio('100000009', 'AAA1')], filas: 1, total: 1),
        ordenes: ordenes,
      );
      expect(r.enCamino, {'100000001'});
      expect(r.recogidas, {'100000002', '100000003'});
    });

    test('fila de la página sin leer (orden o código): error', () {
      final r = revisarRecogidos(
        LecturaShalomPro(envios: [_envio('100000001')], filas: 2),
        ordenes: ordenes,
      );
      expect(r.ok, isFalse);
      expect(r.recogidas, isEmpty);
    });

    test('fallo de lectura: error', () {
      final r = revisarRecogidos(const LecturaShalomPro(),
          ordenes: ordenes, fallo: true);
      expect(r.ok, isFalse);
      expect(r.requiereConfirmar, isFalse);
    });

    test('fuera de Seguimiento: error', () {
      final r = revisarRecogidos(const LecturaShalomPro(),
          ordenes: ordenes, enSeguimiento: false);
      expect(r.ok, isFalse);
    });

    test('página cambiada (filas sin envíos válidos): error', () {
      final r =
          revisarRecogidos(const LecturaShalomPro(filas: 3), ordenes: ordenes);
      expect(r.ok, isFalse);
    });

    test('lectura incompleta (contadores > leídos): error', () {
      final r = revisarRecogidos(
        LecturaShalomPro(envios: [_envio('100000001')], filas: 1, total: 4),
        ordenes: ordenes,
      );
      expect(r.ok, isFalse);
      expect(r.recogidas, isEmpty);
    });

    test('Seguimiento vacío: todas recogidas pero pide confirmar', () {
      final r =
          revisarRecogidos(const LecturaShalomPro(total: 0), ordenes: ordenes);
      expect(r.ok, isTrue);
      expect(r.requiereConfirmar, isTrue);
      expect(r.recogidas, ordenes.keys.toSet());
    });
  });

  test('lecturaDeShalomPro lee total de los contadores', () {
    const json = '{"sesion":true,"filas":1,"total":3,"envios":'
        '[{"orden":"100000001","codigo":"AB12"}]}';
    expect(lecturaDeShalomPro(json).total, 3);
    expect(lecturaDeShalomPro('{"sesion":true,"filas":0,"envios":[]}').total,
        isNull);
  });

  group('antiguedadAgradecer', () {
    test('Motorizado: cuenta desde la entrega al motorizado', () {
      final a = antiguedadAgradecer(
        _orden(fecha: '2026-12-01', fechaEntregado: '2026-12-15'),
        hoy: DateTime(2026, 12, 17, 20),
        recogidaEl: const {},
      )!;
      expect(a.dias, 2);
      expect(a.desde, DesdeCuando.recibio);
    });

    test('Motorizado sin Fecha_Entregado: envío estimado por la venta', () {
      // Venta sáb 12 → envío lun 14.
      final a = antiguedadAgradecer(
        _orden(fecha: '2026-12-12'),
        hoy: _d(17),
        recogidaEl: const {},
      )!;
      expect(a.dias, 3);
      expect(a.desde, DesdeCuando.recibio);
    });

    test('Motorizado aún no enviado: nunca negativo', () {
      final a = antiguedadAgradecer(
        _orden(fecha: '2026-12-17'),
        hoy: _d(17),
        recogidaEl: const {},
      )!;
      expect(a.dias, 0);
    });

    test('Shalom recogida: cuenta desde el día en que se vio recogida', () {
      final a = antiguedadAgradecer(
        _orden(tipo: 'Shalom', fecha: '2026-11-20', shalomOrden: '100000001'),
        hoy: _d(17),
        recogidaEl: {'100000001': DateTime(2026, 12, 16, 9)},
      )!;
      expect(a.dias, 1);
      expect(a.desde, DesdeCuando.recogio);
    });

    test('Shalom sin día de recogida: cuenta desde que se dejó en Shalom', () {
      final a = antiguedadAgradecer(
        _orden(
            tipo: 'Shalom',
            fecha: '2026-11-20',
            fechaEntregado: '2026-12-14',
            shalomOrden: '100000001'),
        hoy: _d(17),
        recogidaEl: const {},
      )!;
      expect(a.dias, 3);
      expect(a.desde, DesdeCuando.envio);
    });

    test('Shalom sin día de recogida ni Fecha_Entregado: desde la venta', () {
      final a = antiguedadAgradecer(
        _orden(tipo: 'Shalom', fecha: '2026-12-01', shalomOrden: '100000001'),
        hoy: _d(17),
        recogidaEl: const {},
      )!;
      expect(a.dias, 16);
      expect(a.desde, DesdeCuando.compro);
    });

    test('Otros: desde la venta; sin fecha legible → null', () {
      final a = antiguedadAgradecer(
        _orden(tipo: 'Recojo', fecha: '2026-12-10'),
        hoy: _d(17),
        recogidaEl: const {},
      )!;
      expect(a.dias, 7);
      expect(a.desde, DesdeCuando.compro);
      expect(
        antiguedadAgradecer(_orden(tipo: 'Recojo'),
            hoy: _d(17), recogidaEl: const {}),
        isNull,
      );
    });
  });

  test('ordenesPorRevisar: solo Shalom con orden y aún no recogidas', () {
    final ordenes = [
      _orden(id: 'A', tipo: 'Shalom', shalomOrden: '100000001'),
      _orden(id: 'B', tipo: 'Shalom', shalomOrden: '100000002'),
      _orden(id: 'C', tipo: 'Shalom'),
    ];
    expect(
      ordenesPorRevisar(ordenes, recogidas: {'100000002'}).keys,
      ['100000001'],
    );
  });
}
