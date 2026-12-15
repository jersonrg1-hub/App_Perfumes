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

// Vouchers reales (Tarapoto, Cañete, Tumbes) con los errores de lectura que
// muestran sus fotos: último dígito de la orden pegado a "CÓDIGO" (el 5 se ve
// como S), números/código claros con espacios, "Destlno", "DNl", "ORDI N" en
// la declaración y "DATOS" impreso encima de "TERRESTRE". Datos personales
// inventados: el repo es público.
const _tarapoto = '''
SHALOM EMPRESARIAL S.A.C
DATOS TICKET SHALOM
SAN MARTIN - TARAPOTO
JR LEONCIO PRADO - TERRESTRE
DATOS
NRO. ORDEN: 1073959 45CÓDIGO: CT/T
Fecha Emisión: 2026-12-09 17:10:35
Origen: AV. FICTICIA MZ. A LT. 07, URB. DEMO, SAN MARTÍN DE
PORRES - LIMA - LIMA
Destlno: JR. INVENTADO N° 100, REFERENCIA: A UNA CUADRA
- SAN MARTIN / TARAPOTO / JR LEONCIO PRADO -
TERRESTRE
DATOS DEL REMITENTE
Nombre: TIENDA DEMO REMITENTE
DNl: 11111111 - Telefono: 911111111
DATOS DEL DESTINATARIO
Nombre: QUISPE MAMANI ROSA ELENA
DNl: 22222222 - Telefono: 9220 22222
ENTREGA
DECLARACIÓN JURADA
EL (A) SENOR (A) TIENDA DEMO CON ORDEN: 107395945 DICE DECLARAR
''';

const _canete = '''
DATOS TICKET SHALOM
CAÑETE - SAN VICENTE DE CANET
CAÑETE SAN VICENTE -
TERRDATOSESTRE
NRO. ORDEN: 107514185CÓDIGO: T93W
Origen: AV. FICTICIA MZ. A LT. 07, SAN MARTÍN DE PORRES
Destlno: AA.HH. INVENTADO MZ. B LT. 12, SAN VICENTE DE CAÑETE - CAÑETE / SAN
VICENTE DE CANET / CAÑETE SAN VICENTE - TERRESTRE
DATOS DEL REMITENTE
Nombre: TIENDA DEMO REMITENTE
DATOS DEL DESTINATARIO
Nombre: HUAMAN CCAMA LUZ MARINA
DNI: 33333333 - Telefono: 933333333
TIENDA DEMO CON ORDEN: 107514185 DICE DECLARAR
''';

