/// Nombre de archivo del logo de una marca: minúsculas, sin tildes y todo lo
/// que no sea letra o número → `_`. Debe coincidir con `slug_marca()` de
/// `herramientas/etiquetas/preparar_assets.py`.
String slugMarca(String marca) {
  const conTilde = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const sinTilde = 'aaaaaeeeeiiiiooooouuuunc';
  final b = StringBuffer();
  for (final r in marca.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = conTilde.indexOf(c);
    b.write(i >= 0 ? sinTilde[i] : c);
  }
  return b
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
}
