// La tarjeta del catálogo no debe cortar ni desbordar los chips de ml con
// un nombre de 2 líneas (pasaba en el celular con la parte de texto a
// proporción fija).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/models/app_config_model.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/repositories/config_repository.dart';
import 'package:perfuteca/widgets/perfume/perfume_card.dart';

void main() {
  // Ancho de una columna del catálogo en un celular de 384 dp (3 columnas)
  // y la proporción del grid del catálogo (0.56) y de Marcas/Notas (0.62).
  for (final (escala, proporcion) in [(1.0, 0.56), (1.0, 0.62), (1.3, 0.56)]) {
    testWidgets('nombre largo, letra x$escala, proporción $proporcion: sin desborde',
        (tester) async {
      const ancho = 115.0;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appConfigProvider.overrideWith((ref) async => AppConfigModel.defaults()),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(escala)),
            child: Center(
              child: SizedBox(
                width: ancho,
                height: ancho / proporcion,
                child: const PerfumeCard(
                  perfume: Perfume(
                    idPerfume: 'P1',
                    marca: 'Oscar de la Renta',
                    nombre: 'Alien Goddess Supraflorale Intense Edición Limitada',
                    precio2ml: 21.9,
                    precio5ml: 45.9,
                    precio10ml: 85.9,
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Los 3 chips se ven enteros dentro de la tarjeta.
      final tarjeta = tester.getRect(find.byType(PerfumeCard));
      for (final ml in ['2ml', '5ml', '10ml']) {
        final chip = tester.getRect(find.text(ml));
        expect(chip.bottom, lessThanOrEqualTo(tarjeta.bottom), reason: ml);
      }
    });
  }
}
