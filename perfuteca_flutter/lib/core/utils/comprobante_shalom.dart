// Lectura del comprobante de Shalom (texto que devuelve el OCR) y búsqueda de
// la venta pendiente a la que corresponde. Funciones puras, sin I/O: el OCR
// vive en shalom_provider.dart.
//
// El comprobante trae Nro. de orden y código impresos; la clave NO (es secreta
// y la escribe la usuaria). La venta se busca por nombre del destinatario y
// por la agencia de destino, que la usuaria guarda como dirección de la venta:
// el teléfono que la clienta dio a Shalom muchas veces no es su WhatsApp.

import 'dart:math';

import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/models/orden_agrupada.dart';

/// Datos leídos de un comprobante. Campos vacíos si no se encontraron.
class ComprobanteShalom {
  const ComprobanteShalom({
    this.orden = '',
    this.ordenConfirmada = false,
    this.ordenParcial = '',
    this.codigo = '',
    this.codigoConfirmado = false,
    this.codigoCorregido = false,
    this.destinatario = '',
    this.telefono = '',
    this.zonaDestino = '',
    this.texto = '',
  });

  /// Texto tal cual lo devolvió el OCR: para revisar por qué no se leyó algo.
  final String texto;

  /// Llena los campos vacíos con los de [otro] (otra lectura de la misma
  /// foto). Lo ya leído no se toca.
  ComprobanteShalom completarCon(ComprobanteShalom otro) {
    final ordenDeOtro = orden.isEmpty && otro.orden.isNotEmpty;
    final codigoDeOtro = codigo.isEmpty && otro.codigo.isNotEmpty;
    return ComprobanteShalom(
      orden: ordenDeOtro ? otro.orden : orden,
      ordenConfirmada: ordenDeOtro ? otro.ordenConfirmada : ordenConfirmada,
      ordenParcial: ordenParcial.isNotEmpty ? ordenParcial : otro.ordenParcial,
      codigo: codigoDeOtro ? otro.codigo : codigo,
      codigoConfirmado: codigoDeOtro ? otro.codigoConfirmado : codigoConfirmado,
      codigoCorregido: codigoDeOtro ? otro.codigoCorregido : codigoCorregido,
      destinatario: destinatario.isNotEmpty ? destinatario : otro.destinatario,
      telefono: telefono.isNotEmpty ? telefono : otro.telefono,
      zonaDestino: zonaDestino.isNotEmpty ? zonaDestino : otro.zonaDestino,
      texto: texto,
    );
  }

  final String orden;

  /// true si el Nro. de orden apareció igual en dos lugares del comprobante
  /// (arriba y en la declaración jurada) o en las dos pasadas del OCR
  /// ([combinarPasadas]): la lectura es confiable.
  final bool ordenConfirmada;

  /// Sin [orden]: los 8 primeros dígitos, si se leyeron. El 9.º va impreso
  /// pegado a la C de "CÓDIGO" y el OCR a veces se lo come: falta uno solo.
  final String ordenParcial;

  /// Lo que va al campo Nro. de orden: la orden o, si no, sus 8 primeros
  /// dígitos (la usuaria escribe el último).
  String get ordenParaCampo => orden.isNotEmpty ? orden : ordenParcial;

  /// Ya normalizado al alfabeto de Shalom ([normalizarCodigoShalom]).
  final String codigo;

  /// Las dos pasadas del OCR leyeron el mismo código ([combinarPasadas]).
  final bool codigoConfirmado;

  /// [normalizarCodigoShalom] tuvo que cambiar algún carácter: lectura
  /// menos limpia que una que ya venía en el alfabeto.
  final bool codigoCorregido;
  final String destinatario;
  final String telefono;

  /// Texto de la agencia y la dirección de destino (sin el origen ni el
  /// remitente), en mayúsculas. Solo sirve para comparar con la venta.
  final String zonaDestino;
}

