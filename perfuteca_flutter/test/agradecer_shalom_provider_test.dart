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
}
