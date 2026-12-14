// Lectura del comprobante de Shalom (texto que devuelve el OCR) y búsqueda de
// la venta pendiente a la que corresponde. Funciones puras, sin I/O: el OCR
// vive en shalom_provider.dart.
//
// El comprobante trae Nro. de orden y código impresos; la clave NO (es secreta
// y la escribe la usuaria). La venta se busca por nombre del destinatario y
// por la agencia de destino, que la usuaria guarda como dirección de la venta:
// el teléfono que la clienta dio a Shalom muchas veces no es su WhatsApp.

import 'package:perfuteca/models/orden_agrupada.dart';

/// Datos leídos de un comprobante. Campos vacíos si no se encontraron.
class ComprobanteShalom {
  const ComprobanteShalom({
    this.orden = '',
    this.ordenConfirmada = false,
    this.codigo = '',
    this.destinatario = '',
    this.telefono = '',
    this.zonaDestino = '',
  });

  final String orden;

  /// true si el Nro. de orden apareció igual en dos lugares del comprobante
  /// (arriba y en la declaración jurada): la lectura es confiable.
  final bool ordenConfirmada;
  final String codigo;
  final String destinatario;
  final String telefono;

  /// Texto de la agencia y la dirección de destino (sin el origen ni el
  /// remitente), en mayúsculas. Solo sirve para comparar con la venta.
  final String zonaDestino;
}

// Caracteres que el OCR suele confundir con dígitos dentro de un número.
const _aDigito = {'O': '0', 'Q': '0', 'D': '0', 'I': '1', 'L': '1', 'S': '5', 'B': '8'};

final _reOrden = RegExp(r'ORDEN\s*[:;.]?\s*([0-9OQDILSB]{8,10})(?![0-9])');
// El código son siempre 4 letras/números: con más pegados no es confiable.
final _reCodigo = RegExp(r'C[OÓ0]D[IÍ1]GO\s*[:;.]?\s*([A-Z0-9]{4})(?![A-Z0-9])');
final _reNombre = RegExp(r'NOMBRE\s*[:;.]?\s*(.+?)\s*(?:DNI|$)', dotAll: true);
final _reTelefono = RegExp(r'TEL[EÉ]FONO\s*[:;.]?\s*(\d{9})');

ComprobanteShalom parsearComprobanteShalom(String texto) {
  final t = texto.toUpperCase();

  // Nro. de orden: el que más se repite (arriba + declaración jurada).
  final ordenes = _reOrden
      .allMatches(t)
      // Letras al final son el inicio de la palabra siguiente ("…185DICE"),
      // no dígitos mal leídos: solo se corrigen las de en medio.
      .map((m) => m.group(1)!.replaceFirst(RegExp(r'[A-Z]+$'), ''))
      .map((o) => o.split('').map((c) => _aDigito[c] ?? c).join())
      .where((o) => o.length >= 8)
      .where((o) => RegExp(r'^\d+$').hasMatch(o))
      .toList();
  var orden = '';
  var veces = 0;
  for (final o in ordenes) {
    final n = ordenes.where((x) => x == o).length;
    if (n > veces) {
      orden = o;
      veces = n;
    }
  }

  final codigo = _reCodigo.firstMatch(t)?.group(1) ?? '';

  // Nombre y teléfono: los del destinatario, no los del remitente.
  final iDest = t.indexOf('DESTINATARIO');
  final bloqueDest = iDest >= 0 ? t.substring(iDest) : '';
  var destinatario = _unirEspacios(_reNombre.firstMatch(bloqueDest)?.group(1) ?? '');
  // Sin "DNI" después (OCR incompleto) la captura llegaría al final del texto.
  if (destinatario.length > 60) destinatario = destinatario.substring(0, 60);
  final telefono = _reTelefono.firstMatch(bloqueDest)?.group(1) ?? '';

  return ComprobanteShalom(
    orden: orden,
    ordenConfirmada: veces >= 2,
    codigo: codigo,
    destinatario: destinatario,
    telefono: telefono,
    zonaDestino: _zonaDestino(t),
  );
}

