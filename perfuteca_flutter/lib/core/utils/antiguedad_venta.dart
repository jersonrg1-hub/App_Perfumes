// Antigüedad de una venta (días desde la fecha de venta) y niveles del
// agradecimiento. En Agradecer los días se cuentan desde que el cliente
// tiene el pedido: ver antiguedadAgradecer() en agradecer_cuando.dart.

/// Desde cuántos días un agradecimiento ya llega tarde y conviene omitirlo.
const diasAgradecimientoVencido = 15;

enum NivelAntiguedad {
  /// 0–3 días: momento ideal, el cliente recién está probando el perfume.
  ideal,

  /// 4–14 días: todavía vale escribirle.
  normal,

  /// 15+ días: tarde — candidato a omitir.
  vencido,
}

/// Días calendario entre [fecha] ('yyyy-mm-dd...') y [hoy]. Null si la fecha
/// no se puede leer. Nunca negativo (fecha futura → 0).
int? diasDesdeVenta(String? fecha, {DateTime? hoy}) {
  final d = fecha == null ? null : DateTime.tryParse(fecha);
  if (d == null) return null;
  final ref = hoy ?? DateTime.now();
  // UTC a medianoche: evita que horas/DST corran el conteo un día.
  final dias = DateTime.utc(ref.year, ref.month, ref.day)
      .difference(DateTime.utc(d.year, d.month, d.day))
      .inDays;
  return dias < 0 ? 0 : dias;
}

NivelAntiguedad nivelAntiguedad(int dias) {
  if (dias >= diasAgradecimientoVencido) return NivelAntiguedad.vencido;
  if (dias <= 3) return NivelAntiguedad.ideal;
  return NivelAntiguedad.normal;
}

/// 'hoy' · 'ayer' · 'hace N días'.
String textoAntiguedad(int dias) {
  if (dias <= 0) return 'hoy';
  if (dias == 1) return 'ayer';
  return 'hace $dias días';
}