const _tumbes = '''
DATOS TICKET SHALOM
TUMBES - TUMBES
TUMBES PUYANGO - TERRESTRE
DATOS
NRO. ORDEN: 10739620SCÓDIGO: H CWM
Origen: AV. FICTICIA MZ. A LT. 07, SAN MARTÍN DE PORRES
Destlno: URB. INVENTADA MZ. 28-A LOTE 03 - TUMBES / TUMBES / TUMBES
PUYANGO - TERRESTRE
DATOS DEL REMITENTE
Nombre: TIENDA DEMO REMITENTE
DATOS DEL DESTINATARIO
Nombre: CONDORI APAZA NELLY RUTH
DNI: 44444444 - Telefono: 944444444
TIENDA DEMO CON ORDI N: 107396205 DICE DECLARAR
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
      final c = parsearComprobanteShalom('NRO. ORDEN: 1OOOOOOO3 CÓDIGO: 4K7P');
      expect(c.orden, '100000003');
      expect(c.codigo, '4K7P');
      expect(c.ordenConfirmada, isFalse);
    });

    test('código con tilde perdida o en línea siguiente', () {
      final c = parsearComprobanteShalom('NRO. ORDEN: 100000004\nCODIGO:\nHWJK');
      expect(c.codigo, 'HWJK');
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

    // En el voucher impreso el último dígito de la orden toca la C de
    // "CÓDIGO": el OCR los junta o se come la C.
    test('C de CÓDIGO comida por el dígito pegado', () {
      final c = parsearComprobanteShalom(
          'NRO. ORDEN: 1073962056ÓDIGO: HCWM\n'
          'CON ORDEN: 107396205 DICE DECLARAR');
      expect(c.orden, '107396205');
      expect(c.ordenConfirmada, isTrue);
      expect(c.codigo, 'HCWM');
    });

    test('etiqueta CÓDIGO mal leída (C0DIG0, GÓDIGO)', () {
      expect(parsearComprobanteShalom('ORDEN: 107514185C0DIG0: T93W').codigo,
          'T93W');
      expect(parsearComprobanteShalom('ORDEN: 107514185GÓDIGO: T93W').codigo,
          'T93W');
    });

    test('7 del código leído como /', () {
      final c = parsearComprobanteShalom('NRO. ORDEN: 107395945CÓDIGO: CT/T');
      expect(c.codigo, 'CT7T');
    });

    test('etiqueta irreconocible: código al final de la línea de la orden', () {
      final c = parsearComprobanteShalom(
          'NRO. ORDEN: 107395945EÓBIG0: CT7T\nFecha Emisión: 2026-12-09');
      expect(c.orden, '107395945');
      expect(c.codigo, 'CT7T');
    });

    test('orden arriba mal leída: manda la de la declaración', () {
      final c = parsearComprobanteShalom(
          'NRO. ORDEN: 10739594ECÓDIGO: CT7T\n'
          'ROCHA GOMEZ CON ORDEN: 107395945 DICE DECLARAR');
      expect(c.orden, '107395945');
    });

    test('sin la palabra ORDEN: número de 9 dígitos que no es teléfono', () {
      final c = parsearComprobanteShalom(
          'NRO. 0RDFN 107395945\n'
          'DNI: 72662851 - Telefono: 935973674\n'
          'RUC 20512528458\n'
          'CON ORDFN 107395945 DICE');
      expect(c.orden, '107395945');
      expect(c.ordenConfirmada, isTrue);
    });

    test('ORDEN ilegible: 9 dígitos sueltos, sin DNI, celular ni RUC', () {
      final c = parsearComprobanteShalom(
          'NRO. 0RBEM 107395945\n'
          'DNI: 72662851 - Telefono: 935973674\n'
          'RUC 20512528458\n'
          'SEÑOR CON 0RBEM 107395945 DICE');
      expect(c.orden, '107395945');
    });

    test('código en otro bloque del OCR: se une por posición en la foto', () {
      // ML Kit separó "CT7T" de su etiqueta y lo dejó al final del texto.
      final lineas = <LineaOcr>[
        (texto: 'NRO. ORDEN: 107395945CÓDIGO:', izq: 10, arriba: 100, abajo: 120),
        (texto: 'Fecha Emisión: 2026-12-09', izq: 10, arriba: 125, abajo: 143),
        (texto: 'CT7T', izq: 400, arriba: 98, abajo: 121),
      ];
      final crudo = parsearComprobanteShalom(
          lineas.map((l) => l.texto).join('\n'));
      expect(crudo.codigo, isEmpty);

      final filas = unirPorFilas(lineas);
      expect(filas.split('\n').first, 'NRO. ORDEN: 107395945CÓDIGO: CT7T');
      final c = crudo.completarCon(parsearComprobanteShalom(filas));
      expect(c.codigo, 'CT7T');
      expect(c.orden, '107395945');
      expect(c.texto, crudo.texto);
    });

    test('dos pasadas iguales: orden y código confirmados', () {
      final a = parsearComprobanteShalom('NRO. ORDEN: 107000005CÓDIGO: KP9P');
      final c = combinarPasadas(a, a);
      expect(c.orden, '107000005');
      expect(c.ordenConfirmada, isTrue);
      expect(c.codigoConfirmado, isTrue);
    });

    test('pasadas distintas: sin confirmar; el código sin corregir manda', () {
      final foto = parsearComprobanteShalom('NRO. ORDEN: 107000006CÓDIGO: J999');
      final amp = parsearComprobanteShalom('NRO. ORDEN: 107000003CÓDIGO: J199');
      final c = combinarPasadas(foto, amp);
      expect(c.orden, '107000003');
      expect(c.ordenConfirmada, isFalse);
      expect(c.codigo, 'J999'); // la ampliada tuvo que corregir 1 → T
      expect(c.codigoConfirmado, isFalse);

      // Si solo la ampliada venía limpia, gana ella.
      final c2 = combinarPasadas(
        parsearComprobanteShalom('ORDEN: 107000006CÓDIGO: IKK7'),
        parsearComprobanteShalom('ORDEN: 107000006CÓDIGO: TKK7'),
      );
      expect(c2.codigo, 'TKK7');
      expect(c2.ordenConfirmada, isTrue);
    });

    test('pasadas: una sin orden completa la otra; 8 dígitos si ninguna', () {
      final c = combinarPasadas(
        parsearComprobanteShalom('NRO. ORDEN: 10700000cÓDIGO: PNNN'),
        parsearComprobanteShalom('NRO. ORDEN: 107000007CÓDIGO: PNNN'),
      );
      expect(c.orden, '107000007');
      expect(c.ordenConfirmada, isFalse);
      final p = combinarPasadas(
        parsearComprobanteShalom('NRO. ORDEN: 10700000cÓDIGO: PNNN'),
        parsearComprobanteShalom('NRO. ORDEN: 10700000 CÓDIGO: PNNN'),
      );
      expect(p.orden, isEmpty);
      expect(p.ordenParcial, '10700000');
    });

    test('avisoCodigoShalom: letra que Shalom no usa o sin confirmar', () {
      expect(avisoCodigoShalom('N7PO', null), contains('O'));
      expect(avisoCodigoShalom('N7PC', null), isNull);
      const leido = ComprobanteShalom(codigo: 'N7PC');
      expect(avisoCodigoShalom('N7PC', leido), isNotNull);
      const confirmado = ComprobanteShalom(codigo: 'N7PC', codigoConfirmado: true);
      expect(avisoCodigoShalom('N7PC', confirmado), isNull);
      expect(avisoCodigoShalom('', leido), isNull);
    });

    test('pasadas distintas aunque una repita la orden: sin confirmar', () {
      final foto = parsearComprobanteShalom(
          'NRO. ORDEN: 107000008CÓDIGO: JPWW\nCON ORDEN: 107000008 DICE');
      final amp = parsearComprobanteShalom('NRO. ORDEN: 107000006CÓDIGO: JPWW');
      expect(foto.ordenConfirmada, isTrue);
      final c = combinarPasadas(foto, amp);
      expect(c.orden, '107000008');
      expect(c.ordenConfirmada, isFalse);
    });

    test('ordenFueraDeRango: cifra del medio mal leída', () {
      final ayer = DateTime(2026, 12, 10);
      final hoy = DateTime(2026, 12, 11);
      bool fuera(String o, {DateTime? f}) => ordenFueraDeRango(
          orden: o, ultima: '107457534', fechaUltima: f ?? ayer, hoy: hoy);
      expect(fuera('107684526'), isFalse); // un día después: +227 000
      expect(fuera('107457300'), isFalse); // misma tanda, un poco más baja
      expect(fuera('108684526'), isTrue); // 7 → 8: +1 millón
      expect(fuera('106684526'), isTrue); // 7 → 6: −1 millón
      // Una semana sin guardar: el rango crece con los días.
      expect(fuera('109000000', f: DateTime(2026, 12, 1)), isFalse);
      // Sin referencia o largo raro: no opina.
      expect(ordenFueraDeRango(orden: '108684526', ultima: null, fechaUltima: null, hoy: hoy),
          isFalse);
      expect(fuera('10768452'), isFalse);
    });

    test('completarCon no pisa lo ya leído', () {
      const a = ComprobanteShalom(orden: '107395945', codigo: '');
      const b = ComprobanteShalom(
          orden: '999999999', ordenConfirmada: true, codigo: 'HCWM');
      final c = a.completarCon(b);
      expect(c.orden, '107395945');
      expect(c.ordenConfirmada, isFalse);
      expect(c.codigo, 'HCWM');
    });

    test('voucher Tarapoto: orden con espacio, código con /', () {
      final c = parsearComprobanteShalom(_tarapoto);
      expect(c.orden, '107395945');
      expect(c.ordenConfirmada, isTrue);
      expect(c.codigo, 'CT7T');
      expect(c.destinatario, 'QUISPE MAMANI ROSA ELENA');
      expect(c.telefono, '922022222');
      expect(c.zonaDestino, contains('LEONCIO'));
      expect(c.zonaDestino, contains('INVENTADO'));
      expect(c.zonaDestino, isNot(contains('FICTICIA')));
    });

    test('voucher Cañete: DATOS impreso encima de TERRESTRE', () {
      final c = parsearComprobanteShalom(_canete);
      expect(c.orden, '107514185');
      expect(c.ordenConfirmada, isTrue);
      expect(c.codigo, 'T93W');
      expect(c.destinatario, 'HUAMAN CCAMA LUZ MARINA');
      expect(c.zonaDestino, contains('VICENTE'));
      expect(c.zonaDestino, isNot(contains('FICTICIA')));
    });

    test('voucher Tumbes: 5 leído como S y ORDI N en la declaración', () {
      final c = parsearComprobanteShalom(_tumbes);
      expect(c.orden, '107396205');
      expect(c.ordenConfirmada, isTrue);
      expect(c.codigo, 'HCWM');
      expect(c.destinatario, 'CONDORI APAZA NELLY RUTH');
      expect(c.zonaDestino, contains('PUYANGO'));
    });

    test('sin ORDEN legible la cabecera no se traga el origen', () {
      final c = parsearComprobanteShalom('DATOS TICKET SHALOM\n'
          'TUMBES PUYANGO - TERRESTRE\n${'X ' * 80}\n'
          'Origen: AV. FICTICIA, SAN MARTÍN DE PORRES');
      expect(c.zonaDestino, contains('PUYANGO'));
      expect(c.zonaDestino, isNot(contains('FICTICIA')));
    });

    // Casos de los 113 vouchers reales de ago–dic 2026 (números cambiados).
    test('código: lo que ML Kit confunde pasa al alfabeto de Shalom', () {
      String codigo(String c) =>
          parsearComprobanteShalom('NRO. ORDEN: 107000001CÓDIGO: $c').codigo;
      expect(codigo('JCIM'), 'JCTM'); // I → T
      expect(codigo('MK91'), 'MK9T'); // 1 → T
      expect(codigo('799|'), '799T'); // | → T
      expect(codigo('PZ33'), 'P733'); // Z → 7
      expect(codigo('PMPY'), 'PMP9'); // Y → 9
      expect(codigo('CT/T'), 'CT7T'); // / → 7
      // La O es ambigua (fue C, D o 9): queda para que la usuaria la vea.
      expect(codigo('N7PO'), 'N7PO');
      expect(codigoEnAlfabeto('N7PO'), isFalse);
      expect(codigoEnAlfabeto('N7PC'), isTrue);
    });

    test('orden con QRDEN y / en vez de 7', () {
      expect(parsearComprobanteShalom('NRO. QRDEN: 107000002 CÓDIGO: HCWM').orden,
          '107000002');
      expect(parsearComprobanteShalom('NRO. ORDEN: 10/000003CóDIGO: 977P').orden,
          '107000003');
    });

    test('sin ORDEN legible no toma el RUC ni el teléfono de la tienda', () {
      final c = parsearComprobanteShalom(
          'RUC z051252045:\nNRO. 0RBEM 10700000\nTelefono: 057333609');
      expect(c.orden, isEmpty);
    });

    test('9.º dígito comido por la C de CÓDIGO: quedan los 8 primeros', () {
      final c = parsearComprobanteShalom('NRO. ORDEN: 10700000cÓDIGO: PNNN');
      expect(c.orden, isEmpty);
      expect(c.ordenParcial, '10700000');
      expect(c.ordenParaCampo, '10700000');
      expect(c.codigo, 'PNNN');
    });

    test('las ventas reales se encuentran por nombre + agencia', () {
      final pendientes = [
        _orden('V1', 'Rosa Quispe', 'Tarapoto Jr Leoncio Prado'),
        _orden('V2', 'Nelly Condori', 'Tumbes Puyango'),
        _orden('V3', 'Luz Huaman', 'Cañete San Vicente'),
      ];
      for (final (texto, id) in [(_tarapoto, 'V1'), (_tumbes, 'V2'), (_canete, 'V3')]) {
        final cands = candidatasShalom(parsearComprobanteShalom(texto), pendientes);
        expect(eleccionAutomatica(cands)?.idCompra, id);
      }
    });

    test('guarda el texto leído para poder revisarlo', () {
      expect(parsearComprobanteShalom('hola').texto, 'hola');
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
      expect(m, contains('Tu pedido se llevó a Shalom'));
      expect(m, contains('Agencia: Cañete San Vicente'));
      expect(m, contains('Nro. de orden: 100000001'));
      expect(m, contains('Código: K7PX'));
      expect(m, contains('*Clave: 4821*'));
      expect(m, endsWith('¡Gracias por tu compra! 💜'));
    });

    test('la agencia de Shalom Pro reemplaza a la guardada', () {
      final m = mensajeShalom(
        orden: _orden('V448', 'Ana Lucía Salazar', 'Cañete San Vicente'),
        nroOrden: '100000001',
        codigo: 'K7PX',
        clave: '4821',
        agencia: 'Av Uno — Comas, Lima',
      );
      expect(m, contains('📍 Agencia: Av Uno — Comas, Lima'));
      expect(m, isNot(contains('Cañete')));
    });

    test('agencia vacía: usa la guardada', () {
      final m = mensajeShalom(
        orden: _orden('V448', 'Ana Lucía Salazar', 'Cañete San Vicente'),
        nroOrden: '100000001',
        codigo: 'K7PX',
        clave: '4821',
        agencia: '  ',
      );
      expect(m, contains('Agencia: Cañete San Vicente'));
    });
  });
}
