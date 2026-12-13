import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart';

Map<String, dynamic> _data({double? aFecha, double completa = 400}) => {
      'semanal': [
        {'fecha': '2026-06-15', 'ordenes': 2, 'total': 60.0, 'ml': 10},
        {'fecha': '2026-06-16', 'ordenes': 1, 'total': 40.0, 'ml': 5},
      ],
      'semana_anterior_total': completa,
      if (aFecha != null) 'semana_anterior_a_fecha_total': aFecha,
    };

void main() {
  // Miércoles 17 jun 2026, media tarde.
  final ahora = DateTime(2026, 6, 17, 15, 30);

  test('compara contra la semana anterior a la misma fecha si viene', () {
    final s = semanaStatFromJson(_data(aFecha: 80), ahora);
    expect(s.total, 100);
    expect(s.totalSemanaAnterior, 80);
    expect(s.variacionSemana, closeTo(25, 0.001));
  });

  test('backend viejo sin a_fecha cae a la semana anterior completa', () {
    final s = semanaStatFromJson(_data(), ahora);
    expect(s.totalSemanaAnterior, 400);
    expect(s.variacionSemana, closeTo(-75, 0.001));
  });

  test('hoy, inicio y fin salen de la fecha de cálculo', () {
    final s = semanaStatFromJson(_data(), ahora);
    expect(s.hoy, DateTime(2026, 6, 17));
    expect(s.inicio, DateTime(2026, 6, 15));
    expect(s.fin, DateTime(2026, 6, 21));
    expect(s.numOrdenes, 3);
    expect(s.totalMl, 15);
  });
}
