import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_impresas_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('marcar guarda y sobrevive a un contenedor nuevo', () async {
    final c = ProviderContainer();
    await c.read(etiquetasImpresasProvider.future);
    await c.read(etiquetasImpresasProvider.notifier).marcar('A');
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
}
