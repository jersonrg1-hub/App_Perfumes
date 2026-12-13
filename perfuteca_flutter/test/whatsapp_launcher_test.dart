import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/whatsapp_launcher.dart';

void main() {
  group('resolverDestinoWhatsApp', () {
    test('usa alias sin prefijo cuando esta presente', () {
      expect(
        resolverDestinoWhatsApp(celular: '987654321', alias: 'perfutecalima'),
        'perfutecalima',
      );
    });

    test('quita un @ inicial del alias', () {
      expect(
        resolverDestinoWhatsApp(celular: '987654321', alias: '@perfutecalima'),
        'perfutecalima',
      );
    });

    test('cae a celular con prefijo 51 cuando no hay alias', () {
      expect(
        resolverDestinoWhatsApp(celular: '987654321', alias: null),
        '51987654321',
      );
    });

    test('no duplica el prefijo 51 si el celular ya lo tiene', () {
      expect(
        resolverDestinoWhatsApp(celular: '51987654321', alias: null),
        '51987654321',
      );
    });

    test('alias vacio o solo espacios se trata como ausente', () {
      expect(
        resolverDestinoWhatsApp(celular: '987654321', alias: '   '),
        '51987654321',
      );
    });

    test('celular null y sin alias retorna string vacio (selector de chat)', () {
      expect(
        resolverDestinoWhatsApp(celular: null, alias: null),
        '',
      );
    });

    test('alias que es solo @ se trata como ausente (cae a celular)', () {
      expect(
        resolverDestinoWhatsApp(celular: '987654321', alias: '@'),
        '51987654321',
      );
    });

    // Filas viejas del Sheet traen espacios, guiones o "+51": wa.me solo
    // acepta dígitos, y sin limpiar "+51 987..." quedaba "51+51 987...".
    test('celular con +51, espacios y guiones queda solo en digitos', () {
      expect(
        resolverDestinoWhatsApp(celular: '+51 987 654-321', alias: null),
        '51987654321',
      );
    });

    test('celular con espacios sin prefijo agrega 51', () {
      expect(
        resolverDestinoWhatsApp(celular: ' 987 654 321 ', alias: null),
        '51987654321',
      );
    });

    test('celular sin digitos retorna string vacio', () {
      expect(
        resolverDestinoWhatsApp(celular: '—', alias: null),
        '',
      );
    });
  });

  group('lineaContacto', () {
    test('celular y alias juntos cuando hay alias', () {
      expect(
        lineaContacto('987654321', 'perfutecalima'),
        '987654321 (@perfutecalima)',
      );
    });

    test('normaliza el @ inicial del alias para no duplicarlo', () {
      expect(
        lineaContacto('987654321', '@perfutecalima'),
        '987654321 (@perfutecalima)',
      );
    });

    test('solo celular cuando no hay alias', () {
      expect(lineaContacto('987654321', null), '987654321');
    });

    test('solo celular cuando alias es string vacio', () {
      expect(lineaContacto('987654321', ''), '987654321');
    });

    test('alias que es solo @ se trata como ausente (solo celular)', () {
      expect(lineaContacto('987654321', '@'), '987654321');
    });
  });
}
