import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/venta.dart';

// Texto como lo devuelve el OCR de los comprobantes reales (orden y código
// pegados en la misma línea, nombre del destinatario con apellidos primero).
const _ana = '''
SHALOM EMPRESARIAL S.A.C
AV. EJEMPLO 123 - LIMA - LIMA
DATOS TICKET SHALOM
CAÑETE - SAN VICENTE DE CANET
CAÑETE SAN VICENTE -
TERRESTRE
DATOS
NRO. ORDEN: 100000001CÓDIGO: K7PX
Fecha Emisión: 2026-01-01 10:00:00
Origen: CALLE FICTICIA 45, URB. LAS FLORES, SAN MARTÍN DE
PORRES - LIMA - LIMA
Destino: JR. INVENTADO 9,
SAN VICENTE DE CAÑETE - CAÑETE - LIMA - CAÑETE / SAN
VICENTE DE CANET / CAÑETE SAN VICENTE - TERRESTRE
DATOS DEL REMITENTE
Nombre: TIENDA DEMO REMITENTE
PRUEBA
DNI: 11111111 - Telefono: 911111111
DATOS DEL DESTINATARIO
Nombre: SALAZAR VEGA ANA LUCIA
DNI: 22222222 - Telefono: 922222222
ENTREGA
DECLARACIÓN JURADA
TIENDA DEMO CON ORDEN: 100000001 DICE DECLARAR
''';

const _rocio = '''
DATOS TICKET SHALOM
LIMA - PACHACAMAC
MANCHAY TRES MARIAS -
TERRESTRE
NRO. ORDEN: 100000002CÓDIGO: MQRT
Origen: CALLE FICTICIA 45, SAN MARTIN DE PORRES
Destino: AV. INVENTADA 77 - LIMA / PACHACAMAC / MANCHAY
TRES MARIAS - TERRESTRE
DATOS DEL REMITENTE
Nombre: TIENDA DEMO REMITENTE
DNI: 11111111 - Telefono: 911111111
DATOS DEL DESTINATARIO
Nombre: TORRES PAREDES ROCIO
DNI: 33333333 - Telefono: 933333333
TIENDA DEMO CON ORDEN: 100000002 DICE DECLARAR
''';

OrdenAgrupada _orden(String id, String comprador, String direccion,
        {String celular = '900000000'}) =>
    OrdenAgrupada(idCompra: id, items: [
      VentaResponse(
        idCompra: id,
        comprador: comprador,
        direccion: direccion,
        celular: celular,
        tipoEnvio: 'Shalom',
      ),
    ]);

