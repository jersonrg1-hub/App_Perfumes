// Envíos leídos de Shalom Pro (pro.shalom.pe → "Seguimiento de envíos"),
// la página que la usuaria abre con su propia sesión dentro de la app. La
// lectura la hace [jsLeerShalomPro] en la página; aquí se interpreta lo que
// devuelve y se decide qué envíos proponer. Funciones puras, sin I/O.
//
// Ahí orden y código salen como texto exacto: no hace falta OCR. Los
// selectores salen de la página real (dic 2026); si Shalom la rediseña, la
// lectura devuelve 0 filas y la app avisa que se use el escaneo.

import 'dart:convert';

import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/models/orden_agrupada.dart';

const urlSeguimientoShalomPro = 'https://pro.shalom.pe/seguimientoenvios';

/// Host de Shalom Pro: solo ahí se inyecta la lectura.
const hostShalomPro = 'pro.shalom.pe';

/// Dominios a los que el navegador interno puede ir en la página principal
/// (con sus subdominios). Fuera de ellos no se navega: un enlace o
/// redirección rara no saca a la usuaria (con su sesión) a otro sitio.
const _dominiosShalom = ['shalom.pe', 'shalom.com.pe'];

/// Si el navegador interno puede abrir [u] como página principal: solo
/// https a Shalom (y about:blank, que usa el propio WebView). Los marcos
/// internos (reCAPTCHA de Google) no pasan por aquí.
bool navegacionPermitidaShalomPro(Uri? u) {
  if (u == null) return false;
  if (u.scheme == 'about') return true;
  if (u.scheme != 'https') return false;
  final host = u.host.toLowerCase();
  return _dominiosShalom.any((d) => host == d || host.endsWith('.$d'));
}

/// Si [u] es una página de Shalom Pro (https), donde se puede leer.
bool esPaginaShalomPro(Uri? u) =>
    u != null && u.scheme == 'https' && u.host.toLowerCase() == hostShalomPro;

/// Handler de JS por el que [jsLeerShalomPro] avisa cuántos "Ver detalle"
/// lleva: `(n, total)`.
const handlerProgresoShalomPro = 'progresoShalomPro';

/// Un envío activo de Shalom Pro.
class EnvioShalomPro {
  const EnvioShalomPro({
    required this.orden,
    required this.codigo,
    this.estado = '',
    this.nombre = '',
    this.dni = '',
    this.celular = '',
    this.destino = '',
    this.fecha = '',
  });

  final String orden;
  final String codigo;

  /// "En origen", "En transito", "En reparto", "En destino".
  final String estado;

  /// Nombres del destinatario (la tabla no trae los apellidos).
  final String nombre;
  final String dni;
  final String celular;

  /// Agencia y dirección de destino (del panel "Ver detalle").
  final String destino;
  final String fecha;

  /// Con el celular y destino de [otro] (misma orden, leída antes) si a
  /// este le faltan: el detalle no se vuelve a abrir.
  EnvioShalomPro conDetalleDe(EnvioShalomPro? otro) =>
      otro == null || otro.orden != orden || (celular.isNotEmpty && destino.isNotEmpty)
          ? this
          : EnvioShalomPro(
              orden: orden,
              codigo: codigo,
              estado: estado,
              nombre: nombre,
              dni: dni,
              celular: celular.isNotEmpty ? celular : otro.celular,
              destino: destino.isNotEmpty ? destino : otro.destino,
              fecha: fecha,
            );

  /// Ya trae lo que da "Ver detalle".
  bool get tieneDetalle => celular.isNotEmpty || destino.isNotEmpty;

  /// Como lectura de comprobante: orden y código confirmados (texto exacto),
  /// para reutilizar [aplicarLectura] y [candidatasShalom].
  ComprobanteShalom get comoComprobante => ComprobanteShalom(
        orden: orden,
        ordenConfirmada: true,
        codigo: codigo,
        codigoConfirmado: true,
        destinatario: nombre.toUpperCase(),
        telefono: celular,
        zonaDestino: destino.toUpperCase(),
      );
}

/// Lo que devolvió [jsLeerShalomPro], ya interpretado.
class LecturaShalomPro {
  const LecturaShalomPro({
    this.envios = const [],
    this.filas = 0,
    this.sesionCerrada = false,
    this.conDetalle = 0,
    this.total,
  });

  final List<EnvioShalomPro> envios;