/// Cabecera (agencia en letras grandes) + bloque "Destino:". Deja fuera el
/// "Origen:" y los datos del remitente, que son siempre los de la tienda.
String _zonaDestino(String t) {
  final partes = <String>[];
  final iTicket = t.indexOf('TICKET SHALOM');
  if (iTicket >= 0) {
    final fin = t.indexOf('ORDEN', iTicket);
    partes.add(t.substring(iTicket + 13, fin >= 0 ? fin : t.length));
  }
  final iDestino = t.indexOf('DESTINO');
  if (iDestino >= 0) {
    var fin = t.indexOf('REMITENTE', iDestino);
    if (fin < 0) fin = t.indexOf('DESTINATARIO', iDestino);
    if (fin < 0) fin = (iDestino + 300).clamp(0, t.length);
    partes.add(t.substring(iDestino, fin));
  }
  return partes.join('\n');
}

// ── Búsqueda de la venta ──────────────────────────────────────────────────────

class CandidataShalom {
  const CandidataShalom(this.orden, this.puntaje, {this.coincideNombre = false});
  final OrdenAgrupada orden;

  /// 0..1 por nombre + agencia, +0.3 si además coincide el teléfono.
  final double puntaje;

  /// Al menos una palabra del nombre guardado está en el del destinatario.
  final bool coincideNombre;

  /// Coincidencia suficiente para marcarla (la usuaria igual confirma).
  /// Exige el nombre: la misma agencia sola puede ser de otra clienta.
  bool get esProbable => coincideNombre && puntaje >= 0.5;
}

/// Venta a elegir sola: la primera si es probable y no hay otra casi igual
/// de parecida (dos pedidos de la misma clienta, por ejemplo). null = que
/// elija la usuaria.
OrdenAgrupada? eleccionAutomatica(List<CandidataShalom> candidatas) {
  if (candidatas.isEmpty || !candidatas.first.esProbable) return null;
  if (candidatas.length > 1 &&
      candidatas[1].puntaje > candidatas.first.puntaje - 0.15) {
    return null;
  }
  return candidatas.first.orden;
}

/// false si el comprobante trae un destinatario y ninguna palabra del
/// nombre guardado en [orden] aparece en él: probablemente es de otra persona.
bool nombreCoincide(ComprobanteShalom c, OrdenAgrupada orden) =>
    c.destinatario.isEmpty ||
    _proporcion(_significativas(orden.comprador), _palabras(c.destinatario)) > 0;

/// Todas las [pendientes], de la más a la menos parecida al comprobante.
List<CandidataShalom> candidatasShalom(
  ComprobanteShalom c,
  List<OrdenAgrupada> pendientes,
) {
  final palabrasZona = _palabras(c.zonaDestino);
  final palabrasNombre = _palabras(c.destinatario);
  final lista = <CandidataShalom>[];
  for (final o in pendientes) {
    final nombre = _proporcion(_significativas(o.comprador), palabrasNombre);
    lista.add(CandidataShalom(
      o,
      0.5 * _proporcion(_significativas(o.direccion), palabrasZona) +
          0.5 * nombre +
          (_mismoTelefono(c.telefono, o.celular) ? 0.3 : 0),
      coincideNombre: nombre > 0,
    ));
  }
  // sort no es estable: a igual puntaje se respeta el orden de entrada.
  final indice = {for (var i = 0; i < pendientes.length; i++) pendientes[i]: i};
  lista.sort((a, b) {
    final d = b.puntaje.compareTo(a.puntaje);
    return d != 0 ? d : indice[a.orden]!.compareTo(indice[b.orden]!);
  });
  return lista;
}

