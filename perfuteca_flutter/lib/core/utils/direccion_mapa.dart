/// Limpia una dirección peruana escrita a mano para que Google Maps la
/// encuentre: Maps no ubica bien textos con "Dpto. 402", "Int. 3", "Piso 2",
/// referencias o abreviaturas como "Urb." / "AA.HH.".
///
/// Solo cambia lo que se manda a Maps; la dirección guardada no se toca.
String direccionParaMapa(String direccion) {
  var d = ' ${direccion.trim()} ';

  // Referencias: "(frente al parque)", "ref. a 2 cuadras del mercado".
  d = d.replaceAll(RegExp(r'\([^)]*\)'), ' ');
  d = d.replaceAll(
      RegExp(r'[\s,\-]+(ref|referencia)\b.*$', caseSensitive: false), ' ');

  // Dato del departamento/interior: no existe en el mapa y confunde la
  // búsqueda. "Dpto. 402-B", "dpto 5", "Int. 3", "Piso 2", "Of. 301".
  d = d.replaceAll(
    RegExp(
      r'[\s,\-]+(dpto|dpt|depto|depa|dep|departamento|int|interior|piso|of|oficina)'
      r'\b\.?\s*(n[°º]\.?\s*)?[0-9a-z]*\d[0-9a-z\-]*',
      caseSensitive: false,
    ),
    ' ',
  );

  // "N° 123" / "Nro. 123" → "123".
  d = d.replaceAll(
      RegExp(r'\b(n[°º]|nro|num|número|numero)\.?\s*(?=\d)',
          caseSensitive: false),
      '');

  // Abreviaturas que Maps entiende mejor completas.
  final abrev = <String, String>{
    r'urb': 'Urbanización',
    r'aa\.?\s*hh': 'Asentamiento Humano',
    r'asoc': 'Asociación',
    r'coop': 'Cooperativa',
    r'res(?=\.)': 'Residencial', // solo "Res." con punto
  };
  abrev.forEach((patron, completo) {
    d = d.replaceAll(
        RegExp('(?<=[\\s,])$patron\\b\\.?', caseSensitive: false), ' $completo ');
  });

  // Ordenar espacios y comas que quedaron sueltos.
  d = d
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'\s+,'), ',')
      .replaceAll(RegExp(r',(\s*,)+'), ',')
      .replaceAll(RegExp(r'^[\s,\-]+|[\s,\-]+$'), '');
  return d.isEmpty ? direccion.trim() : d;
}
