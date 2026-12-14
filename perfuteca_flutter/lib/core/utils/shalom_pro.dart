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

/// Interpreta el JSON de [jsLeerShalomPro]. Descarta filas sin orden de 9
/// dígitos o sin código de 4 caracteres. JSON inválido: lista vacía.
List<EnvioShalomPro> enviosDeShalomPro(String? json) {
  if (json == null || json.trim().isEmpty) return const [];
  final Object? datos;
  try {
    datos = jsonDecode(json);
  } on FormatException {
    return const [];
  }
  if (datos is! List) return const [];
  String campo(Map m, String k) =>
      (m[k] ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  final vistos = <String>{};
  final envios = <EnvioShalomPro>[];
  for (final d in datos) {
    if (d is! Map) continue;
    final orden = campo(d, 'orden').replaceAll(' ', '');
    final codigo = campo(d, 'codigo').replaceAll(' ', '').toUpperCase();
    if (validarOrdenShalom(orden) != null || validarCodigoShalom(codigo) != null) continue;
    if (!vistos.add(orden)) continue;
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
  return envios;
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
  final guardadas = {
    ...ordenesGuardadas,
    for (final p in pendientes)
      if ((p.shalomOrden ?? '').trim().isNotEmpty) p.shalomOrden!.trim(),
  };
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

/// Lee la tabla de "Seguimiento de envíos" y, por cada fila, abre "Ver
/// detalle" para sacar celular y destino. Devuelve un JSON con una lista de
/// {estado, orden, codigo, nombre, dni, fecha, celular, destino}. Para
/// `callAsyncJavaScript`: el cuerpo de una función async.
const jsLeerShalomPro = r'''
const esperar = (ms) => new Promise((r) => setTimeout(r, ms));
const texto = (el) => ((el && el.innerText) || '').trim();
const hijos = (el) => (el ? [...el.children].map(texto) : []);
const filas = [...document.querySelectorAll('.shipment-row')];
const out = [];
for (const r of filas) {
  const rec = hijos(r.querySelector('.recipient-info'));
  const cont = hijos(r.querySelector('.content-info'));
  const e = {
    estado: texto(r.querySelector('.col-status')),
    orden: texto(r.querySelector('.order-number')),
    codigo: texto(r.querySelector('.code-value')),
    nombre: rec[0] || '',
    dni: (rec[1] || '').replace(/^\D*/, ''),
    fecha: cont[1] || '',
    celular: '',
    destino: '',
  };
  const ver = r.querySelector('.link-detail');
  if (ver && e.orden) {
    ver.click();
    for (let i = 0; i < 30; i++) {
      await esperar(150);
      const d = document.querySelector('.drawer__content');
      if (d && texto(d).includes(e.orden)) {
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
        break;
      }
    }
    const cerrar = document.querySelector('.drawer__close-btn');
    if (cerrar) cerrar.click();
    await esperar(250);
  }
  out.push(e);
}
return JSON.stringify(out);
''';
