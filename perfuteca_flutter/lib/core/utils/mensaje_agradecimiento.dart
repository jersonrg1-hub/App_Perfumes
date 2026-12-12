/// Mensaje de agradecimiento post-entrega para WhatsApp.
///
/// [cantidad] = ítems de la orden. 1 → singular ("tu decant"),
/// 2+ → plural ("tus N decants"). Usa solo el primer nombre de
/// [comprador]; si está vacío, saludo genérico. [recurrente] = el cliente
/// ya había comprado antes → bienvenida de vuelta en vez de "por elegirnos".
String mensajeAgradecimiento({
  required String? comprador,
  required int cantidad,
  bool recurrente = false,
}) {
  final nombre = (comprador ?? '').trim().split(RegExp(r'\s+')).first;
  final saludo = nombre.isEmpty ? '¡Hola! 🌸' : '¡Hola $nombre! 🌸';

  final gracias = recurrente
      ? '¡Qué alegría tenerte de vuelta! Muchísimas gracias por seguir '
          'confiando en nosotros.'
      : 'Muchísimas gracias por tu confianza y por elegirnos.';

  final plural = cantidad > 1;
  final deseo = plural
      ? 'Esperamos que tus $cantidad decants te acompañen en tus mejores '
          'momentos y te hagan sentir especial cada vez que los uses ✨'
      : 'Esperamos que tu decant te acompañe en tus mejores momentos y '
          'te haga sentir especial cada vez que lo uses ✨';
  final parecio = plural ? 'parecieron' : 'pareció';

  return '$saludo\n\n'
      '$gracias $deseo\n\n'
      'Para nosotros es un gusto enorme que formes parte de la familia '
      'Perfuteca. Si tienes cualquier duda o quieres contarnos qué te '
      '$parecio, aquí estamos siempre para ti 💛\n\n'
      '¡Un abrazo grande!';
}
