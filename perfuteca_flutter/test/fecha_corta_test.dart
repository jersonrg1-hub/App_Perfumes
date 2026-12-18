import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/fecha_corta.dart';

void main() {
  test('fechaCorta: dd/mm, o el texto original si no se lee', () {
    expect(fechaCorta('2026-03-05'), '05/03');
    expect(fechaCorta('2026-12-17 14:30:00'), '17/12');
    expect(fechaCorta('ayer'), 'ayer');
    expect(fechaCorta(null), '—');
  });

  test('cuandoConHora: hoy / ayer / dd/mm', () {
    final ahora = DateTime(2026, 12, 17, 9);
    expect(cuandoConHora(DateTime(2026, 12, 17, 8, 5), ahora), 'hoy 08:05');
    expect(cuandoConHora(DateTime(2026, 12, 16, 23, 59), ahora), 'ayer 23:59');
    expect(cuandoConHora(DateTime(2026, 12, 1, 16, 30), ahora), '01/12 16:30');
  });
}
