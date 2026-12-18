/// Mensaje de agradecimiento post-entrega para WhatsApp.
///
/// [cantidad] = ítems de la orden. 1 → singular ("tu decant"),
/// 2+ → plural ("tus N decants"). Usa solo el primer nombre de
/// [comprador]; si está vacío, saludo genérico. [recurrente] = el cliente
/// ya había comprado antes → bienvenida de vuelta en vez de "por elegirnos".
/// [tipoEnvio] Shalom/Motorizado → frase sobre la llegada del pedido al
/// inicio (Shalom solo llega a Agradecer ya recogido); otro valor o null →
/// sin frase.
String mensajeAgradecimiento({
  required String? comprador,
  required int cantidad,
  bool recurrente = false,
  String? tipoEnvio,
}) {
  final nombre = (comprador ?? '').trim().split(RegExp(r'\s+')).first;
  final saludo = nombre.isEmpty ? '¡Hola! 🌸' : '¡Hola $nombre! 🌸';

  final envio = (tipoEnvio ?? '').trim().toLowerCase();
  final llegada = envio.contains('shalom')
      ? '¡Qué bueno que ya recogiste tu pedido! 📦 '
      : envio.contains('motor')
          ? 'Esperamos que hayas recibido tu pedido sin problemas 🛵 '
          : '';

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
      '$llegada$gracias $deseo\n\n'
      'Para nosotros es un gusto enorme que formes parte de la familia '
      'Perfuteca. Si tienes cualquier duda o quieres contarnos qué te '
      '$parecio, aquí estamos siempre para ti 💛\n\n'
      '¡Un abrazo grande!';
}
