import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/models/cesta_parseada.dart';
import 'package:perfuteca/models/perfume.dart';

const _sauvage = Perfume(idPerfume: 'P001', marca: 'Dior', nombre: 'Sauvage');
const _sauvageOtro =
    Perfume(idPerfume: 'P009', marca: 'Imitación', nombre: 'Sauvage');
const _aqua = Perfume(idPerfume: 'P002', marca: 'Bvlgari', nombre: 'Aqva Pour Homme');

void main() {
  group('quitarIdTag / lineasCotizacion', () {
    test('quita el sufijo [#ID]', () {
      expect(quitarIdTag('Dior Sauvage 5ml S/25.00 [#P001]'),
          'Dior Sauvage 5ml S/25.00');
    });

    test('separa por " | " y descarta vacíos', () {
      expect(
        lineasCotizacion('Dior Sauvage 2ml S/10.00 [#P001] |  | Bvlgari Aqva 5ml S/20.00'),
        ['Dior Sauvage 2ml S/10.00', 'Bvlgari Aqva 5ml S/20.00'],
      );
      expect(lineasCotizacion(null), isEmpty);
    });
  });

  group('parsearCesta', () {
    test('match exacto por ID embebido aunque el nombre sea ambiguo', () {
      final r = parsearCesta('Dior Sauvage 5ml S/25.00 [#P001]',
          [_sauvage, _sauvageOtro], 'Yape');
      expect(r.completa, isTrue);
      expect(r.items.single.perfume.idPerfume, 'P001');
      expect(r.items.single.ml, 5);
      expect(r.items.single.precio, 25.0);
      expect(r.items.single.metodo, 'Yape');
      expect(r.items.single.esCompleto, isFalse);
    });

    test('legado sin ID: match por "marca nombre"', () {
      final r = parsearCesta('Dior Sauvage 2ml S/10.00', [_sauvage, _sauvageOtro], 'Plin');
      expect(r.completa, isTrue);
      expect(r.items.single.perfume.idPerfume, 'P001');
    });

    test('nombre solo ambiguo entre marcas → fallo, no adivina', () {
      final r = parsearCesta('Sauvage 2ml S/10.00', [_sauvage, _sauvageOtro], 'Yape');
      expect(r.items, isEmpty);
      expect(r.fallos, 1);
      expect(r.completa, isFalse);
    });

    test('frasco completo (ml distinto de 2/5/10) marca esCompleto', () {
      final r = parsearCesta('Bvlgari Aqva Pour Homme 100ml S/250.00 [#P002]', [_aqua], 'Yape');
      expect(r.items.single.esCompleto, isTrue);
    });

    test('línea mal formada cuenta como fallo', () {
      final r = parsearCesta('basura | Dior Sauvage 5ml S/25.00 [#P001]', [_sauvage], 'Yape');
      expect(r.items.length, 1);
      expect(r.fallos, 1);
    });

    test('texto vacío → cesta vacía sin fallos', () {
      final r = parsearCesta('', [_sauvage], 'Yape');
      expect(r.items, isEmpty);
      expect(r.completa, isTrue);
    });
  });
}
