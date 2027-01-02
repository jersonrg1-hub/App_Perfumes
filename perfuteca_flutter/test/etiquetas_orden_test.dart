import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/models/venta.dart';

void main() {
  test('una etiqueta por frasco; los que no están en el catálogo se cuentan aparte', () {
    const yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');
    final orden = OrdenAgrupada(idCompra: 'C1', items: const [
      VentaResponse(idCompra: 'C1', idPerfume: '12.0', mlVendido: 5),
      VentaResponse(idCompra: 'C1', idPerfume: '12', mlVendido: 10),
      VentaResponse(idCompra: 'C1', idPerfume: '999', mlVendido: 5),
    ]);
    final r = perfumesParaEtiquetas(orden, {'12': yara});
    expect(r.perfumes, [yara, yara]);
    expect(r.sinCatalogo, 1);
  });
}
