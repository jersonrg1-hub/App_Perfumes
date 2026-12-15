// Tanda Shalom Pro: agencia para el mensaje y emparejar fotos de vouchers
// con los envíos. Datos inventados (repo público).

import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/core/utils/tanda_shalom_pro.dart';

void main() {
  group('agenciaDeShalomPro', () {
    test('4 partes: agencia — distrito, departamento (sin repetir)', () {
      expect(agenciaDeShalomPro('Av Univ. Retablo / Lima / Lima / Comas'),
          'Av Univ. Retablo — Comas, Lima');
    });

    test('3 partes', () {
      expect(agenciaDeShalomPro('Jr Leoncio Prado / San Martin / Tarapoto'),
          'Jr Leoncio Prado — Tarapoto, San Martin');
    });

    test('2 partes', () {
      expect(agenciaDeShalomPro('Av Lima / Arequipa'), 'Av Lima — Arequipa');
    });

    test('1 parte', () {
      expect(agenciaDeShalomPro('Tumbes Puyango'), 'Tumbes Puyango');
    });

    test('vacío → null', () {
      expect(agenciaDeShalomPro(''), isNull);
      expect(agenciaDeShalomPro(' / '), isNull);
    });

    test('distrito igual al departamento sale una vez', () {
      expect(agenciaDeShalomPro('Av Uno / Tumbes / Tumbes / Tumbes'),
          'Av Uno — Tumbes');
    });

    test('espacios de sobra', () {
      expect(agenciaDeShalomPro('  Av Uno  /  Cusco /Cusco/ Santiago '),
          'Av Uno — Santiago, Cusco');
    });
  });

  group('emparejarFotos', () {
    const envios = [
      EnvioShalomPro(orden: '123456781', codigo: 'K7P3'),
      EnvioShalomPro(orden: '123456782', codigo: 'MN9C'),
      EnvioShalomPro(orden: '223400001', codigo: 'W3DJ'),
    ];

    FotoLeida foto(String ruta,
            {String orden = '', String parcial = '', String codigo = ''}) =>
        (
          ruta: ruta,
          lectura: ComprobanteShalom(
            orden: orden,
            ordenParcial: parcial,
            codigo: codigo,
          ),
        );

    test('orden exacta', () {
      final r = emparejarFotos([foto('a', orden: '223400001')], envios);
      expect(r.asignadas, {'223400001': 'a'});
      expect(r.sinUbicar, isEmpty);
    });

    test('un dígito mal leído', () {
      final r = emparejarFotos([foto('a', orden: '223408001')], envios);
      expect(r.asignadas, {'223400001': 'a'});
    });

    test('orden exacta gana a una a un dígito de otra', () {
      // 111111112 está a 1 dígito de las dos: la exacta decide.
      const dos = [
        EnvioShalomPro(orden: '111111111', codigo: 'K7P3'),
        EnvioShalomPro(orden: '111111112', codigo: 'MN9C'),
      ];
      final r = emparejarFotos([foto('a', orden: '111111112')], dos);
      expect(r.asignadas, {'111111112': 'a'});
    });

    test('a un dígito pero con otro código: es otro voucher, sin ubicar', () {
      // Órdenes del mismo día difieren en las últimas cifras: un voucher
      // de un envío que no está en la tanda no debe ir con la clienta más
      // parecida.
      final r = emparejarFotos(
          [foto('a', orden: '223400007', codigo: 'HCWM')], envios);
      expect(r.asignadas, isEmpty);
      expect(r.sinUbicar, ['a']);
    });

    test('a un dígito con el mismo código: es este envío mal leído', () {
      final r = emparejarFotos(
          [foto('a', orden: '223400007', codigo: 'W3DJ')], envios);
      expect(r.asignadas, {'223400001': 'a'});
    });

    FotoLeida confirmada(String orden, String codigo) => (
          ruta: 'a',
          lectura: ComprobanteShalom(
              orden: orden, ordenConfirmada: true, codigo: codigo),
        );

    test('orden confirmada que no está y sin código que la respalde: sin ubicar',
        () {
      expect(emparejarFotos([confirmada('223400007', '')], envios).sinUbicar,
          ['a']);
      expect(
          emparejarFotos([confirmada('223400007', 'HCWM')], envios).sinUbicar,
          ['a']);
    });

    test('orden confirmada pero mal leída en las dos pasadas: el código decide',
        () {
      // El OCR repite el mismo error en las dos lecturas y lo "confirma".
      final r = emparejarFotos([confirmada('223400007', 'W3DJ')], envios);
      expect(r.asignadas, {'223400001': 'a'});
    });

    test('orden confirmada lejos de todas: el código solo no basta', () {
      final r = emparejarFotos([confirmada('987654321', 'W3DJ')], envios);
      expect(r.sinUbicar, ['a']);
    });

    test('parcial con otro código: sin ubicar', () {
      final r = emparejarFotos(
          [foto('a', parcial: '22340000', codigo: 'HCWM')], envios);
      expect(r.sinUbicar, ['a']);
    });

    test('orden parcial de 8 dígitos', () {
      final r = emparejarFotos([foto('a', parcial: '22340000')], envios);
      expect(r.asignadas, {'223400001': 'a'});
    });

    test('parcial que calza con dos envíos: busca por código', () {
      final r =
          emparejarFotos([foto('a', parcial: '12345678', codigo: 'K7P3')], envios);
      expect(r.asignadas, {'123456781': 'a'});
    });

    test('parcial que calza con dos y sin código: sin ubicar', () {
      final r = emparejarFotos([foto('a', parcial: '12345678')], envios);
      expect(r.asignadas, isEmpty);
      expect(r.sinUbicar, ['a']);
    });

    test('solo el código', () {
      final r = emparejarFotos([foto('a', codigo: 'MN9C')], envios);
      expect(r.asignadas, {'123456782': 'a'});
    });

    test('dos fotos para el mismo envío: ambas sin ubicar', () {
      final r = emparejarFotos(
        [foto('a', orden: '223400001'), foto('b', codigo: 'W3DJ')],
        envios,
      );
      expect(r.asignadas, isEmpty);
      expect(r.sinUbicar, ['a', 'b']);
    });

    test('lectura vacía: sin ubicar', () {
      final r = emparejarFotos([foto('a')], envios);
      expect(r.sinUbicar, ['a']);
    });

    test('varias fotos, cada una con su envío, en el orden recibido', () {
      final r = emparejarFotos([
        foto('a', orden: '123456782'),
        foto('b', orden: '123456781'),
        foto('c'),
      ], envios);
      expect(r.asignadas, {'123456782': 'a', '123456781': 'b'});
      expect(r.sinUbicar, ['c']);
    });
  });
}
