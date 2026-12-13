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

    test('cliente recurrente: bienvenida de vuelta, singular', () {
      final m = mensajeAgradecimiento(
          comprador: 'Ana', cantidad: 1, recurrente: true);
      expect(m, startsWith('¡Hola Ana! 🌸'));
      expect(m, contains('¡Qué alegría tenerte de vuelta!'));
      expect(m, contains('Muchísimas gracias por seguir confiando en nosotros.'));
      expect(m, contains('tu decant te acompañe'));
      expect(m, isNot(contains('por elegirnos')));
      expect(m, endsWith('¡Un abrazo grande!'));
    });

    test('cliente recurrente: plural', () {
      final m = mensajeAgradecimiento(
          comprador: 'Ana', cantidad: 2, recurrente: true);
      expect(m, contains('¡Qué alegría tenerte de vuelta!'));
      expect(m, contains('tus 2 decants te acompañen'));
    });

    test('cliente nuevo no menciona volver', () {
      final m = mensajeAgradecimiento(comprador: 'Ana', cantidad: 1);
      expect(m, isNot(contains('de vuelta')));
    });

    test('Shalom: menciona que el pedido llegó en perfecto estado', () {
      final m = mensajeAgradecimiento(
          comprador: 'Ana', cantidad: 1, tipoEnvio: 'Shalom');
      expect(
          m,
          contains('¡Hola Ana! 🌸\n\nEsperamos que tu pedido te haya llegado '
              'en perfecto estado 📦 Muchísimas gracias por tu confianza'));
    });

    test('Motorizado: menciona que recibió el pedido sin problemas', () {
      final m = mensajeAgradecimiento(
          comprador: 'Ana', cantidad: 1, tipoEnvio: 'Motorizado');
      expect(
          m,
          contains('Esperamos que hayas recibido tu pedido sin problemas 🛵 '
              'Muchísimas gracias'));
    });

    test('envío + recurrente: línea de envío antes de la bienvenida', () {
      final m = mensajeAgradecimiento(
          comprador: 'Ana', cantidad: 1, recurrente: true, tipoEnvio: 'shalom');
      expect(m, contains('perfecto estado 📦 ¡Qué alegría tenerte de vuelta!'));
    });

    test('sin tipo de envío o desconocido: sin línea de envío', () {
      for (final t in [null, '', 'Recojo en tienda']) {
        final m =
            mensajeAgradecimiento(comprador: 'Ana', cantidad: 1, tipoEnvio: t);
        expect(m, contains('¡Hola Ana! 🌸\n\nMuchísimas gracias'));
        expect(m, isNot(contains('pedido')));
      }
    });

    test('incluye agradecimiento por la confianza y cierre', () {
      final m = mensajeAgradecimiento(comprador: 'Ana', cantidad: 1);
      expect(m, contains('Muchísimas gracias por tu confianza'));
      expect(m, contains('familia Perfuteca'));
      expect(m, endsWith('¡Un abrazo grande!'));
    });
  });
}
