import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/agradecer_cuando.dart';
import 'package:perfuteca/features/ventas/providers/agradecer_shalom_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('aplicar suma recogidas, reemplaza en camino y poda', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(revisionShalomProvider.notifier);
    await c.read(revisionShalomProvider.future);

    await n.aplicar(
      const ResultadoRevisionShalom(recogidas: {'A'}, enCamino: {'B', 'C'}),
      vigentes: {'A', 'B', 'C', 'D'},
      ahora: DateTime(2026, 12, 17, 16, 30),
    );
    await n.aplicar(
      const ResultadoRevisionShalom(recogidas: {'B'}, enCamino: {'D'}),
      // A ya se agradeció (salió de la lista): se poda.
      vigentes: {'B', 'C', 'D'},
    );

    final r = c.read(revisionShalomProvider).requireValue;
    expect(r.recogidas, {'B'});
    expect(r.enCamino, {'D'});
  });

  test('marcarRecogido y persistencia entre arranques', () async {
    final c = ProviderContainer();
    final n = c.read(revisionShalomProvider.notifier);
    await c.read(revisionShalomProvider.future);
    await n.aplicar(
      const ResultadoRevisionShalom(enCamino: {'X'}),
      vigentes: {'X', 'id:V9'},
      ahora: DateTime(2026, 12, 17, 9),
    );
    await n.marcarRecogido('id:V9', vigentes: {'X', 'id:V9'});
    c.dispose();

    final c2 = ProviderContainer();
    addTearDown(c2.dispose);
    final r = await c2.read(revisionShalomProvider.future);
    expect(r.recogidas, {'id:V9'});
    expect(r.enCamino, {'X'});
    expect(r.ultima, DateTime(2026, 12, 17, 9));
  });

  test('recuerda el día en que se vio recogida cada orden', () async {
    final c = ProviderContainer();
    final n = c.read(revisionShalomProvider.notifier);
    await c.read(revisionShalomProvider.future);
    await n.aplicar(
      const ResultadoRevisionShalom(recogidas: {'A'}),
      vigentes: {'A', 'B'},
      ahora: DateTime(2026, 12, 15, 10),
    );
    // Revisar otra vez no cambia el día de A.
    await n.aplicar(
      const ResultadoRevisionShalom(recogidas: {'A', 'B'}),
      vigentes: {'A', 'B'},
      ahora: DateTime(2026, 12, 17, 10),
    );
    c.dispose();

    final c2 = ProviderContainer();
    addTearDown(c2.dispose);
    final r = await c2.read(revisionShalomProvider.future);
    expect(r.recogidaEl, {
      'A': DateTime(2026, 12, 15),
      'B': DateTime(2026, 12, 17),
    });
  });

  test('recogidas guardadas antes sin día: toman el de la última revisión',
      () async {
    SharedPreferences.setMockInitialValues({
      'agradecer_shalom_recogidas': ['A'],
      'agradecer_shalom_ultima': '2026-12-16T18:00:00.000',
    });
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final r = await c.read(revisionShalomProvider.future);
    expect(r.recogidas, {'A'});
    expect(r.recogidaEl, {'A': DateTime(2026, 12, 16)});
  });

  test('ya migrado: una recogida sin día no toma el de una revisión posterior',
      () async {
    SharedPreferences.setMockInitialValues({
      'agradecer_shalom_recogidas': ['A', 'B'],
      'agradecer_shalom_recogida_el': ['A|2026-12-15'],
      'agradecer_shalom_ultima': '2026-12-17T18:00:00.000',
    });
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final r = await c.read(revisionShalomProvider.future);
    expect(r.recogidaEl, {'A': DateTime(2026, 12, 15)});
  });
}
