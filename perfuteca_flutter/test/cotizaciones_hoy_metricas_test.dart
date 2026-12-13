import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/ventas/providers/cotizaciones_hoy_provider.dart';
import 'package:perfuteca/features/ventas/screens/cotizaciones_hoy_screen.dart';
import 'package:perfuteca/models/cotizacion.dart';

CotizacionResponse _c(double total, String? estado) => CotizacionResponse(
      idCotizacion: 'C-$total-$estado',
      total: total,
      estado: estado,
    );

void main() {
  group('MetricasHoy.from', () {
    final hoy = [
      _c(100, 'Aceptada'),
      _c(50, 'aceptado'),
      _c(80, 'Pendiente'),
      _c(30, null),
    ];

    test('vendido solo suma convertidas; cotizado suma todo', () {
      final m = MetricasHoy.from(hoy);
      expect(m.vendido, 150);
      expect(m.cotizado, 260);
    });

    test('cuenta pendientes y convertidas', () {
      final m = MetricasHoy.from(hoy);
      expect(m.cantidad, 4);
      expect(m.convertidas, 2);
      expect(m.pendientes, 2);
    });

    test('conversión y ticket promedio', () {
      final m = MetricasHoy.from(hoy);
      expect(m.tasaConversion, closeTo(0.5, 1e-9));
      expect(m.ticketPromedio, 75);
    });

    test('sin cotizaciones no divide por cero', () {
      final m = MetricasHoy.from(const []);
      expect(m.tasaConversion, 0);
      expect(m.ticketPromedio, 0);
    });

    test('vendidoAyer: null sin datos de ayer, suma convertidas si hay', () {
      expect(MetricasHoy.from(hoy).vendidoAyer, isNull);
      final m = MetricasHoy.from(hoy,
          ayer: [_c(40, 'Aceptada'), _c(10, 'Pendiente')]);
      expect(m.vendidoAyer, 40);
    });
  });

  testWidgets('MetricasHoyGrid muestra vendido, contadores y secundarios',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MetricasHoyGrid(
            metricas: MetricasHoy.from(
              [
                _c(100, 'Aceptada'),
                _c(148, 'Aceptada'),
                _c(80, 'Pendiente'),
              ],
              ayer: [_c(120, 'Aceptada')],
            ),
          ),
        ),
      ),
    );

    // Deja correr el count-up hasta el final
    await tester.pumpAndSettle();

    for (final k in [
      'metrica-vendido',
      'metrica-pendientes',
      'metrica-convertidas',
      'metrica-cotizado',
      'metrica-conversion',
      'metrica-ticket',
      'metrica-ayer',
    ]) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }

    expect(find.text('S/ 248.00'), findsOneWidget); // vendido
    expect(find.text('S/ 328.00'), findsOneWidget); // cotizado
    expect(find.text('2/3 · 67%'), findsOneWidget);
    expect(find.text('S/ 124.00'), findsOneWidget); // ticket
    expect(find.text('Ayer S/ 120.00'), findsOneWidget);
    expect(find.byIcon(Icons.trending_up_rounded), findsOneWidget);
  });

  testWidgets('sin datos de ayer no muestra la comparación', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MetricasHoyGrid(metricas: MetricasHoy.from([_c(10, 'Pendiente')])),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('metrica-ayer')), findsNothing);
    expect(find.text('—'), findsOneWidget); // ticket sin ventas
  });
}