  /// Filas o tarjetas de envío que había en la página. Si hay filas pero
  /// ningún envío válido, Shalom cambió su página.
  final int filas;

  /// La página pedía iniciar sesión.
  final bool sesionCerrada;

  /// Envíos a los que se pudo abrir "Ver detalle" (celular y destino).
  final int conDetalle;

  /// Suma de los contadores de la página ("En origen(0)", "En transito(1)"…):
  /// cuántos envíos dice Shalom que hay. Null si no se encontraron.
  final int? total;
}

/// Interpreta el JSON de [jsLeerShalomPro]: `{sesion, filas, envios: [...]}`
/// (o solo la lista). Descarta envíos sin orden de 9 dígitos o sin código de
/// 4 caracteres: nunca adivina. JSON inválido: lectura vacía.
LecturaShalomPro lecturaDeShalomPro(String? json) {
  if (json == null || json.trim().isEmpty) return const LecturaShalomPro();
  final Object? datos;
  try {
    datos = jsonDecode(json);
  } on FormatException {
    return const LecturaShalomPro();
  }
  final Object? lista;
  var filas = 0;
  var sesionCerrada = false;
  int? total;
  if (datos is Map) {
    lista = datos['envios'];
    filas = datos['filas'] is int ? datos['filas'] as int : 0;
    sesionCerrada = datos['sesion'] == false;
    total = datos['total'] is int ? datos['total'] as int : null;
  } else {
    lista = datos;
  }
  if (lista is! List) {
    return LecturaShalomPro(
        filas: filas, sesionCerrada: sesionCerrada, total: total);
  }
  if (datos is List) filas = lista.length;

  String campo(Map m, String k) =>
      (m[k] ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  final vistos = <String>{};
  final envios = <EnvioShalomPro>[];
  var conDetalle = 0;
  for (final d in lista) {
    if (d is! Map) continue;
    final orden = _ordenDe(campo(d, 'orden'));
    final codigo = _codigoDe(campo(d, 'codigo'));
    if (validarOrdenShalom(orden) != null || validarCodigoShalom(codigo) != null) continue;
    if (!vistos.add(orden)) continue;
    if (campo(d, 'celular').isNotEmpty || campo(d, 'destino').isNotEmpty) conDetalle++;
    envios.add(EnvioShalomPro(
      orden: orden,
      codigo: codigo,
      estado: campo(d, 'estado'),
      nombre: campo(d, 'nombre'),
      dni: campo(d, 'dni').replaceAll(RegExp(r'\D'), ''),
      celular: campo(d, 'celular').replaceAll(RegExp(r'\D'), ''),
      destino: campo(d, 'destino'),
      fecha: campo(d, 'fecha'),
    ));
  }
  return LecturaShalomPro(
    envios: envios,
    filas: filas,
    sesionCerrada: sesionCerrada,
    conDetalle: conDetalle,
    total: total,
  );
}

/// Qué decir cuando la lectura no trajo ningún envío. [fallo]: el JS no
/// terminó (error o más de 2 minutos).
String mensajeLecturaVacia(
  LecturaShalomPro l, {
  required bool enSeguimiento,
  bool fallo = false,
}) {
  if (l.sesionCerrada) {
    return 'Shalom Pro pide iniciar sesión. Entra con tu cuenta y vuelve a '
        'tocar "Leer envíos".';
  }
  if (l.filas > 0) {
    return 'Vi ${l.filas} envíos pero no pude leer su orden y código: Shalom '
        'cambió su página. Mientras tanto usa "Escanear".';
  }
  if (fallo) {
    return 'No pude leer la página. Recárgala y vuelve a intentar; si sigue '
        'igual, usa "Escanear".';
  }
  if (!enSeguimiento) {
    return 'Abre "Seguimiento de envíos" (botón del camión arriba) y vuelve '
        'a tocar "Leer envíos".';
  }
  return 'No hay envíos en Seguimiento de envíos.';
}

/// Solo los envíos de [lecturaDeShalomPro].
List<EnvioShalomPro> enviosDeShalomPro(String? json) =>
    lecturaDeShalomPro(json).envios;

/// La orden de un texto como "N° Orden: 123456789": exactamente 9 dígitos
/// seguidos; si no los hay, el texto tal cual (y no pasará la validación).
String _ordenDe(String t) {
  final s = t.replaceAll(' ', '');
  return RegExp(r'(?<!\d)\d{9}(?!\d)').firstMatch(s)?.group(0) ?? s;
}

/// El código de un texto como "Cód: 4K7P": los 4 últimos caracteres si son
/// letras o números; si no, el texto tal cual (y no pasará la validación).
String _codigoDe(String t) {
  final s = t.replaceAll(' ', '').toUpperCase();
  if (s.length == 4) return s;
  final m = RegExp(r'[:.]([A-Z0-9]{4})$').firstMatch(s);
  return m?.group(1) ?? s;
}

/// Un envío de Shalom Pro con la venta pendiente que más se le parece.
class PropuestaShalomPro {
  const PropuestaShalomPro(this.envio, this.venta, {required this.probable});
  final EnvioShalomPro envio;

  /// La pendiente sin comprobante más parecida (null si no hay ninguna).
  final OrdenAgrupada? venta;

  /// La venta coincide en nombre y agencia: va marcada por defecto.
  final bool probable;
}

/// Qué envíos de Shalom Pro proponer: los que no están guardados aún en
/// ninguna venta ([ordenesGuardadas]: las de Pendientes más las que la app
/// recuerda haber guardado), cada uno con su venta pendiente sin comprobante
/// más parecida. Primero los probables. Una venta se propone a un solo envío.
List<PropuestaShalomPro> propuestasShalomPro(
  List<EnvioShalomPro> envios, {
  required List<OrdenAgrupada> pendientes,
  required Set<String> ordenesGuardadas,
}) {
  final guardadas = ordenesYaGuardadas(pendientes, ordenesGuardadas);
  final sinComprobante =
      pendientes.where((p) => (p.shalomOrden ?? '').trim().isEmpty).toList();
  final usadas = <String>{};
  final out = <PropuestaShalomPro>[];
  for (final e in envios.where((e) => !guardadas.contains(e.orden))) {
    final libres =
        sinComprobante.where((p) => !usadas.contains(p.idCompra)).toList();
    final candidatas = candidatasShalom(e.comoComprobante, libres);
    final elegida = eleccionAutomatica(candidatas);
    final mejor = candidatas.isEmpty ? null : candidatas.first;
    if (elegida != null) usadas.add(elegida.idCompra);
    out.add(PropuestaShalomPro(
      e,
      elegida ?? (mejor != null && mejor.coincideNombre ? mejor.orden : null),
      probable: elegida != null,
    ));
  }
  // Sin sort: List.sort no garantiza mantener el orden de la página.
  return [
    ...out.where((p) => p.probable),
    ...out.where((p) => !p.probable),
  ];
}

/// Órdenes Shalom que ya están en alguna venta: las de [pendientes] más
/// [ordenesGuardadas]. A esas ni se les abre "Ver detalle" ni se proponen.
Set<String> ordenesYaGuardadas(
  List<OrdenAgrupada> pendientes,
  Set<String> ordenesGuardadas,
) =>
    {
      ...ordenesGuardadas,
      for (final p in pendientes)
        if ((p.shalomOrden ?? '').trim().isNotEmpty) p.shalomOrden!.trim(),
    };

/// Lee "Seguimiento de envíos": la tabla de escritorio (`.shipment-row`) y,
/// si no está, las tarjetas de celular (`.shipment-card`); las dos vistas
/// están siempre en la página y una va oculta. Por cada envío abre "Ver
/// detalle" para sacar celular y destino, con tope de tiempo: sin detalle
/// solo se pierde ayuda para elegir la venta, nunca orden ni código.
/// Argumento `lectura`: id de esta lectura; al empezar otra (o al
/// cortarla con [jsCortarLecturaShalomPro]) esta deja de abrir detalles.
/// Argumento `saltar` (lista de órdenes): a esas no se les abre el
/// detalle (ya guardadas, o con detalle leído antes en esta sesión), así el
/// tiempo se va en los envíos nuevos. Avisa el avance por
/// [handlerProgresoShalomPro].
///
/// Argumento `sinDetalle` (opcional, true): no abre ningún "Ver detalle"
/// (revisión de Agradecer: solo hacen falta las órdenes).
///
/// Devuelve `{sesion, vista, filas, total, envios: [{estado, orden, codigo,
/// nombre, dni, fecha, celular, destino}]}`; `total` = suma de los
/// contadores "En origen(n)", "En transito(n)"… de la página, o null. Para `callAsyncJavaScript`: el cuerpo de
/// una función async. Nunca rellena orden o código con texto suelto de la
/// página: si no los encuentra en su sitio, ese envío no sale.
const jsLeerShalomPro = r'''
const esperar = (ms) => new Promise((r) => setTimeout(r, ms));
// innerText de lo oculto (display:none) devuelve vacío en algunos WebView:
// textContent siempre trae el texto.
const texto = (el) => (el ? (el.innerText || el.textContent || '') : '').replace(/\s+/g, ' ').trim();
const hijos = (el) => (el ? [...el.children].map(texto) : []);
const pideSesion = () => !!document.querySelector('input[type="password"]');
// La orden de 9 dígitos de un texto como "N° Orden: 123456789".
const nueve = (t) => ((t || '').replace(/\s/g, '').match(/(?<!\d)\d{9}(?!\d)/) || [''])[0];
const yaGuardadas = new Set(typeof saltar !== 'undefined' && Array.isArray(saltar) ? saltar : []);
const soloLista = typeof sinDetalle !== 'undefined' && !!sinDetalle;
// Una sola lectura a la vez: si la app empieza otra (o corta esta por
// tiempo), la anterior deja de abrir detalles y termina con lo que tenga.
const miLectura = typeof lectura !== 'undefined' ? lectura : String(Date.now());
window.__lecturaShalomPro = miLectura;
const cortada = () => window.__lecturaShalomPro !== miLectura;
const avisar = (n, total) => {
  try {
    const p = window.flutter_inappwebview.callHandler('progresoShalomPro', n, total);
    if (p && p.catch) p.catch(() => {});
  } catch (_) {}
};

// Vue trae los envíos después de abrir la página: esperar hasta ~8 s.
let filas = [];
let tarjetas = [];
for (let i = 0; i < 40; i++) {
  filas = [...document.querySelectorAll('.shipment-row')];
  tarjetas = [...document.querySelectorAll('.shipment-card')];
  if (filas.length || tarjetas.length || cortada()) break;
  if (pideSesion()) return JSON.stringify({ sesion: false, filas: 0, envios: [] });
  await esperar(200);
}

const envios = [];
let vista = 'ninguna';
if (filas.length) {
  vista = 'tabla';
  for (const r of filas) {
    const rec = hijos(r.querySelector('.recipient-info'));
    const cont = hijos(r.querySelector('.content-info'));
    envios.push({
      estado: texto(r.querySelector('.col-status')),
      orden: texto(r.querySelector('.order-number')),
      codigo: texto(r.querySelector('.code-value')),
      nombre: rec[0] || '',
      dni: (rec[1] || '').replace(/^\D*/, ''),
      fecha: cont[1] || '',
      celular: '',
      destino: '',
      ver: r.querySelector('.link-detail'),
    });
  }
} else if (tarjetas.length) {
  vista = 'tarjetas';
  for (const c of tarjetas) {
    const rec = hijos(c.querySelector('.shipment-card__recipient'));
    envios.push({
      estado: texto(c.querySelector('.shipment-card__status-pill')).replace(/^Estado:\s*/i, ''),
      orden: texto(c.querySelector('.shipment-card__order-label:not(.shipment-card__order-label--code) strong')),
      codigo: texto(c.querySelector('.shipment-card__order-label--code strong')),
      nombre: rec[0] || '',
      dni: (rec[1] || '').replace(/^\D*/, ''),
      fecha: texto(c.querySelector('.shipment-card__date')),
      celular: '',
      destino: '',
      ver: null,
    });
  }
}

// Tarjeta de celular de cada orden: en la vista de celular "Ver detalle"
// no abre el panel lateral, despliega la tarjeta.
const tarjetaDe = {};
for (const c of tarjetas) {
  const o = texto(c.querySelector('.shipment-card__order-label:not(.shipment-card__order-label--code) strong'));
  if (o) tarjetaDe[o] = c;
}
const visible = (el) => !!el && getComputedStyle(el).display !== 'none' && el.getClientRects().length > 0;

// Despliega la tarjeta, lee "Destinatario" (CEL) y "Destino" y la vuelve a
// plegar si estaba plegada.
const detalleTarjeta = async (c, e) => {
  const btn = c.querySelector('.shipment-card__detail-btn');
  if (!btn) return false;
  const abierta = () => [...c.querySelectorAll('.shipment-card__section-title')]
    .some((x) => /^destino$/i.test(texto(x)));
  const yaAbierta = abierta();
  if (!yaAbierta) btn.click();
  for (let i = 0; i < 20 && !abierta(); i++) await esperar(100);
  if (!abierta()) return false;
  for (const sec of c.querySelectorAll('.shipment-card__section')) {
    const titulo = texto(sec.querySelector('.shipment-card__section-title'));
    if (/^destino$/i.test(titulo)) {
      e.destino = [...sec.querySelectorAll('.shipment-card__section-content')].map(texto).join(' / ');
    }
    for (const l of sec.querySelectorAll('.shipment-card__label-medium')) {
      if (/CEL/i.test(texto(l))) e.celular = texto(l.parentElement).replace(texto(l), '');
    }
  }
  if (!yaAbierta) btn.click();
  return true;
};

// Panel lateral de la vista de escritorio.
const detallePanel = async (e) => {
  if (!e.ver) return false;
  e.ver.click();
  let ok = false;
  for (let i = 0; i < 30 && !ok; i++) {
    await esperar(150);
    const d = document.querySelector('.drawer__content');
    // Solo el panel de ESTE envío: el anterior pudo quedar abierto.
    if (d && texto(d).includes(e.orden)) {
      ok = true;
      for (const f of d.querySelectorAll('.drawer__inline-field')) {
        if (/CEL/i.test(texto(f.querySelector('.drawer__label-medium')))) {
          e.celular = texto(f.querySelector('.drawer__text-medium'));
        }
      }
      for (const f of d.querySelectorAll('.drawer__field')) {
        if (/^destino$/i.test(texto(f.querySelector('.drawer__field-title')))) {
          e.destino = [...f.querySelectorAll('.drawer__field-content')].map(texto).join(' / ');
        }
      }
    }
  }
  const cerrar = document.querySelector('.drawer__close-btn');
  if (cerrar) cerrar.click();
  // Esperar a que el panel se vaya antes de abrir el siguiente.
  for (let i = 0; i < 10 && document.querySelector('.drawer__content'); i++) {
    await esperar(150);
  }
  return ok;
};

// "Ver detalle" de la vista que se ve (tarjeta en celular, panel en
// escritorio; si una falla, la otra), solo de los que no vienen en `saltar`.
// Como mucho 60 s en total; si los 2 primeros no abren (o 3 seguidos), se
// deja y se devuelve lo de la lista.
const porVer = soloLista ? [] : envios.filter((e) => e.orden && !yaGuardadas.has(nueve(e.orden)));
const inicio = Date.now();
let fallidos = 0;
let seguidos = 0;
let abiertos = 0;
for (let i = 0; i < porVer.length; i++) {
  const e = porVer[i];
  if (Date.now() - inicio > 60000 || cortada()) break;
  if ((fallidos >= 2 && abiertos === 0) || seguidos >= 3) break;
  avisar(i + 1, porVer.length);
  let ok = false;
  try {
    const c = tarjetaDe[e.orden];
    if (c && visible(c)) ok = await detalleTarjeta(c, e);
    if (!ok) ok = await detallePanel(e);
    if (!ok && c && !visible(c)) ok = await detalleTarjeta(c, e);
  } catch (_) {
    ok = false;
  }
  if (ok) {
    abiertos++;
    seguidos = 0;
  } else {
    fallidos++;
    seguidos++;
  }
}

// Contadores de los filtros de arriba: cuántos envíos dice Shalom que hay,
// para saber si se leyeron todos.
let total = null;
const contadores = /En\s+(origen|tr[aá]nsito|reparto|destino)\s*\(\s*(\d+)\s*\)/gi;
const vistosContador = new Set();
for (const m of (document.body ? document.body.innerText || '' : '').matchAll(contadores)) {
  const k = m[1].toLowerCase().replace('á', 'a');
  if (vistosContador.has(k)) continue;
  vistosContador.add(k);
  total = (total || 0) + parseInt(m[2], 10);
}

return JSON.stringify({
  sesion: !pideSesion(),
  vista,
  filas: envios.length,
  total,
  envios: envios.map(({ ver, ...e }) => e),
});
''';

/// Corta la lectura en curso (la que se pasó de tiempo en la app): deja de
/// abrir "Ver detalle" y no choca con la siguiente.
const jsCortarLecturaShalomPro = 'window.__lecturaShalomPro = null;';
