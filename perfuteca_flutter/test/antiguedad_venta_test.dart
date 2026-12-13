import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/antiguedad_venta.dart';

void main() {
  final hoy = DateTime(2026, 12, 13, 22, 30);

  group('diasDesdeVenta', () {
    test('misma fecha → 0', () {
      expect(diasDesdeVenta('2026-12-13', hoy: hoy), 0);
    });

    test('cuenta días calendario, ignora la hora', () {
      expect(diasDesdeVenta('2026-12-12 23:59:00', hoy: hoy), 1);
      expect(diasDesdeVenta('2026-12-05', hoy: hoy), 8);
    });

    test('cruza meses', () {
      expect(diasDesdeVenta('2026-11-28', hoy: hoy), 15);
    });

    test('fecha futura → 0', () {
      expect(diasDesdeVenta('2026-12-20', hoy: hoy), 0);
    });

    test('null o ilegible → null', () {
      expect(diasDesdeVenta(null, hoy: hoy), isNull);
      expect(diasDesdeVenta('ayer', hoy: hoy), isNull);
    });
  });

  group('nivelAntiguedad', () {
    test('límites', () {
      expect(nivelAntiguedad(0), NivelAntiguedad.ideal);
      expect(nivelAntiguedad(3), NivelAntiguedad.ideal);
      expect(nivelAntiguedad(4), NivelAntiguedad.normal);
      expect(nivelAntiguedad(14), NivelAntiguedad.normal);
      expect(nivelAntiguedad(15), NivelAntiguedad.vencido);
    });
  });

  group('textoAntiguedad', () {
    test('hoy / ayer / hace N días', () {
      expect(textoAntiguedad(0), 'hoy');
      expect(textoAntiguedad(1), 'ayer');
      expect(textoAntiguedad(8), 'hace 8 días');
    });
  });
}
