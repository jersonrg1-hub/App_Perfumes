import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart';
import 'package:perfuteca/models/perfume.dart';

Map<String, dynamic> _data({
  double totalHoy = 0,
  double totalMes = 0,
  double totalMesPasado = 0,
  Map<String, dynamic>? aFecha,
  Map<String, dynamic>? pendientesPorEnvio,
}) =>
    {
      'hoy': {'ventas': totalHoy > 0 ? 1 : 0, 'total': totalHoy, 'ml': 0},
      'mes': {'ventas': 5, 'total': totalMes, 'ml': 0},
      'mes_pasado': {'ventas': 10, 'total': totalMesPasado},
      if (aFecha != null) 'mes_pasado_a_fecha': aFecha,
      'pendientes': 3,
      if (pendientesPorEnvio != null) 'pendientes_por_envio': pendientesPorEnvio,
      'top_decants': [
        {'id_perfume': '7.0', 'total_ml': 10, 'total_soles': 40.0, 'cantidad': 2},
      ],
      'top_completos': [],
    };

void main() {
  final hoy = DateTime(2026, 6, 11);

  test('variación del mes usa mes pasado a la misma fecha si viene', () {
    final s = resumenStatsFromJson(
      _data(
        totalMes: 150,
        totalMesPasado: 400,
        aFecha: {'ventas': 4, 'total': 100.0},
      ),
      const {},
      hoy,
    );
    expect(s.comparaAFecha, isTrue);
    expect(s.totalMesComparable, 100);
    expect(s.variacionMes, closeTo(50, 0.001));
  });

  test('sin mes_pasado_a_fecha (backend viejo) cae al mes completo', () {
    final s = resumenStatsFromJson(
      _data(totalMes: 200, totalMesPasado: 400),
      const {},
      hoy,
    );
    expect(s.comparaAFecha, isFalse);
    expect(s.totalMesComparable, 400);
    expect(s.variacionMes, closeTo(-50, 0.001));
  });

  test('promedio diario excluye el día en curso', () {
    // día 11: 10 días previos con 200 → promedio 20
    final s = resumenStatsFromJson(
      _data(totalHoy: 30, totalMes: 230),
      const {},
      hoy,
    );
    expect(s.promedioDiarioMes, closeTo(20, 0.001));
    expect(s.variacionHoyVsPromedio, closeTo(50, 0.001));
  });

  test('día 1 del mes no tiene promedio', () {
    final s = resumenStatsFromJson(
      _data(totalHoy: 30, totalMes: 30),
      const {},
      DateTime(2026, 6, 1),
    );
    expect(s.promedioDiarioMes, isNull);
    expect(s.variacionHoyVsPromedio, isNull);
  });

  test('pendientes por envío y id normalizado del top', () {
    final s = resumenStatsFromJson(
      _data(pendientesPorEnvio: {'Motorizado': 2, 'Shalom': 1}),
      const {'7': Perfume(idPerfume: '7', marca: 'Lattafa', nombre: 'Asad')},
      hoy,
    );
    expect(s.pendientesPorEnvio, {'Motorizado': 2, 'Shalom': 1});
    expect(s.masVendidosDecants.single.idPerfume, '7');
    expect(s.masVendidosDecants.single.nombre, 'Asad');
  });

  test('perfume fuera del catálogo no es navegable', () {
    final s = resumenStatsFromJson(_data(), const {}, hoy);
    expect(s.masVendidosDecants.single.idPerfume, isEmpty);
  });

  test('semana: mejor día', () {
    final sem = SemanaStat(
      total: 0, totalMl: 0, numOrdenes: 0,
      inicio: DateTime(2026, 6, 8), fin: DateTime(2026, 6, 14),
      totalSemanaAnterior: 0,
      hoy: DateTime(2026, 6, 10),
      porDia: [
        DiaStat(fecha: DateTime(2026, 6, 8), numOrdenes: 1, total: 10),
        DiaStat(fecha: DateTime(2026, 6, 9), numOrdenes: 2, total: 50),
        DiaStat(fecha: DateTime(2026, 6, 10), numOrdenes: 1, total: 20),
      ],
    );
    expect(sem.mejorDiaIdx, 1);
    final vacia = SemanaStat(
      total: 0, totalMl: 0, numOrdenes: 0,
      inicio: DateTime(2026, 6, 8), fin: DateTime(2026, 6, 14),
      totalSemanaAnterior: 0, porDia: const [],
      hoy: DateTime(2026, 6, 10),
    );
    expect(vacia.mejorDiaIdx, isNull);
  });
}
