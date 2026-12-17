import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:perfuteca/features/ventas/screens/historial_screen.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/venta.dart';

OrdenAgrupada _orden(String id, String? estado, List<double> precios) =>
    OrdenAgrupada(
      idCompra: id,
      items: [
        for (final p in precios)
          VentaResponse(idCompra: id, estado: estado, precioCobrado: p),
      ],
    );

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  group('etiquetaFechaHistorial', () {
    final hoy = DateTime(2026, 12, 17, 15, 30);

    test('hoy y ayer', () {
      expect(etiquetaFechaHistorial('2026-12-17', hoy), 'Hoy');
      expect(etiquetaFechaHistorial('2026-12-16', hoy), 'Ayer');
    });

    test('mismo año: día de semana, día y mes sin punto', () {
      expect(etiquetaFechaHistorial('2026-12-15', hoy), 'mar 15 dic');
    });

    test('otro año lleva el año', () {
      expect(etiquetaFechaHistorial('2025-12-15', hoy), 'lun 15 dic 2025');
    });

    test('ayer cruzando de año', () {
      expect(
        etiquetaFechaHistorial('2026-12-31', DateTime(2027, 1, 1)),
        'Ayer',
      );
    });

    test('texto ilegible se muestra tal cual', () {
      expect(etiquetaFechaHistorial('Sin fecha', hoy), 'Sin fecha');
    });
  });

  group('totalDiaHistorial', () {
    test('las anuladas no suman', () {
      final ordenes = [
        _orden('1', 'entregado', [50, 30]),
        _orden('2', 'Anulado', [100]),
        _orden('3', null, [20]),
      ];
      expect(totalDiaHistorial(ordenes), 100);
    });
  });
}
