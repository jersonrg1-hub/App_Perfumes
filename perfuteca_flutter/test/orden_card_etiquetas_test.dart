import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:perfuteca/features/ventas/screens/pendientes_screen.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/models/venta.dart';

const _yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');

Future<void> _pump(WidgetTester tester, Map<String, Perfume> perfumes) async {
  final orden = OrdenAgrupada(idCompra: 'C1', items: const [
    VentaResponse(idCompra: 'C1', idPerfume: '12.0', mlVendido: 5),
    VentaResponse(idCompra: 'C1', idPerfume: '12', mlVendido: 10),
    VentaResponse(idCompra: 'C1', idPerfume: '999', mlVendido: 5),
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
}
