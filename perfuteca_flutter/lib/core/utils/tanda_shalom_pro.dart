// Tanda Shalom Pro: los envíos traídos de Shalom Pro se guardan juntos y se
// mandan uno por uno (ver features/ventas/screens/tanda_shalom_pro_screen.dart).
// Aquí lo puro: la agencia para el mensaje y qué foto de voucher va con qué
// envío. Sin I/O.

import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';

/// Agencia para el mensaje a la clienta, desde el destino de Shalom Pro
/// (`agencia / departamento / provincia / distrito`): primero el nombre de
/// la agencia, luego distrito y departamento, sin repetir
/// (`Av Univ. Retablo / Lima / Lima / Comas` → `Av Univ. Retablo — Comas,
/// Lima`). null si no trae nada.
String? agenciaDeShalomPro(String destino) {
  final p = [
    for (final s in destino.split('/'))
      if (s.trim().isNotEmpty) s.trim(),
  ];
  if (p.isEmpty) return null;
  if (p.length == 1) return p.first;
  final lugar = <String>[];
  for (final s in [if (p.length > 2) p.last, p[1]]) {
    if (!lugar.any((l) => l.toLowerCase() == s.toLowerCase())) lugar.add(s);
  }
  return '${p.first} — ${lugar.join(', ')}';
}

/// Una foto de voucher y lo que el OCR leyó en ella.
typedef FotoLeida = ({String ruta, ComprobanteShalom lectura});

/// [asignadas]: orden del envío → ruta de su foto. [sinUbicar]: fotos que no
/// calzan con un solo envío, en el orden recibido.
typedef Emparejamiento = ({
  Map<String, String> asignadas,
  List<String> sinUbicar,
});

/// Qué foto va con qué envío. Solo se compara contra [envios] (los de la
/// tanda), así que basta con poco: orden exacta; si no, a un dígito o los 8
/// primeros (si el código leído no dice otra cosa); si no, el código. Gana
/// el primer criterio que deja un solo envío. Una orden confirmada que no
/// está en la tanda es de otro envío: no se ubica. Sin un solo envío, o con dos fotos para el mismo, no adivina: la
/// foto queda sin ubicar.
Emparejamiento emparejarFotos(
  List<FotoLeida> fotos,
  List<EnvioShalomPro> envios,
) {
  final porFoto = <String, String?>{
    for (final f in fotos) f.ruta: _envioDe(f.lectura, envios)?.orden,
  };
  final usos = <String, int>{};
  for (final o in porFoto.values.whereType<String>()) {
    usos[o] = (usos[o] ?? 0) + 1;
  }
  final asignadas = <String, String>{};
  final sinUbicar = <String>[];
  for (final f in fotos) {
    final o = porFoto[f.ruta];
    if (o != null && usos[o] == 1) {
      asignadas[o] = f.ruta;
    } else {
      sinUbicar.add(f.ruta);
    }
  }
  return (asignadas: asignadas, sinUbicar: sinUbicar);
}

EnvioShalomPro? _envioDe(ComprobanteShalom l, List<EnvioShalomPro> envios) {
  EnvioShalomPro? unico(bool Function(EnvioShalomPro) cumple) {
    final r = envios.where(cumple).toList();
    return r.length == 1 ? r.first : null;
  }

  final orden = l.orden.trim();
  final parcial = l.ordenParcial.trim();
  final codigo = l.codigo.trim().toUpperCase();
  final exacta = orden.isEmpty ? null : unico((e) => e.orden == orden);
  if (exacta != null) return exacta;
  // Las dos lecturas del OCR dieron la misma orden y no está en la tanda:
  // lo más probable es el voucher de otro envío (órdenes del mismo día solo
  // difieren en las últimas cifras). Solo si el código leído es el de uno a
  // un dígito, es este mal leído igual en las dos pasadas.
  final confirmada = l.ordenConfirmada && orden.length == 9;
  // Casi igual solo vale si el código no lo contradice (confirmada: si lo
  // respalda).
  bool codigoCalza(EnvioShalomPro e) =>
      codigo.length == 4 ? e.codigo == codigo : !confirmada;
  return (orden.length == 9
          ? unico((e) => _aUnDigito(e.orden, orden) && codigoCalza(e))
          : null) ??
      (parcial.length == 8 && !confirmada
          ? unico((e) => e.orden.startsWith(parcial) && codigoCalza(e))
          : null) ??
      (codigo.length == 4 && !confirmada
          ? unico((e) => e.codigo == codigo)
          : null);
}

bool _aUnDigito(String a, String b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i] && ++d > 1) return false;
  }
  return true;
}