// Caracteres que el OCR suele confundir con dígitos dentro de un número.
// "/" es un 7 ("10/190414" en un voucher real).
const _aDigito = {
  'O': '0', 'Q': '0', 'D': '0', 'I': '1', 'L': '1', 'S': '5', 'B': '8', '/': '7',
};

/// Caracteres del código de Shalom: en 113 vouchers reales (ago–dic 2026)
/// salieron solo estos 13, todos con frecuencia pareja. Shalom deja fuera
/// los que se confunden entre sí (0/O, 1/I, 2/Z, 5/S, 8/B…).
const alfabetoCodigoShalom = '379CDHJKMNPTW';

// Lo que ML Kit lee en lugar de un carácter del alfabeto (visto en los
// vouchers reales). La O/0 no está: fue C, D o 9 según el voucher.
const _aCodigo = {'I': 'T', '1': 'T', '|': 'T', 'Z': '7', '2': '7', '/': '7', 'Y': '9'};

/// Pasa al alfabeto de Shalom los caracteres que el OCR confunde.
String normalizarCodigoShalom(String c) =>
    c.toUpperCase().split('').map((x) => _aCodigo[x] ?? x).join();

/// 4 caracteres, todos del alfabeto de Shalom.
bool codigoEnAlfabeto(String c) =>
    c.length == largoCodigoShalom &&
    c.split('').every((x) => alfabetoCodigoShalom.contains(x));

/// Los Nro. de orden de Shalom son de 9 dígitos (107xxxxxx en 2026).
const _largoOrden = 9;

// Los números y el código del voucher salen en letra clara y espaciada: el
// OCR mete espacios sueltos ("1073959 45", "H CWM"). Se aceptan y se quitan.
//
// "ORDEN" tolera O→0/Q, E→F/I/L y un espacio dentro ("ORDI N" en una
// declaración real). La captura sigue mientras haya dígitos o letras
// confundibles: el número suele venir pegado a lo que sigue ("…945CÓDIGO",
// "…20SCÓDIGO", "…185DICE") y se corta a 9 después.
final _reOrden = RegExp(
    r'[O0Q]R\s?D\s?[EÉFIL1]?\s?N\s*[:;.,]?\s*([0-9OQDILSB/](?: ?[0-9OQDILSB/]){7,})');
// Sin etiqueta: 9 dígitos sueltos que empiezan con 1, como las órdenes
// (107xxxxxx en dic 2026). Así no se toma un pedazo del RUC de Shalom, un
// celular (9…) ni un DNI.
final _reNueveDigitos = RegExp(r'(?<![0-9])(1\d{8})(?![0-9])');
// En el voucher impreso el último dígito de la orden toca la C de "CÓDIGO":
// el OCR suele comérsela o leerla como G. Por eso la C es opcional.
// El código son siempre 4 letras/números: con más pegados no es confiable.
// "|" es una T mal leída ("799|").
final _reCodigo = RegExp(r'[CG(]?\s?[OÓÒ0Q]\s?D\s?[IÍ1L]\s?G\s?[OÓ0Q]\s*[:;.,]?\s*'
    r'([A-Z0-9/|](?: ?[A-Z0-9/|]){3})(?![A-Z0-9/|])');
// Fallback: el código es lo último de la línea de la orden ("…: CT7T").
final _reFinDeLinea = RegExp(r'[:;.,]\s*([A-Z0-9/|](?: ?[A-Z0-9/|]){3})\s*$');
final _reNombre =
    RegExp(r'NOMBRE\s*[:;.]?\s*(.+?)\s*(?:DN[I1L]|$)', dotAll: true);
