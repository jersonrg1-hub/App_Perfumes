import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('marcar guarda y sobrevive a un contenedor nuevo', () async {
    final c = ProviderContainer();
    await c.read(etiquetasImpresasProvider.future);
    await c.read(etiquetasImpresasProvider.notifier).marcar(['A']);
    expect(c.read(etiquetasImpresasProvider).value, {'A'});
    c.dispose();

    final c2 = ProviderContainer();
    expect(await c2.read(etiquetasImpresasProvider.future), {'A'});
  });

  test('podar deja solo los pedidos aún pendientes', () async {
    SharedPreferences.setMockInitialValues({'etiquetas_impresas': ['A', 'B']});
    final c = ProviderContainer();
    await c.read(etiquetasImpresasProvider.notifier).podar({'B', 'C'});
    expect(c.read(etiquetasImpresasProvider).value, {'B'});
    final c2 = ProviderContainer();
    expect(await c2.read(etiquetasImpresasProvider.future), {'B'});
  });

  test('marcar varias claves juntas, y dos seguidas sin esperar no se pisan', () async {
    final c = ProviderContainer();
    await c.read(etiquetasImpresasProvider.future);
    final n = c.read(etiquetasImpresasProvider.notifier);
    await n.marcar(['A#1', 'A#2']);
    final f1 = n.marcar(['B#3']);
    final f2 = n.marcar(['B#4']);
    await Future.wait([f1, f2]);
    expect(c.read(etiquetasImpresasProvider).value, {'A#1', 'A#2', 'B#3', 'B#4'});
  });

  test('podar mira el pedido de cada clave (y conserva claves viejas vigentes)', () async {
    SharedPreferences.setMockInitialValues({
      'etiquetas_impresas': ['A#1', 'B#2', 'C']
    });
    final c = ProviderContainer();
    await c.read(etiquetasImpresasProvider.notifier).podar({'B', 'C'});
    expect(c.read(etiquetasImpresasProvider).value, {'B#2', 'C'});
  });
}
