import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/direccion_mapa.dart';

void main() {
  group('direccionParaMapa', () {
    test('quita el departamento', () {
      expect(direccionParaMapa('Av. Ejemplo 123 Dpto. 402'), 'Av. Ejemplo 123');
      expect(direccionParaMapa('Calle Falsa 45, dpto 5B'), 'Calle Falsa 45');
      expect(direccionParaMapa('Jr. Inventado 9 Dpto. N° 302-A, Urb. Las Flores'),
          'Jr. Inventado 9, Urbanización Las Flores');
      expect(direccionParaMapa('Av. Lima 100 departamento 1201'), 'Av. Lima 100');
    });

    test('quita interior, piso y oficina', () {
      expect(direccionParaMapa('Calle Uno 12 Int. 3'), 'Calle Uno 12');
      expect(direccionParaMapa('Calle Uno 12 piso 2'), 'Calle Uno 12');
      expect(direccionParaMapa('Av. Dos 50 Of. 301'), 'Av. Dos 50');
    });

    test('expande Urb., AA.HH. y Asoc.', () {
      expect(direccionParaMapa('Calle Los Olivos 123 Urb. Santa Rosa'),
          'Calle Los Olivos 123 Urbanización Santa Rosa');
      expect(direccionParaMapa('Mz. A Lt. 5 AA.HH. Villa Sol'),
          'Mz. A Lt. 5 Asentamiento Humano Villa Sol');
      expect(direccionParaMapa('urb los pinos mz b lt 3'),
          'Urbanización los pinos mz b lt 3');
      expect(direccionParaMapa('Asoc. Los Jardines Mz C'),
          'Asociación Los Jardines Mz C');
    });

    test('quita N° y referencias', () {
      expect(direccionParaMapa('Av. Perú N° 456'), 'Av. Perú 456');
      expect(direccionParaMapa('Jr. Sol Nro. 78 (frente al parque)'),
          'Jr. Sol 78');
      expect(direccionParaMapa('Av. Mar 10 ref. a dos cuadras del mercado'),
          'Av. Mar 10');
    });

    test('no rompe palabras que empiezan igual', () {
      expect(direccionParaMapa('Av. Intihuatana 300'), 'Av. Intihuatana 300');
      expect(direccionParaMapa('Calle Pisos Altos 5'), 'Calle Pisos Altos 5');
      expect(direccionParaMapa('Calle Urbano 5'), 'Calle Urbano 5');
    });

    test('dirección vacía tras limpiar devuelve la original', () {
      expect(direccionParaMapa('Dpto. 402'), 'Dpto. 402');
    });
  });
}
