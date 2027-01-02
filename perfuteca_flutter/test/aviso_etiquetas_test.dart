import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/aviso_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

TipoAviso? _aviso(FaseImpresion f, {bool quedan = false, int n = 3}) =>
    avisoAlTerminar(fase: f, quedanPedidos: quedan, etiquetasLote: n);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('qué aviso toca según cómo terminó', () {
    expect(_aviso(FaseImpresion.error), TipoAviso.fallo);
    expect(_aviso(FaseImpresion.error, n: 1), TipoAviso.fallo);
    expect(_aviso(FaseImpresion.terminada, quedan: true), TipoAviso.pedidoListo);
    expect(_aviso(FaseImpresion.terminada), TipoAviso.loteListo);
    expect(_aviso(FaseImpresion.terminada, n: 1), isNull);
    expect(_aviso(FaseImpresion.inactiva), isNull);
  });

  test('cada aviso vibra distinto', () {
    final patrones = {for (final t in TipoAviso.values) patronAviso(t).join(',')};
    expect(patrones.length, TipoAviso.values.length);
  });

  test('avisos prendidos por defecto; apagarlos se guarda', () async {
    final c = ProviderContainer();
    expect(await c.read(avisosEtiquetasActivosProvider.future), isTrue);
    await c.read(avisosEtiquetasActivosProvider.notifier).cambiar(false);
    final c2 = ProviderContainer();
    expect(await c2.read(avisosEtiquetasActivosProvider.future), isFalse);
  });
}
