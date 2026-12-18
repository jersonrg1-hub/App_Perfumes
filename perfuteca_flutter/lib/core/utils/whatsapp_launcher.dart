import 'package:android_intent_plus/android_intent.dart';
import 'package:url_launcher/url_launcher.dart';

const _paqueteWhatsappBusiness = 'com.whatsapp.w4b';

/// Normaliza un alias de WhatsApp: quita espacios y un '@' inicial.
/// Retorna null si el resultado queda vacío (alias ausente o solo '@'/espacios).
String? _aliasNormalizadoOrNull(String? alias) {
  final sinEspacios = alias?.trim() ?? '';
  final sinArroba = sinEspacios.startsWith('@')
      ? sinEspacios.substring(1)
      : sinEspacios;
  return sinArroba.isEmpty ? null : sinArroba;
}

/// Resuelve el destino para el deep-link de wa.me.
///
/// Si [alias] tiene contenido (ignorando espacios) se usa tal cual
/// (WhatsApp resuelve `wa.me/<alias>` directo, sin prefijo de país).
/// Si no, cae al comportamiento con [celular]: agrega prefijo `51` si
/// falta. El celular se reduce a dígitos: filas viejas del Sheet traen
/// espacios, guiones o "+51" y wa.me falla con esos caracteres.
/// Si ambos son null/vacíos retorna '' (selector de chat).
String resolverDestinoWhatsApp({String? celular, String? alias}) {
  final aliasNormalizado = _aliasNormalizadoOrNull(alias);
  if (aliasNormalizado != null) return aliasNormalizado;

  final digitos = celular?.replaceAll(RegExp(r'\D'), '') ?? '';
  if (digitos.isEmpty) return '';
  return digitos.startsWith('51') ? digitos : '51$digitos';
}

/// Línea de contacto para mensajes de texto: celular + alias juntos si
/// hay alias, o solo celular si no.
String lineaContacto(String celular, String? alias) {
  final aliasNormalizado = _aliasNormalizadoOrNull(alias);
  if (aliasNormalizado == null) return celular;
  return '$celular (@$aliasNormalizado)';
}

/// Abre WhatsApp Business con [mensaje] ya listo para enviar.
///
/// Si se pasa [alias] (no vacío), abre el chat directo con ese alias
/// (`wa.me/<alias>`). Si no, y se pasa [celular], abre el chat directo con
/// ese número (prefijo `51` agregado automáticamente si falta). Si ambos
/// son null, abre el selector de chat/grupo de WhatsApp (para enviar a la
/// comunidad).
///
/// Si WhatsApp Business no está instalado, cae a `wa.me` normal (WhatsApp
/// estándar o selector del sistema si hay varias apps).
///
/// Retorna false si no se pudo abrir nada (ni WhatsApp Business ni wa.me):
/// quien marca algo como "enviado" debe mirarlo antes de marcar.
Future<bool> abrirWhatsAppBusiness({
  String? celular,
  String? alias,
  required String mensaje,
}) async {
  final destino = resolverDestinoWhatsApp(celular: celular, alias: alias);
  // Mensaje vacío: solo abre el chat, sin texto precargado.
  final query = mensaje.isEmpty ? '' : '?text=${Uri.encodeComponent(mensaje)}';
  final url = 'https://wa.me/${Uri.encodeComponent(destino)}$query';

  try {
    final intent = AndroidIntent(
      action: 'action_view',
      package: _paqueteWhatsappBusiness,
      data: url,
    );
    // Sin WhatsApp Business, startActivity lanza ActivityNotFoundException
    // (llega como PlatformException) y se cae a wa.me.
    await intent.launch();
    return true;
  } catch (_) {
    try {
      return await launchUrl(Uri.parse(url),
          mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
