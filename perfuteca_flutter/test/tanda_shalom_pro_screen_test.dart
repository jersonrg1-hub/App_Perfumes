// Pantalla de la tanda Shalom Pro: se arma con los envíos, propone la
// clave, guarda todos y pasa a "Enviar". Guardado con doble; datos inventados.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/features/ventas/providers/shalom_provider.dart';
import 'package:perfuteca/features/ventas/screens/tanda_shalom_pro_screen.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EnvioFalso extends EnvioShalomNotifier {
  final claves = <String>[];

  @override
  Future<String?> guardar({
    required OrdenAgrupada orden,
    required String nroOrden,
    required String codigo,
    required String clave,
    String? fotoNueva,
    bool permitirRepetida = false,
  }) async {
    claves.add(clave);
    return null;
  }
}

OrdenAgrupada _venta(String id, String comprador) =>
    OrdenAgrupada(idCompra: id, items: [
      VentaResponse(idCompra: id, comprador: comprador, tipoEnvio: 'Shalom'),
    ]);

void main() {
  testWidgets('guarda todos con la clave sugerida y pasa a Enviar',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final envio = _EnvioFalso();
    await tester.pumpWidget(ProviderScope(
      overrides: [envioShalomProvider.overrideWith(() => envio)],
      child: MaterialApp(
        home: TandaShalomProScreen(propuestas: [
          PropuestaShalomPro(
            const EnvioShalomPro(
              orden: '123456781',
              codigo: 'K7P3',
              nombre: 'Ana',
              destino: 'Av Uno / Lima / Lima / Comas',
            ),
            _venta('V1', 'Ana Pérez'),
            probable: true,
          ),
          PropuestaShalomPro(
            const EnvioShalomPro(orden: '223400001', codigo: 'W3DJ', nombre: 'Rosa'),
            _venta('V2', 'Rosa Díaz'),
            probable: true,
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('2 envíos de Shalom Pro'), findsOneWidget);
    expect(find.text('Av Uno — Comas, Lima'), findsOneWidget);
    expect(find.text('0240'), findsOneWidget); // clave sugerida sin historial

    await tester.tap(find.text('Guardar los 2 envíos'));
    await tester.pumpAndSettle();

    expect(envio.claves, ['0240', '0240']);
    expect(find.text('Enviar'), findsNWidgets(2));
    // Ya guardada con esa clave: no se puede cambiar.
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
  });
}
