import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart';

TopPerfume _tp(String n, {int ml = 0, double soles = 0, int cant = 0}) =>
    TopPerfume(nombre: n, marca: '', totalMl: ml, totalSoles: soles, cantidad: cant);

Map<String, dynamic> _p(String id, {int ml = 5, double soles = 10, int cant = 1}) =>
    {'id_perfume': id, 'total_ml': ml, 'total_soles': soles, 'cantidad': cant};

void main() {
  group('variacionPct', () {
    test('subida', () => expect(variacionPct(120, 100), closeTo(20, 1e-9)));
    test('bajada', () => expect(variacionPct(80, 100), closeTo(-20, 1e-9)));
    test('sin base → null', () => expect(variacionPct(50, 0), isNull));
  });

  group('proyeccionMes', () {
    test('día 15 de un mes de 30', () {
      expect(proyeccionMes(300, DateTime(2026, 11, 15)), closeTo(600, 1e-9));
    });
    test('día 2 → null', () {
      expect(proyeccionMes(300, DateTime(2026, 11, 2)), isNull);
    });
    test('febrero usa 28 días', () {
      expect(proyeccionMes(140, DateTime(2027, 2, 14)), closeTo(280, 1e-9));
    });
  });

  group('mesAnteriorClave', () {
    test('mismo año', () => expect(mesAnteriorClave('2026-11'), '2026-10'));
    test('cambio de año', () => expect(mesAnteriorClave('2026-01'), '2025-12'));
  });

  group('ordenarTop', () {
    final lista = [
      _tp('A', ml: 10, soles: 50, cant: 1),
      _tp('B', ml: 30, soles: 20, cant: 3),
      _tp('C', ml: 20, soles: 90, cant: 2),
    ];
    List<String> nombres(List<TopPerfume> l) => l.map((e) => e.nombre).toList();

    test('volumen = ml', () {
      expect(nombres(ordenarTop(lista, TopOrden.volumen)), ['B', 'C', 'A']);
    });
    test('soles', () {
      expect(nombres(ordenarTop(lista, TopOrden.soles)), ['C', 'A', 'B']);
    });
    test('completos por frascos', () {
      final l = [
        _tp('X', ml: 200, cant: 1),
        _tp('Y', ml: 100, cant: 2),
      ];
      expect(nombres(ordenarTop(l, TopOrden.volumen, completos: true)), ['Y', 'X']);
    });
    test('no muta la lista original', () {
      ordenarTop(lista, TopOrden.soles);
      expect(nombres(lista), ['A', 'B', 'C']);
    });
  });

  group('historicoPeriodoDesdeJson', () {
    final data = <String, dynamic>{
      'tamanios_total':      [{'ml': 5, 'cantidad': 3, 'total': 45.0}],
      'tipos_envio_total':   [{'tipo': 'Shalom', 'cantidad': 2, 'total': 40.0}],
      'top_perfumes':        [_p('1'), _p('2', ml: 100)],
      'top_decants_total':   [_p('1')],
      'top_completos_total': [_p('2', ml: 100)],
      'ranking_distritos':   [{'nombre': 'Surco', 'pedidos': 2, 'total_soles': 40.0}],
      'por_mes': [
        {
          'clave': '2026-11',
          'tamanios':      [{'ml': 2, 'cantidad': 1, 'total': 8.0}],
          'tipos_envio':   [],
          'top_perfumes':  [_p('3')],
          'top_decants':   [_p('3')],
          'top_completos': [],
          'distritos':     [{'nombre': 'Miraflores', 'pedidos': 1, 'total_soles': 8.0}],
        },
      ],
    };

    test("'todo' lee los totales", () {
      final r = historicoPeriodoDesdeJson(data, 'todo', {});
      expect(r.desgloseTamanio.single.label, '5 ml');
      expect(r.desgloseEnvio.single.label, 'Shalom');
      expect(r.topDecants.single.nombre, 'Perfume #1');
      expect(r.topCompletos.single.nombre, 'Perfume #2');
      expect(r.topTodos.length, 2);
      expect(r.distritos.single.nombre, 'Surco');
    });

    test('un mes lee su entrada de por_mes', () {
      final r = historicoPeriodoDesdeJson(data, '2026-11', {});
      expect(r.desgloseTamanio.single.label, '2 ml');
      expect(r.desgloseEnvio, isEmpty);
      expect(r.topDecants.single.nombre, 'Perfume #3');
      expect(r.topCompletos, isEmpty);
      expect(r.distritos.single.nombre, 'Miraflores');
    });

    test('mes inexistente → listas vacías', () {
      final r = historicoPeriodoDesdeJson(data, '2020-01', {});
      expect(r.desgloseTamanio, isEmpty);
      expect(r.topDecants, isEmpty);
      expect(r.topTodos, isEmpty);
      expect(r.distritos, isEmpty);
    });

    test("'todo' con backend viejo cae a top_perfumes como decants", () {
      final viejo = Map<String, dynamic>.from(data)
        ..remove('top_decants_total')
        ..remove('top_completos_total');
      final r = historicoPeriodoDesdeJson(viejo, 'todo', {});
      expect(r.topDecants.length, 2);
      expect(r.topCompletos, isEmpty);
    });
  });
}