final _reTelefono = RegExp(r'TEL[EÉ]F[O0]N[O0]\s*[:;.]?\s*([0-9OQDILSB](?: ?[0-9OQDILSB]){8})');
// Títulos del voucher con la I leída como l/1 ("Destlno", "DESTINATARlO").
final _reDestinatario = RegExp(r'DEST[I1L]NATAR[I1L][O0]');
final _reDestino = RegExp(r'DEST[I1L]N[O0](?!\w)');
final _reTicket = RegExp(r'T[I1L]CK[EF]T\s*SHAL[O0]M');
final _reFinCabecera = RegExp(r'\bDATOS\b|NRO|[O0]R\s?D\s?[EÉFIL1]?\s?N');

String _aDigitos(String s) =>
    s.replaceAll(' ', '').split('').map((c) => _aDigito[c] ?? c).join();

ComprobanteShalom parsearComprobanteShalom(String texto) {
  final t = texto.toUpperCase();

  // Nro. de orden: el que más se repite (arriba + declaración jurada).
  // A igual cantidad gana uno "limpio" (9 dígitos exactos, sin nada pegado):
  // la orden de arriba casi siempre viene pegada al CÓDIGO.
  final ordenes = <({String num, bool limpio})>[];
  var parcial = '';
  for (final m in _reOrden.allMatches(t)) {
    final crudo = m.group(1)!;
    final num = _aDigitos(crudo);
    if (num.length < _largoOrden) {
      if (parcial.isEmpty && RegExp(r'^\d{8}$').hasMatch(num)) parcial = num;
      continue;
    }
    final siguiente = m.end < t.length ? t[m.end] : ' ';
    ordenes.add((
      num: num.substring(0, _largoOrden),
      // 9 dígitos de verdad y después un espacio o nada pegado.
      limpio: RegExp(r'^\d{9}(?: |$)').hasMatch(crudo) &&
          (crudo.length > _largoOrden ||
              !RegExp(r'[A-Z0-9ÁÉÍÓÚ]').hasMatch(siguiente)),
    ));
  }
  if (ordenes.isEmpty) {
    for (final m in _reNueveDigitos.allMatches(t)) {
      ordenes.add((num: m.group(1)!, limpio: true));
    }
  }
  var orden = '';
  var veces = 0;
  var limpio = false;
  for (final o in ordenes) {
    final n = ordenes.where((x) => x.num == o.num).length;
    final esLimpio = ordenes.any((x) => x.num == o.num && x.limpio);
    if (n > veces || (n == veces && esLimpio && !limpio)) {
      orden = o.num;
      veces = n;
      limpio = esLimpio;
    }
  }

  final codigoCrudo =
      (_reCodigo.firstMatch(t)?.group(1) ?? _codigoFinDeLinea(t)).replaceAll(' ', '');
  final codigo = normalizarCodigoShalom(codigoCrudo);

  // Nombre y teléfono: los del destinatario, no los del remitente.
  final iDest = _reDestinatario.firstMatch(t)?.start ?? -1;
  final bloqueDest = iDest >= 0 ? t.substring(iDest) : '';
  var destinatario = _unirEspacios(_reNombre.firstMatch(bloqueDest)?.group(1) ?? '');
  // Sin "DNI" después (OCR incompleto) la captura llegaría al final del texto.
  if (destinatario.length > 60) destinatario = destinatario.substring(0, 60);
  final tel = _reTelefono.firstMatch(bloqueDest)?.group(1);
  final telefono = tel == null ? '' : _aDigitos(tel);

  return ComprobanteShalom(
    orden: orden,
    ordenConfirmada: veces >= 2,
    ordenParcial: orden.isEmpty ? parcial : '',
    codigo: codigo,
    codigoCorregido: codigo != codigoCrudo,
    destinatario: destinatario,
    telefono: telefono,
    zonaDestino: _zonaDestino(t),
    texto: texto,
  );
}

