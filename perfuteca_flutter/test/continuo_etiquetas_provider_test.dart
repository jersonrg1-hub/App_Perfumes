import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/providers/continuo_etiquetas_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('prendido por defecto', () async {
    expect(await ProviderContainer().read(continuoEtiquetasProvider.future), isTrue);
  });

  test('cambiar lo guarda', () async {
    final c = ProviderContainer();
    await c.read(continuoEtiquetasProvider.future);
    await c.read(continuoEtiquetasProvider.notifier).cambiar(false);
    expect(c.read(continuoEtiquetasProvider).value, isFalse);
    expect(await ProviderContainer().read(continuoEtiquetasProvider.future), isFalse);
  });
}
