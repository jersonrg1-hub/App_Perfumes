import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:perfuteca/features/ventas/screens/pendientes_screen.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');

Future<void> _pump(WidgetTester tester, Map<String, Perfume> perfumes) async {
  final orden = OrdenAgrupada(idCompra: 'C1', items: const [
    VentaResponse(idCompra: 'C1', idPerfume: '12.0', mlVendido: 5, filaSheet: 2),
    VentaResponse(idCompra: 'C1', idPerfume: '12', mlVendido: 10, filaSheet: 3),
    VentaResponse(idCompra: 'C1', idPerfume: '999', mlVendido: 5, filaSheet: 4),
  ]);
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: OrdenAgrupadaCard(orden: orden, perfumesMap: perfumes),
        ),
      ),
    ),
  ));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('el botón cuenta un frasco por ítem en catálogo', (tester) async {
    await _pump(tester, {'12': _yara});
    expect(find.text('Etiquetas (2)'), findsOneWidget);
  });

  testWidgets('sin perfumes en catálogo no hay botón', (tester) async {
    await _pump(tester, {});
    expect(find.textContaining('Etiquetas ('), findsNothing);
  });

  testWidgets('con catálogo cargado pero ningún perfume del pedido, lo avisa', (tester) async {
    await _pump(tester, {'50': const Perfume(idPerfume: '50', marca: 'X', nombre: 'Otro')});
    expect(find.textContaining('Etiquetas ('), findsNothing);
    expect(find.textContaining('Sin etiquetas'), findsOneWidget);
  });

  testWidgets('con catálogo aún vacío no avisa nada', (tester) async {
    await _pump(tester, {});
    expect(find.textContaining('Sin etiquetas'), findsNothing);
  });

  testWidgets('pedido ya impreso: chip y "Reimprimir etiquetas"', (tester) async {
    SharedPreferences.setMockInitialValues({'etiquetas_impresas': ['C1']});
    await _pump(tester, {'12': _yara});
    await tester.pumpAndSettle();
    expect(find.text('Etiquetas impresas'), findsOneWidget);
    expect(find.text('Reimprimir etiquetas (2)'), findsOneWidget);
  });

  testWidgets('con un solo frasco impreso no se muestra "Etiquetas impresas"', (tester) async {
    SharedPreferences.setMockInitialValues({'etiquetas_impresas': ['C1#2']});
    await _pump(tester, {'12': _yara});
    await tester.pumpAndSettle();
    expect(find.text('Etiquetas impresas'), findsNothing);
    expect(find.text('Etiquetas (2)'), findsOneWidget);
  });

  testWidgets('con todos sus frascos impresos: chip y "Reimprimir"', (tester) async {
    SharedPreferences.setMockInitialValues({'etiquetas_impresas': ['C1#2', 'C1#3']});
    await _pump(tester, {'12': _yara});
    await tester.pumpAndSettle();
    expect(find.text('Etiquetas impresas'), findsOneWidget);
    expect(find.text('Reimprimir etiquetas (2)'), findsOneWidget);
  });
}
