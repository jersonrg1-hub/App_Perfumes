import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/ventas/providers/shalom_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final store = ClaveShalomStore();

  test('sin dato sugiere 0240', () async {
    expect(await store.sugerida(hoy: DateTime(2026, 12, 14)), '0240');
  });

  test('recuerda la de ayer y alterna', () async {
    await store.recordar('0240', hoy: DateTime(2026, 12, 13, 20));
    expect(await store.sugerida(hoy: DateTime(2026, 12, 14, 9)), '1224');
  });

  test('mismo día repite', () async {
    await store.recordar('1224', hoy: DateTime(2026, 12, 14, 9));
    expect(await store.sugerida(hoy: DateTime(2026, 12, 14, 18)), '1224');
  });
}