/// Junta la lectura de la foto con la de su copia ampliada (dos pasadas del
/// OCR sobre el mismo voucher). Por campo gana la lectura válida; si las
/// dos lo son y coinciden, el campo queda confirmado; si difieren, queda sin
/// confirmar y manda la ampliada (acertó más en 113 vouchers reales), salvo
/// en el código si solo la de la foto venía ya en el alfabeto, sin
/// corregir. Lo demás (destinatario, agencia…) se completa con la de la foto.
ComprobanteShalom combinarPasadas(ComprobanteShalom foto, ComprobanteShalom ampliada) {
  bool ordenOk(String o) => validarOrdenShalom(o) == null;

  var orden = '';
  var ordenConfirmada = false;
  if (ordenOk(foto.orden) && ordenOk(ampliada.orden)) {
    final iguales = foto.orden == ampliada.orden;
    // La de la declaración jurada (confirmada en su pasada) manda, pero si
    // la otra pasada leyó otra cosa queda sin confirmar: en los vouchers
    // reales una pasada repitió el mismo dígito mal leído.
    final deFoto = !iguales && foto.ordenConfirmada && !ampliada.ordenConfirmada;
    orden = deFoto ? foto.orden : ampliada.orden;
    ordenConfirmada = iguales;
  } else if (ordenOk(ampliada.orden)) {
    orden = ampliada.orden;
    ordenConfirmada = ampliada.ordenConfirmada;
  } else if (ordenOk(foto.orden)) {
    orden = foto.orden;
    ordenConfirmada = foto.ordenConfirmada;
  }

  var codigo = '';
  var codigoConfirmado = false;
  final fotoOk = codigoEnAlfabeto(foto.codigo);
  final ampOk = codigoEnAlfabeto(ampliada.codigo);
  if (fotoOk && ampOk) {
    final deFoto = !foto.codigoCorregido && ampliada.codigoCorregido;
    codigo = deFoto ? foto.codigo : ampliada.codigo;
    codigoConfirmado = foto.codigo == ampliada.codigo;
  } else if (ampOk || fotoOk) {
    codigo = ampOk ? ampliada.codigo : foto.codigo;
  } else {
    // Ninguno en el alfabeto: lo que haya, para que la usuaria lo corrija.
    codigo = foto.codigo.isNotEmpty ? foto.codigo : ampliada.codigo;
  }

  return ComprobanteShalom(
    orden: orden,
    ordenConfirmada: ordenConfirmada,
    ordenParcial: orden.isNotEmpty
        ? ''
        : (foto.ordenParcial.isNotEmpty ? foto.ordenParcial : ampliada.ordenParcial),
    codigo: codigo,
    codigoConfirmado: codigoConfirmado,
    destinatario: foto.destinatario.isNotEmpty ? foto.destinatario : ampliada.destinatario,
    telefono: foto.telefono.isNotEmpty ? foto.telefono : ampliada.telefono,
    zonaDestino: foto.zonaDestino.isNotEmpty ? foto.zonaDestino : ampliada.zonaDestino,
    texto: foto.texto,
  );
}

/// Una línea del OCR con su posición en la foto (píxeles).
typedef LineaOcr = ({String texto, double izq, double arriba, double abajo});

/// Rearma el texto por filas de la foto: une las líneas que están a la misma
/// altura, de izquierda a derecha. ML Kit a veces separa en bloques distintos
/// una etiqueta y su valor cuando hay mucho espacio entre ellos
/// ("CÓDIGO:      CT7T") y el valor termina lejos en el texto.
String unirPorFilas(List<LineaOcr> lineas) {
  double centro(LineaOcr l) => (l.arriba + l.abajo) / 2;
  final ordenadas = [...lineas]..sort((a, b) => centro(a).compareTo(centro(b)));
  final filas = <List<LineaOcr>>[];
  for (final l in ordenadas) {
    final fila = filas.isEmpty ? null : filas.last;
    final base = fila?.first;
    // Misma fila si su centro cae dentro de la altura de la primera línea.
    if (base != null && centro(l) >= base.arriba && centro(l) <= base.abajo) {
      fila!.add(l);
    } else {
      filas.add([l]);
    }
  }
  return filas.map((f) {
    f.sort((a, b) => a.izq.compareTo(b.izq));
    return f.map((l) => l.texto).join(' ');
  }).join('\n');
}