void main() {
  group('parsearComprobanteShalom', () {
    test('lee orden y código aunque vengan pegados', () {
      final c = parsearComprobanteShalom(_ana);
      expect(c.orden, '100000001');
      expect(c.codigo, 'K7PX');
      expect(c.destinatario, 'SALAZAR VEGA ANA LUCIA');
      expect(c.telefono, '922222222');
    });

    test('la orden repetida en la declaración confirma la lectura', () {
      final c = parsearComprobanteShalom(_rocio);
      expect(c.orden, '100000002');
      expect(c.ordenConfirmada, isTrue);
      expect(c.codigo, 'MQRT');
    });

    test('orden con O leída en vez de 0', () {
      final c = parsearComprobanteShalom('NRO. ORDEN: 1OOOOOOO3 CÓDIGO: 4821');
      expect(c.orden, '100000003');
      expect(c.codigo, '4821');
      expect(c.ordenConfirmada, isFalse);
    });

    test('código con tilde perdida o en línea siguiente', () {
      final c = parsearComprobanteShalom('NRO. ORDEN: 100000004\nCODIGO:\nZWXY');
      expect(c.codigo, 'ZWXY');
    });

    test('texto que no es comprobante: todo vacío', () {
      final c = parsearComprobanteShalom('hola mundo');
      expect(c.orden, isEmpty);
      expect(c.codigo, isEmpty);
      expect(c.destinatario, isEmpty);
    });

    test('orden pegada a la palabra siguiente no suma una letra', () {
      final c = parsearComprobanteShalom(
          'NRO. ORDEN: 100000001 CÓDIGO: K7PX\nCON ORDEN: 100000001DICE DECLARAR');
      expect(c.orden, '100000001');
      expect(c.ordenConfirmada, isTrue);
    });

    test('sin DNI después del nombre no se traga el resto del texto', () {
      final c = parsearComprobanteShalom(
          'DATOS DEL DESTINATARIO\nNombre: SALAZAR VEGA ANA\n${'X ' * 100}');
      expect(c.destinatario.length, lessThanOrEqualTo(60));
      expect(c.destinatario, startsWith('SALAZAR VEGA ANA'));
    });

    test('la zona del destino no incluye el origen ni el remitente', () {
      final c = parsearComprobanteShalom(_ana);
      expect(c.zonaDestino, contains('VICENTE'));
      expect(c.zonaDestino, isNot(contains('FLORES')));
      expect(c.zonaDestino, isNot(contains('REMITENTE')));
    });
  });

  group('candidatasShalom', () {
    final pendientes = [
      _orden('V440', 'Carmen Ruiz Soto', 'Chorrillos Los Faisanes'),
      _orden('V448', 'Ana Lucía Salazar Vega', 'Cañete San Vicente'),
      _orden('V450', 'Rocío', 'Manchay Tres Marías', celular: '944444444'),
      _orden('V451', 'Rosa Salazar', 'San Martin De Porres'),
    ];

    test('nombre en otro orden y agencia sin tildes → primera', () {
      final r = candidatasShalom(parsearComprobanteShalom(_ana), pendientes);
      expect(r.first.orden.idCompra, 'V448');
      expect(r.first.esProbable, isTrue);
    });

    test('teléfono distinto: se guía por nombre y agencia', () {
      final r = candidatasShalom(parsearComprobanteShalom(_rocio), pendientes);
      expect(r.first.orden.idCompra, 'V450');
      expect(r.first.esProbable, isTrue);
    });

    test('la dirección de origen no hace coincidir otra venta', () {
      final r = candidatasShalom(parsearComprobanteShalom(_ana), pendientes);
      final rosa = r.firstWhere((c) => c.orden.idCompra == 'V451');
      expect(rosa.esProbable, isFalse);
    });

    test('devuelve todas las pendientes, ordenadas por puntaje', () {
      final r = candidatasShalom(parsearComprobanteShalom(_rocio), pendientes);
      expect(r.length, pendientes.length);
      for (var i = 1; i < r.length; i++) {
        expect(r[i - 1].puntaje >= r[i].puntaje, isTrue);
      }
    });

    test('sin datos del comprobante nadie es probable', () {
      final r = candidatasShalom(parsearComprobanteShalom(''), pendientes);
      expect(r.any((c) => c.esProbable), isFalse);
    });
  });

  group('reglas de elección', () {
    test('misma agencia pero otro nombre: no es probable', () {
      final r = candidatasShalom(parsearComprobanteShalom(_ana), [
        _orden('V460', 'Carla Mendoza', 'Cañete San Vicente'),
      ]);
      expect(r.first.esProbable, isFalse);
    });

    test('nombre completo aunque la dirección se guardó distinta', () {
      final r = candidatasShalom(parsearComprobanteShalom(_ana), [
        _orden('V461', 'Ana Lucía Salazar Vega', 'Agencia Shalom Cañete'),
      ]);
      expect(r.first.esProbable, isTrue);
    });

    test('dos pedidos casi igual de parecidos: no elige sola', () {
      final r = candidatasShalom(parsearComprobanteShalom(_ana), [
        _orden('V462', 'Ana Lucía Salazar Vega', 'Cañete San Vicente'),
        _orden('V463', 'Ana Lucía Salazar Vega', 'Cañete San Vicente'),
      ]);
      expect(eleccionAutomatica(r), isNull);
    });

    test('una clara ganadora: la elige sola', () {
      final r = candidatasShalom(parsearComprobanteShalom(_ana), [
        _orden('V464', 'Carmen Ruiz', 'Chorrillos'),
        _orden('V465', 'Ana Lucía Salazar Vega', 'Cañete San Vicente'),
      ]);
      expect(eleccionAutomatica(r)?.idCompra, 'V465');
    });

    test('nombreCoincide detecta comprobante de otra persona', () {
      final c = parsearComprobanteShalom(_ana);
      expect(nombreCoincide(c, _orden('V1', 'Ana', 'X')), isTrue);
      expect(nombreCoincide(c, _orden('V2', 'Rocío Torres', 'X')), isFalse);
      // Sin destinatario leído no hay con qué comparar: no se alarma.
      expect(nombreCoincide(parsearComprobanteShalom(''), _orden('V3', 'Rocío', 'X')),
          isTrue);
    });
  });

  group('campoTrasNuevaFoto', () {
    test('lo leído en la foto nueva manda', () {
      expect(
          campoTrasNuevaFoto(actual: '111', leido: '222', deFotoAnterior: '111'),
          '222');
    });
    test('no leído: se borra lo que venía de la foto anterior', () {
      expect(
          campoTrasNuevaFoto(actual: '111', leido: '', deFotoAnterior: '111'),
          '');
    });
    test('no leído: se conserva lo escrito a mano', () {
      expect(
          campoTrasNuevaFoto(actual: '999', leido: '', deFotoAnterior: '111'),
          '999');
    });
    test('no leído y sin foto anterior: se conserva lo guardado', () {
      expect(
          campoTrasNuevaFoto(actual: '555', leido: '', deFotoAnterior: ''),
          '555');
    });
  });

  group('aplicarLectura', () {
    final ana = parsearComprobanteShalom(_ana);
    final pendientes = [
      _orden('V464', 'Carmen Ruiz', 'Chorrillos'),
      _orden('V465', 'Ana Lucía Salazar Vega', 'Cañete San Vicente'),
    ];

    test('escaneo: llena campos y elige la venta', () {
      final r = aplicarLectura(
        leido: ana,
        leidoAnterior: null,
        ordenActual: '',
        codigoActual: '',
        ordenFija: null,
        pendientes: pendientes,
        candidatasPrevias: null,
        elegidaPrevia: null,
      );
      expect((r.orden, r.codigo), ('100000001', 'K7PX'));
      expect(r.elegida?.idCompra, 'V465');
      expect(r.candidatas, isNotNull);
      expect(r.noCoincide, isFalse);
    });

    test('foto ilegible tras una leída: borra lo de la foto y la venta', () {
      final r = aplicarLectura(
        leido: null,
        leidoAnterior: ana,
        ordenActual: '100000001',
        codigoActual: 'K7PX',
        ordenFija: null,
        pendientes: pendientes,
        candidatasPrevias: candidatasShalom(ana, pendientes),
        elegidaPrevia: pendientes[1],
      );
      expect((r.orden, r.codigo), ('', ''));
      expect(r.elegida, isNull);
      expect(r.candidatas, isNull);
    });

    test('foto ilegible sin lectura previa: respeta la elegida a mano', () {
      final r = aplicarLectura(
        leido: null,
        leidoAnterior: null,
        ordenActual: '',
        codigoActual: '',
        ordenFija: null,
        pendientes: pendientes,
        candidatasPrevias: null,
        elegidaPrevia: pendientes[0],
      );
      expect(r.elegida?.idCompra, 'V464');
    });

    test('venta fija de otra persona: avisa y no cambia la venta', () {
      final fija = _orden('V2', 'Rocío Torres', 'Manchay');
      final r = aplicarLectura(
        leido: ana,
        leidoAnterior: null,
        ordenActual: '',
        codigoActual: '',
        ordenFija: fija,
        pendientes: pendientes,
        candidatasPrevias: null,
        elegidaPrevia: fija,
      );
      expect(r.noCoincide, isTrue);
      expect(r.elegida, same(fija));
      expect(r.candidatas, isNull);
    });
  });

  test('código: exactamente 4 letras o números', () {
    expect(validarCodigoShalom('K7PX'), isNull);
    expect(validarCodigoShalom(' k7px '), isNull);
    expect(validarCodigoShalom('4821'), isNull);
    expect(validarCodigoShalom(''), isNotNull);
    expect(validarCodigoShalom('K7P'), isNotNull);
    expect(validarCodigoShalom('K7PX1'), isNotNull);
    expect(validarCodigoShalom('K7-X'), isNotNull);
  });

  test('OCR: código con más de 4 caracteres pegados no se toma', () {
    final c = parsearComprobanteShalom('NRO. ORDEN: 100000005 CÓDIGO: K7PXQ1');
    expect(c.codigo, isEmpty);
  });

  test('clave: exactamente 4 números', () {
    expect(validarClaveShalom('0482'), isNull);
    expect(validarClaveShalom(' 4821 '), isNull);
    expect(validarClaveShalom(''), isNotNull);
    expect(validarClaveShalom('482'), isNotNull);
    expect(validarClaveShalom('48A1'), isNotNull);
  });

  group('mensajeShalom', () {
    test('saluda por el primer nombre y usa la agencia guardada', () {
      final m = mensajeShalom(
        orden: _orden('V448', 'Ana Lucía Salazar', 'Cañete San Vicente'),
        nroOrden: '100000001',
        codigo: 'K7PX',
        clave: '4821',
      );
      expect(m, startsWith('Hola Ana'));
      expect(m, contains('Agencia: Cañete San Vicente'));
      expect(m, contains('Nro. de orden: 100000001'));
      expect(m, contains('Código: K7PX'));
      expect(m, contains('Clave: 4821'));
      expect(m, endsWith('¡Gracias por tu compra! 💜'));
    });
  });
}
