import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/venta.dart';

VentaResponse _v(String? fecha) => VentaResponse(fecha: fecha);

void main() {
  final desde = DateTime(2026, 12, 1);

  group('fechaMasViejaVentas', () {
    test('ignora fechas nulas o ilegibles', () {
      expect(
        fechaMasViejaVentas([_v('2026-12-10'), _v(null), _v('xx'), _v('2026-12-03')]),
        DateTime(2026, 12, 3),
      );
    });

    test('sin fechas legibles → null', () {
      expect(fechaMasViejaVentas([_v(null)]), isNull);
      expect(fechaMasViejaVentas(const []), isNull);
    });

    test('recorta la hora al día', () {
      expect(fechaMasViejaVentas([_v('2026-12-03 18:30:00')]),
          DateTime(2026, 12, 3));
    });
  });

  group('historialCubreDesde', () {
    test('sin más páginas siempre cubre', () {
      const s = HistorialState(hasMore: false);
      expect(historialCubreDesde(s, desde), isTrue);
    });

    test('todo lo cargado es del período → falta pedir más', () {
      final s = HistorialState(
          ventas: [_v('2026-12-15'), _v('2026-12-01')], hasMore: true);
      expect(historialCubreDesde(s, desde), isFalse);
    });

    test('ya cargó una venta anterior al período → cubre', () {
      final s = HistorialState(
          ventas: [_v('2026-12-15'), _v('2026-11-30')], hasMore: true);
      expect(historialCubreDesde(s, desde), isTrue);
    });

    test('lista vacía con más páginas → falta pedir', () {
      const s = HistorialState(hasMore: true);
      expect(historialCubreDesde(s, desde), isFalse);
    });
  });
}
