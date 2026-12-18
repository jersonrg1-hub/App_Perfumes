// Fechas cortas para tarjetas. Funciones puras, sin I/O.

String _dos(int n) => n.toString().padLeft(2, '0');

/// 'dd/mm'.
String ddMm(DateTime d) => '${_dos(d.day)}/${_dos(d.month)}';

/// 'yyyy-mm-dd...' → 'dd/mm'. Fallback: el texto original (o '—' si es null).
String fechaCorta(String? fecha) {
  final d = fecha == null ? null : DateTime.tryParse(fecha);
  if (d == null) return fecha ?? '—';
  return ddMm(d);
}

/// 'hoy 16:30' · 'ayer 16:30' · '15/12 16:30'.
String cuandoConHora(DateTime t, DateTime ahora) {
  final hora = '${_dos(t.hour)}:${_dos(t.minute)}';
  final dias = DateTime.utc(ahora.year, ahora.month, ahora.day)
      .difference(DateTime.utc(t.year, t.month, t.day))
      .inDays;
  if (dias == 0) return 'hoy $hora';
  if (dias == 1) return 'ayer $hora';
  return '${ddMm(t)} $hora';
}