// Palabras que no distinguen una dirección o un nombre de otro.
const _vacias = {
  'DE', 'DEL', 'LA', 'LAS', 'LOS', 'EL', 'Y', 'AV', 'AVENIDA', 'JR', 'JIRON',
  'URB', 'CALLE', 'PSJE', 'PASAJE', 'MZ', 'LT', 'TERRESTRE', 'AEREO', 'AGENCIA',
  'SHALOM', 'SEDE',
};

Set<String> _palabras(String? s) =>
    _normalizar(s ?? '').split(' ').where((p) => p.isNotEmpty).toSet();

Set<String> _significativas(String? s) =>
    _palabras(s).where((p) => !_vacias.contains(p) && (p.length >= 3 || _esNumero(p))).toSet();

bool _esNumero(String p) => RegExp(r'^\d+$').hasMatch(p);

/// Fracción de [buscadas] presentes en [en]. Palabras largas toleran un
/// carácter mal leído por el OCR.
double _proporcion(Set<String> buscadas, Set<String> en) {
  if (buscadas.isEmpty || en.isEmpty) return 0;
  final halladas = buscadas.where((b) =>
      en.contains(b) || (b.length >= 5 && en.any((e) => _distanciaMax1(b, e))));
  return halladas.length / buscadas.length;
}

bool _mismoTelefono(String a, String? b) {
  String ult9(String s) {
    final d = s.replaceAll(RegExp(r'\D'), '');
    return d.length >= 9 ? d.substring(d.length - 9) : '';
  }
  final x = ult9(a);
  return x.isNotEmpty && x == ult9(b ?? '');
}

/// true si a y b difieren en a lo sumo una sustitución, inserción o borrado.
bool _distanciaMax1(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  var i = 0, j = 0, difs = 0;
  while (i < a.length && j < b.length) {
    if (a[i] == b[j]) {
      i++;
      j++;
      continue;
    }
    if (++difs > 1) return false;
    if (a.length > b.length) {
      i++;
    } else if (b.length > a.length) {
      j++;
    } else {
      i++;
      j++;
    }
  }
  return difs + (a.length - i) + (b.length - j) <= 1;
}

const _sinTilde = {
  'Á': 'A', 'É': 'E', 'Í': 'I', 'Ó': 'O', 'Ú': 'U', 'Ü': 'U', 'Ñ': 'N',
};

/// Mayúsculas, sin tildes, solo letras/dígitos separados por un espacio.
String _normalizar(String s) {
  final sinTildes =
      s.toUpperCase().split('').map((c) => _sinTilde[c] ?? c).join();
  return _unirEspacios(sinTildes.replaceAll(RegExp(r'[^A-Z0-9]+'), ' '));
}