/// Código sin etiqueta reconocible: lo último de la primera línea con
/// "ORDEN" (en el voucher, "NRO. ORDEN: … CÓDIGO: XXXX").
String _codigoFinDeLinea(String t) {
  for (final linea in t.split('\n')) {
    if (!_reOrden.hasMatch(linea)) continue;
    return _reFinDeLinea.firstMatch(linea)?.group(1) ?? '';
  }
  return '';
}

/// Cabecera (agencia en letras grandes) + bloque "Destino:". Deja fuera el
/// "Origen:" y los datos del remitente, que son siempre los de la tienda.
String _zonaDestino(String t) {
  final partes = <String>[];
  final ticket = _reTicket.firstMatch(t);
  if (ticket != null) {
    // Hasta "DATOS"/"NRO. ORDEN"; si no aparecen, unas pocas líneas: nunca
    // el resto del texto, que trae el origen y el remitente.
    final fin = _reFinCabecera.firstMatch(t.substring(ticket.end))?.start;
    final hasta = fin != null
        ? ticket.end + fin
        : (ticket.end + 120).clamp(0, t.length);
    partes.add(t.substring(ticket.end, hasta));
  }
  final iDestino = _reDestino.firstMatch(t)?.start ?? -1;
  if (iDestino >= 0) {
    final resto = t.substring(iDestino);
    final fin = RegExp('REMITENTE').firstMatch(resto)?.start ??
        _reDestinatario.firstMatch(resto)?.start ??
        min(300, resto.length);
    partes.add(resto.substring(0, fin));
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
    leido: leido?.ordenParaCampo ?? '',
    deFotoAnterior: leidoAnterior?.ordenParaCampo ?? '',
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

// ── Nro. de orden ─────────────────────────────────────────────────────────────

/// Validador del campo Nro. de orden: null si es válido. Siempre 9 dígitos
/// ([_largoOrden]).
String? validarOrdenShalom(String? v) {
  final o = (v ?? '').trim();
  if (o.isEmpty) return 'Falta el Nro. de orden';
  if (!RegExp(r'^\d{9}$').hasMatch(o)) return 'El Nro. de orden son 9 números';
  return null;
}

/// Agencia leída del comprobante para mostrarla junto a la venta: primera
/// línea no vacía de [ComprobanteShalom.zonaDestino], sin "DESTINO:".
String agenciaDeZona(String zona) {
  for (final l in zona.split('\n')) {
    final t = _unirEspacios(
        l.replaceFirst(RegExp(r'^\s*DEST[I1L]N[O0]\s*[:;.]?\s*'), ''));
    if (t.isNotEmpty) return t.length > 40 ? t.substring(0, 40) : t;
  }
  return '';
}

/// true si [orden] no cuadra con la última guardada ([ultima], el día
/// [fechaUltima]): las órdenes de Shalom suben con el tiempo (16 000 a
/// 270 000 por día en ago–dic 2026; dentro de una tanda pueden bajar unos
/// cientos). Atrapa una cifra del medio mal leída (5↔6, 6↔8), que cambia la
/// orden en un millón o más; el último dígito no. Sin referencia: false.
bool ordenFueraDeRango({
  required String orden,
  required String? ultima,
  required DateTime? fechaUltima,
  required DateTime hoy,
}) {
  final o = int.tryParse(orden.trim());
  final u = int.tryParse(ultima?.trim() ?? '');
  if (o == null || u == null || fechaUltima == null || orden.trim().length != _largoOrden) {
    return false;
  }
  final d = DateTime.utc(hoy.year, hoy.month, hoy.day)
      .difference(DateTime.utc(fechaUltima.year, fechaUltima.month, fechaUltima.day))
      .inDays;
  final dias = d < 0 ? 0 : d;
  return o < u - 50000 || o > u + 250000 * dias + 300000;
}

// ── Código ────────────────────────────────────────────────────────────────────

/// El código del comprobante son siempre 4 letras y/o números.
const largoCodigoShalom = 4;

/// Aviso ámbar para el campo código, o null si se ve bien. [leido]: la
/// lectura de la foto; si el código del campo es el leído y las dos pasadas
/// no coincidieron, se pide revisarlo.
String? avisoCodigoShalom(String codigo, ComprobanteShalom? leido) {
  final c = codigo.trim().toUpperCase();
  if (c.isEmpty) return null;
  final fuera = c.split('').where((x) => !alfabetoCodigoShalom.contains(x)).toSet();
  if (fuera.isNotEmpty) {
    return 'Shalom no usa ${fuera.join(', ')}: revísalo en el comprobante';
  }
  if (leido != null && leido.codigo == c && !leido.codigoConfirmado) {
    return 'Revisa que coincida con el comprobante';
  }
  return null;
}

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

/// Clave fija que la usuaria alterna con la del mes.
const claveFijaShalom = '0240';

/// "Mes y su doble": diciembre → 1224, enero → 0102.
String claveDelMes(int mes) =>
    mes.toString().padLeft(2, '0') + (mes * 2).toString().padLeft(2, '0');

/// Clave a sugerir hoy. Shalom no deja repetir la clave dos días seguidos y
/// todos los paquetes del día llevan la misma: hoy repite la de hoy; ayer
/// 0240 → la del mes; ayer otra → 0240; sin dato o más atrás → 0240.
String claveSugerida({
  required DateTime hoy,
  String? ultimaClave,
  DateTime? ultimaFecha,
}) {
  if (ultimaClave == null || ultimaClave.isEmpty || ultimaFecha == null) {
    return claveFijaShalom;
  }
  // En UTC para que la diferencia sean días exactos.
  final d = DateTime.utc(hoy.year, hoy.month, hoy.day);
  final u = DateTime.utc(ultimaFecha.year, ultimaFecha.month, ultimaFecha.day);
  final dias = d.difference(u).inDays;
  if (dias == 0) return ultimaClave;
  if (dias == 1) {
    return ultimaClave == claveFijaShalom ? claveDelMes(hoy.month) : claveFijaShalom;
  }
  return claveFijaShalom;
}

// ── Mensaje para la clienta ───────────────────────────────────────────────────

/// Texto que acompaña la foto del comprobante por WhatsApp. La agencia es
/// [agencia] (la de Shalom Pro, ver `agenciaDeShalomPro`) o, sin ella, la
/// dirección guardada en la venta.
String mensajeShalom({
  required OrdenAgrupada orden,
  required String nroOrden,
  required String codigo,
  required String clave,
  String? agencia,
}) {
  final nombre = (orden.comprador ?? '').trim().split(RegExp(r'\s+')).first;
  final deShalom = agencia?.trim() ?? '';
  final lugar = deShalom.isNotEmpty ? deShalom : orden.direccion?.trim() ?? '';
  return [
    'Hola${nombre.isEmpty ? '' : ' $nombre'} 👋 Tu pedido ya salió por Shalom 📦',
    if (lugar.isNotEmpty) '📍 Agencia: $lugar',
    '🔢 Nro. de orden: $nroOrden',
    '🔤 Código: $codigo',
    '🔑 Clave: $clave',
    '¡Gracias por tu compra! 💜',
  ].join('\n');
}

// ── Tanda de vouchers ─────────────────────────────────────────────────────────

/// Varios vouchers guardados uno tras otro reabriendo el sheet: fotos
/// escaneadas juntas o envíos traídos de Shalom Pro ([TandaShalom.dePro]).
/// [fotos]/[envios] empiezan por el actual. [guardadas]: idCompra ya
/// guardados en la tanda, que no se vuelven a sugerir.
class TandaShalom {
  const TandaShalom._({
    required this.fotos,
    required this.envios,
    required this.numero,
    required this.total,
    this.guardadas = const {},
    this.ventas = const {},
    this.saltados = const [],
  });

  /// null si hay menos de 2 fotos (no es tanda).
  static TandaShalom? desde(List<String> fotos) => fotos.length < 2
      ? null
      : TandaShalom._(fotos: fotos, envios: const [], numero: 1, total: fotos.length);

  /// Envíos de Shalom Pro (aunque sea uno: el sheet se abre igual con sus
  /// datos). null si no hay ninguno. [ventas]: orden → idCompra de la venta
  /// que la lista propuso para ese envío.
  static TandaShalom? dePro(
    List<EnvioShalomPro> envios, {
    Map<String, String> ventas = const {},
  }) =>
      envios.isEmpty
          ? null
          : TandaShalom._(
              fotos: const [],
              envios: envios,
              numero: 1,
              total: envios.length,
              ventas: ventas,
            );

  final List<String> fotos;
  final List<EnvioShalomPro> envios;
  final int numero;
  final int total;
  final Set<String> guardadas;

  /// Tanda de Shalom Pro: orden del envío → idCompra propuesto en la lista.
  final Map<String, String> ventas;

  /// Envíos de Shalom Pro que se saltaron sin guardar.
  final List<EnvioShalomPro> saltados;

  /// Foto actual (tanda de fotos).
  String get actual => fotos.isEmpty ? '' : fotos.first;

  /// Envío actual (tanda de Shalom Pro), o null.
  EnvioShalomPro? get envioActual => envios.isEmpty ? null : envios.first;

  /// Ya no queda ninguno por ver.
  bool get terminada => fotos.isEmpty && envios.isEmpty;

  /// Envíos de Shalom Pro que quedaron sin guardar: los saltados y los que
  /// no se llegaron a ver (si la tanda se cerró a medias).
  List<EnvioShalomPro> get sinGuardar => [...saltados, ...envios];

  /// idCompra propuesto para el envío actual (null si ninguno).
  String? get ventaPropuesta {
    final e = envioActual;
    return e == null ? null : ventas[e.orden];
  }

  /// idCompra propuestos para los envíos que vienen después del actual: no
  /// se eligen solos para este.
  Set<String> get ventasReservadas => {
        for (final e in envios.skip(1))
          if (ventas[e.orden] case final id?) id,
      };

  /// La tanda sin el actual, aunque no quede ninguno ([terminada]).
  /// [guardada]: la venta que se guardó con él; null = se saltó.
  TandaShalom avanzar({String? guardada}) => TandaShalom._(
        fotos: fotos.isEmpty ? fotos : fotos.sublist(1),
        envios: envios.isEmpty ? envios : envios.sublist(1),
        numero: numero + 1,
        total: total,
        guardadas: {...guardadas, if (guardada != null) guardada},
        ventas: ventas,
        saltados: [
          ...saltados,
          if (guardada == null && envioActual != null) envioActual!,
        ],
      );

  /// Como [avanzar], pero null si era el último.
  TandaShalom? siguiente({String? guardada}) {
    final t = avanzar(guardada: guardada);
    return t.terminada ? null : t;
  }
}

/// Resumen de una tanda de Shalom Pro que dejó envíos sin guardar (null si
/// no hace falta: tanda de fotos, de un solo envío o sin pendientes).
String? resumenTandaPro(TandaShalom t) {
  if (t.fotos.isNotEmpty || t.total < 2) return null;
  final faltan = t.sinGuardar;
  if (faltan.isEmpty) return null;
  final nombres = [
    for (final e in faltan) e.nombre.isEmpty ? e.orden : e.nombre,
  ].join(', ');
  final g = t.guardadas.length;
  return '${g == 1 ? '1 guardado' : '$g guardados'} · '
      '${faltan.length == 1 ? '1 quedó' : '${faltan.length} quedaron'} sin '
      'guardar: $nombres.';
}
