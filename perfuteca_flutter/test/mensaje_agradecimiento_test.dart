import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/mensaje_agradecimiento.dart';

void main() {
  group('mensajeAgradecimiento', () {
    test('1 decant usa singular', () {
      final m = mensajeAgradecimiento(comprador: 'Ana', cantidad: 1);
      expect(m, startsWith('¡Hola Ana! 🌸'));
      expect(m, contains('tu decant te acompañe'));
      expect(m, contains('te haga sentir especial cada vez que lo uses'));
      expect(m, contains('qué te pareció,'));
      expect(m, isNot(contains('decants')));
    });

    test('2+ decants usa plural con cantidad', () {
      final m = mensajeAgradecimiento(comprador: 'Ana', cantidad: 3);
      expect(m, contains('tus 3 decants te acompañen'));
      expect(m, contains('te hagan sentir especial cada vez que los uses'));
      expect(m, contains('qué te parecieron,'));
    });

    test('usa solo el primer nombre', () {
      final m =
          mensajeAgradecimiento(comprador: '  María José López ', cantidad: 1);
      expect(m, startsWith('¡Hola María! 🌸'));
    });

    test('sin nombre saluda genérico', () {
      expect(mensajeAgradecimiento(comprador: null, cantidad: 1),
          startsWith('¡Hola! 🌸'));
      expect(mensajeAgradecimiento(comprador: '   ', cantidad: 2),
          startsWith('¡Hola! 🌸'));
    });

    test('incluye agradecimiento por la confianza y cierre', () {
      final m = mensajeAgradecimiento(comprador: 'Ana', cantidad: 1);
      expect(m, contains('Muchísimas gracias por tu confianza'));
      expect(m, contains('familia Perfuteca'));
      expect(m, endsWith('¡Un abrazo grande!'));
    });
  });
}