String _unirEspacios(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

// ── Campos al cambiar de foto ─────────────────────────────────────────────────

/// Valor de un campo (orden o código) tras leer una foto nueva.
/// [actual] = lo que muestra el campo; [leido] = lo que trae la foto nueva
/// ('' si no se encontró); [deFotoAnterior] = lo que puso la lectura de la
/// foto anterior ('' si ninguna). Lo leído manda; si no se leyó nada, se
/// borra lo que venía de la otra foto (es de otro comprobante) y se conserva
/// lo escrito a mano o ya guardado.
String campoTrasNuevaFoto({
  required String actual,
  required String leido,
  required String deFotoAnterior,
}) {
  if (leido.isNotEmpty) return leido;
  if (deFotoAnterior.isNotEmpty && actual.trim() == deFotoAnterior) return '';
  return actual;
}

// ── Lectura de una foto en el formulario ──────────────────────────────────────

/// Cómo queda el formulario tras leer una foto nueva.
typedef LecturaAplicada = ({
  String orden,
  String codigo,
  List<CandidataShalom>? candidatas,
  OrdenAgrupada? elegida,
  bool noCoincide,
});

/// Aplica la lectura [leido] (null = no se pudo leer) al formulario.
/// [leidoAnterior] es la lectura de la foto previa: lo que puso en los campos
/// se reemplaza, lo escrito a mano se conserva ([campoTrasNuevaFoto]).
/// Con [ordenFija] (venta elegida desde la tarjeta) solo se avisa si el
/// comprobante parece de otra persona; sin ella se busca la venta entre
/// [pendientes]. Lo que se dedujo de la foto anterior no vale para esta: sin
/// lectura no queda ni el aviso ni la venta elegida sola, pero una elegida a
/// mano sin ninguna lectura previa se respeta.
LecturaAplicada aplicarLectura({
  required ComprobanteShalom? leido,
  required ComprobanteShalom? leidoAnterior,
  required String ordenActual,
  required String codigoActual,
  required OrdenAgrupada? ordenFija,
  required List<OrdenAgrupada> pendientes,
  required List<CandidataShalom>? candidatasPrevias,
  required OrdenAgrupada? elegidaPrevia,
}) {
  final orden = campoTrasNuevaFoto(
    actual: ordenActual,
    leido: leido?.orden ?? '',
    deFotoAnterior: leidoAnterior?.orden ?? '',
  );
  final codigo = campoTrasNuevaFoto(
    actual: codigoActual,
    leido: leido?.codigo ?? '',
    deFotoAnterior: leidoAnterior?.codigo ?? '',
  );
  if (ordenFija != null) {
    return (
      orden: orden,
      codigo: codigo,
      candidatas: null,
      elegida: ordenFija,
      // Solo por nombre: si la agencia se guardó distinta no es alarma.
      noCoincide: leido != null && !nombreCoincide(leido, ordenFija),
    );
  }
  if (leido != null) {
    final candidatas = candidatasShalom(leido, pendientes);
    return (
      orden: orden,
      codigo: codigo,
      candidatas: candidatas,
      elegida: eleccionAutomatica(candidatas),
      noCoincide: false,
    );
  }
  final veniaDeFoto = candidatasPrevias != null;
  return (
    orden: orden,
    codigo: codigo,
    candidatas: null,
    elegida: veniaDeFoto ? null : elegidaPrevia,
    noCoincide: false,
  );
}

// ── Código ────────────────────────────────────────────────────────────────────

/// El código del comprobante son siempre 4 letras y/o números.
const largoCodigoShalom = 4;

/// Validador del campo código: null si es válido.
String? validarCodigoShalom(String? v) {
  final c = (v ?? '').trim().toUpperCase();
  if (c.isEmpty) return 'Falta el código';
  if (!RegExp(r'^[A-Z0-9]{4}$').hasMatch(c)) return 'El código son 4 letras o números';
  return null;
}

// ── Clave ─────────────────────────────────────────────────────────────────────

/// La clave de Shalom son siempre 4 números.
const largoClaveShalom = 4;

/// Validador del campo clave: null si es válida.
String? validarClaveShalom(String? v) {
  final c = (v ?? '').trim();
  if (c.isEmpty) return 'Escribe la clave';
  if (!RegExp(r'^\d{4}$').hasMatch(c)) return 'La clave son 4 números';
  return null;
}

// ── Mensaje para la clienta ───────────────────────────────────────────────────

/// Texto que acompaña la foto del comprobante por WhatsApp. La agencia es la
/// dirección guardada en la venta.
String mensajeShalom({
  required OrdenAgrupada orden,
  required String nroOrden,
  required String codigo,
  required String clave,
}) {
  final nombre = (orden.comprador ?? '').trim().split(RegExp(r'\s+')).first;
  final agencia = orden.direccion?.trim() ?? '';
  return [
    'Hola${nombre.isEmpty ? '' : ' $nombre'} 👋 Tu pedido ya salió por Shalom 📦',
    if (agencia.isNotEmpty) '📍 Agencia: $agencia',
    '🔢 Nro. de orden: $nroOrden',
    '🔤 Código: $codigo',
    '🔑 Clave: $clave',
    '¡Gracias por tu compra! 💜',
  ].join('\n');
}
