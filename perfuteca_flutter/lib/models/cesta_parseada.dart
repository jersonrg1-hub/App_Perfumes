import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/models/venta.dart';

// ── Parser: items string → List<ItemCesta> ────────────────────────────────────
// Formato en Sheets: "Perfume A 2ml S/10.00 [#P001] | Perfume B 5ml S/25.00 [#P002]"
// El sufijo "[#ID]" es el ID_Perfume real — permite ubicar el perfume exacto
// sin adivinar por nombre. Cotizaciones guardadas antes de este fix no lo
// traen; para esas se cae al matching por nombre como antes (mejor esfuerzo).
final _rxIdTag = RegExp(r'\s*\[#(.+?)\]$');
final _rxItem  = RegExp(r'^(.+?)\s+(\d+)ml\s+S/(\d+\.?\d*)(?:\s*\[#(.+?)\])?$');

/// Quita el sufijo "[#ID]" de una línea de cotización, para mostrarla.
String quitarIdTag(String linea) => linea.replaceFirst(_rxIdTag, '');

/// Líneas legibles (sin "[#ID]") del texto de items de una cotización.
List<String> lineasCotizacion(String? itemsStr) => (itemsStr ?? '')
    .split(' | ')
    .map((s) => quitarIdTag(s.trim()))
    .where((s) => s.isNotEmpty)
    .toList();

/// Resultado de parsear una cotización a carrito: la cesta reconocida y
/// cuántas líneas del texto original NO se pudieron matchear a un perfume.
/// [fallos] > 0 es señal de que la cesta está incompleta y NO debe usarse
/// para registrar una venta silenciosamente.
class CestaParseada {
  const CestaParseada(this.items, this.fallos);
  final List<ItemCesta> items;
  final int fallos;
  bool get completa => fallos == 0;
}

CestaParseada parsearCesta(
    String itemsStr, List<Perfume> catalogo, String metodoPago) {
  if (itemsStr.isEmpty) return const CestaParseada([], 0);
  final result = <ItemCesta>[];
  var fallos   = 0;

  final byId = <String, Perfume>{
    for (final p in catalogo) p.idPerfume: p
  };
  // El texto guardado combina "{marca} {nombre}" — la clave exacta debe
  // reflejar eso, no solo el nombre solo (si no, el match exacto nunca
  // sucede y todo cae al fallback por substring).
  final byMarcaNombre = <String, Perfume>{
    for (final p in catalogo) '${p.marca} ${p.nombre}'.toLowerCase(): p
  };
  final byNombre = <String, List<Perfume>>{};
  for (final p in catalogo) {
    byNombre.putIfAbsent(p.nombre.toLowerCase(), () => []).add(p);
  }

  for (final part in itemsStr.split(' | ')) {
    final m = _rxItem.firstMatch(part.trim());
    if (m == null) { fallos++; continue; }

    final nombre = m.group(1)!;
    final ml     = int.tryParse(m.group(2)!) ?? 0;
    final precio = double.tryParse(m.group(3)!) ?? 0.0;
    final idTag  = m.group(4);
    if (ml == 0) { fallos++; continue; }

    // 1) ID embebido — exacto, no ambiguo, no importa el tamaño del catálogo.
    Perfume? perfume = idTag != null ? byId[idTag] : null;

    // 2) Legado sin ID: exacto por "marca nombre" completo.
    perfume ??= byMarcaNombre[nombre.toLowerCase()];

    // 3) Exacto por nombre solo, pero SOLO si es único en el catálogo —
    //    si dos perfumes comparten nombre (distinta marca), es ambiguo:
    //    mejor fallar que adivinar y descontar stock del que no es.
    if (perfume == null) {
      final candidatos = byNombre[nombre.toLowerCase()];
      if (candidatos != null && candidatos.length == 1) perfume = candidatos.first;
    }

    // 4) Último recurso, substring — solo si hay EXACTAMENTE un candidato
    //    ambiguo; con más de uno, no se adivina.
    if (perfume == null) {
      final key = nombre.toLowerCase();
      final candidatos = catalogo.where((p) {
        final pn = p.nombre.toLowerCase();
        return pn.contains(key) || key.contains(pn);
      }).toList();
      if (candidatos.length == 1) perfume = candidatos.first;
    }

    if (perfume == null) { fallos++; continue; }

    result.add(ItemCesta(
        perfume: perfume,
        ml: ml,
        precio: precio,
        metodo: metodoPago,
        esCompleto: ml != 2 && ml != 5 && ml != 10));
  }
  return CestaParseada(result, fallos);
}
