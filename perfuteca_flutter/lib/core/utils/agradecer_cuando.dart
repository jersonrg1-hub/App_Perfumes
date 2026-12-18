// Cuándo se puede agradecer una orden ya entregada. Funciones puras, sin I/O.
//
// - Motorizado: la usuaria marca Entregado el día que entrega el paquete al
//   motorizado y agradece desde el día siguiente (domingos incluidos). Si la
//   venta es vieja y no tiene Fecha_Entregado, el envío se estima desde la
//   fecha de venta: lun–vie → día siguiente; sábado y domingo → lunes.
// - Shalom: Entregado = dejado en la agencia de origen. Se agradece cuando el
//   cliente ya lo recogió, es decir, cuando su orden YA NO aparece en
//   "Seguimiento de envíos" de Shalom Pro (ver [revisarRecogidos]).
// - Otros: siempre listo (como antes).

import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/models/grupo_envio.dart';
import 'package:perfuteca/models/orden_agrupada.dart';

/// 'yyyy-mm-dd...' → fecha local a medianoche. Null si no se puede leer.
DateTime? _dia(String? s) {
  final d = s == null ? null : DateTime.tryParse(s.trim());
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

/// Suma días de calendario (sin Duration: un cambio de horario no corre el día).
DateTime _mas(DateTime d, int dias) => DateTime(d.year, d.month, d.day + dias);

/// Día en que salió (o se estima que salió) el pedido por motorizado. Null si
/// no hay ninguna fecha legible.
DateTime? diaEnvioMotorizado({String? fechaEntregado, String? fechaVenta}) {
  final entregado = _dia(fechaEntregado);
  if (entregado != null) return entregado;
  final venta = _dia(fechaVenta);
  if (venta == null) return null;
  return switch (venta.weekday) {
    DateTime.saturday => _mas(venta, 2),
    _ => _mas(venta, 1), // lun–vie → mañana; domingo → lunes
  };
}

/// Día desde el que se puede agradecer un pedido por motorizado: el siguiente
/// al envío. Null si no hay fecha legible (entonces se considera listo).
DateTime? diaAgradecerMotorizado({String? fechaEntregado, String? fechaVenta}) {
  final envio = diaEnvioMotorizado(
      fechaEntregado: fechaEntregado, fechaVenta: fechaVenta);
  return envio == null ? null : _mas(envio, 1);
}

/// Clave con la que se recuerda una orden Shalom: su Nro. de orden, o
/// 'id:<idCompra>' si no lo tiene (marcada a mano con "Ya lo recogió").
String claveShalom(OrdenAgrupada o) {
  final orden = o.shalomOrden?.trim() ?? '';
  return orden.isNotEmpty ? orden : 'id:${o.idCompra}';
}

/// true si la orden Shalom tiene Nro. de orden para revisarla en Shalom Pro.
bool tieneOrdenShalom(OrdenAgrupada o) =>
    o.shalomOrden?.trim().isNotEmpty ?? false;

enum EsperaAgradecer {
  /// Se puede agradecer hoy.
  listo,

  /// Motorizado: todavía no es el día ([Espera.desde]).
  desde,

  /// Shalom: la última revisión la vio en Seguimiento (no recogida).
  enCamino,

  /// Shalom: tiene orden pero aún no se revisó en Shalom Pro.
  sinRevisar,

  /// Shalom: sin Nro. de orden guardado; se marca a mano.
  sinOrden,
}

typedef Espera = ({EsperaAgradecer tipo, DateTime? desde});

const Espera _listo = (tipo: EsperaAgradecer.listo, desde: null);

/// Si la orden se puede agradecer [hoy] y, si no, por qué.
/// [recogidas] y [enCamino]: claves ([claveShalom]) de la revisión guardada.
Espera esperaAgradecer(
  OrdenAgrupada o, {
  required DateTime hoy,
  required Set<String> recogidas,
  required Set<String> enCamino,
}) {
  switch (GrupoEnvio.de(o.tipoEnvio)) {
    case GrupoEnvio.motorizado:
      final desde = diaAgradecerMotorizado(
          fechaEntregado: o.fechaEntregado, fechaVenta: o.fecha);
      final hoyDia = DateTime(hoy.year, hoy.month, hoy.day);
      if (desde == null || !desde.isAfter(hoyDia)) return _listo;
      return (tipo: EsperaAgradecer.desde, desde: desde);
    case GrupoEnvio.shalom:
      final clave = claveShalom(o);
      if (recogidas.contains(clave)) return _listo;
      if (!tieneOrdenShalom(o)) {
        return (tipo: EsperaAgradecer.sinOrden, desde: null);
      }
      if (enCamino.contains(clave)) {
        return (tipo: EsperaAgradecer.enCamino, desde: null);
      }
      return (tipo: EsperaAgradecer.sinRevisar, desde: null);
    case GrupoEnvio.otros:
      return _listo;
  }
}

/// Desde qué hecho se cuenta la antigüedad de una orden por agradecer.
enum DesdeCuando {
  /// Motorizado: día de la entrega al motorizado (o estimado por la venta).
  recibio,

  /// Shalom: día en que la revisión la vio recogida (o se marcó a mano).
  recogio,

  /// Shalom sin día de recogida: día en que se dejó en la agencia
  /// (Fecha_Entregado).
  envio,

  /// Sin otro dato: fecha de venta.
  compro,
}

typedef Antiguedad = ({int dias, DesdeCuando desde});

/// Días desde que el cliente tiene el pedido (no desde la venta): así un
/// Shalom recogido hoy, vendido hace 3 semanas, no se da por "tarde".
/// [recogidaEl]: día de recogida por [claveShalom]. Nunca negativo; null si
/// no hay ninguna fecha legible.
Antiguedad? antiguedadAgradecer(
  OrdenAgrupada o, {
  required DateTime hoy,
  required Map<String, DateTime> recogidaEl,
}) {
  final (DateTime? dia, DesdeCuando desde) =
      switch (GrupoEnvio.de(o.tipoEnvio)) {
    GrupoEnvio.motorizado => (
        diaEnvioMotorizado(
            fechaEntregado: o.fechaEntregado, fechaVenta: o.fecha),
        DesdeCuando.recibio,
      ),
    GrupoEnvio.shalom when recogidaEl[claveShalom(o)] != null => (
        recogidaEl[claveShalom(o)],
        DesdeCuando.recogio,
      ),
    GrupoEnvio.shalom when _dia(o.fechaEntregado) != null => (
        _dia(o.fechaEntregado),
        DesdeCuando.envio,
      ),
    _ => (_dia(o.fecha), DesdeCuando.compro),
  };
  if (dia == null) return null;
  final hoyDia = DateTime.utc(hoy.year, hoy.month, hoy.day);
  final dias =
      hoyDia.difference(DateTime.utc(dia.year, dia.month, dia.day)).inDays;
  return (dias: dias < 0 ? 0 : dias, desde: desde);
}

/// Órdenes Shalom a revisar en Shalom Pro: con Nro. de orden y aún no
/// recogidas (Nro. de orden → código guardado, para [revisarRecogidos]).
Map<String, String?> ordenesPorRevisar(
  Iterable<OrdenAgrupada> ordenes, {
  required Set<String> recogidas,
}) =>
    {
      for (final o in ordenes)
        if (GrupoEnvio.de(o.tipoEnvio) == GrupoEnvio.shalom &&
            tieneOrdenShalom(o) &&
            !recogidas.contains(claveShalom(o)))
          claveShalom(o): o.shalomCodigo,
    };

/// Resultado de revisar Seguimiento de envíos contra las órdenes por agradecer.
class ResultadoRevisionShalom {
  const ResultadoRevisionShalom({
    this.recogidas = const {},
    this.enCamino = const {},
    this.requiereConfirmar = false,
    this.error,
  });

  /// Órdenes que ya no están en Seguimiento: el cliente las recogió.
  final Set<String> recogidas;

  /// Órdenes que siguen en Seguimiento.
  final Set<String> enCamino;

  /// Seguimiento salió vacío: marcar todas como recogidas solo si la usuaria
  /// confirma que no tiene envíos en camino.
  final bool requiereConfirmar;

  /// La lectura no sirve para decidir (sesión, página cambiada, incompleta,
  /// fallo): no se cambia nada y se muestra esto.
  final String? error;

  bool get ok => error == null;
}

/// Decide cuáles de [ordenes] (Nro. de orden → código guardado, de las
/// Shalom por agradecer) ya se recogieron según la lectura de Seguimiento de
/// envíos. Una orden sigue en camino si su Nro. de orden O su código aparecen
/// en la página: así una orden guardada con un dígito mal leído (escaneo del
/// comprobante) no se da por recogida solo porque no coincide. Como "no está
/// en la página" significa recogida, cualquier lectura dudosa da [error] y no
/// marca nada: nunca se da por recogido algo por un fallo de lectura.
ResultadoRevisionShalom revisarRecogidos(
  LecturaShalomPro lectura, {
  required Map<String, String?> ordenes,
  bool fallo = false,
  bool enSeguimiento = true,
}) {
  ResultadoRevisionShalom error(String m) => ResultadoRevisionShalom(error: m);
  if (lectura.sesionCerrada) {
    return error('Shalom Pro pide iniciar sesión. Entra con tu cuenta y vuelve '
        'a tocar "Revisar envíos".');
  }
  if (fallo) {
    return error('No pude leer la página. Recárgala y vuelve a intentar.');
  }
  if (!enSeguimiento) {
    return error('Abre "Seguimiento de envíos" (botón del camión arriba) y '
        'vuelve a tocar "Revisar envíos".');
  }
  // Cada fila de la página debe dar un envío válido: si alguna no se pudo
  // leer, su orden "faltaría" y se daría por recogida sin estarlo.
  if (lectura.filas > lectura.envios.length) {
    return error(lectura.envios.isEmpty
        ? 'Vi ${lectura.filas} envíos pero no pude leer su orden: Shalom '
            'cambió su página. No marqué nada.'
        : 'No pude leer ${lectura.filas - lectura.envios.length} de los '
            '${lectura.filas} envíos de la página. No marqué nada; recarga y '
            'vuelve a intentar.');
  }
  final total = lectura.total;
  if (total != null && total > lectura.envios.length) {
    return error('Shalom dice que tienes $total envíos en camino pero solo '
        'pude leer ${lectura.envios.length}. Elige "Todos" arriba en la '
        'página y vuelve a tocar "Revisar envíos". No marqué nada.');
  }
  if (lectura.envios.isEmpty) {
    return ResultadoRevisionShalom(
      recogidas: {...ordenes.keys},
      requiereConfirmar: true,
    );
  }
  final leidas = {for (final e in lectura.envios) e.orden};
  final codigos = {for (final e in lectura.envios) e.codigo.toUpperCase()};
  bool enPagina(MapEntry<String, String?> o) =>
      leidas.contains(o.key) ||
      codigos.contains((o.value ?? '').trim().toUpperCase());
  return ResultadoRevisionShalom(
    recogidas: {
      for (final o in ordenes.entries)
        if (!enPagina(o)) o.key,
    },
    enCamino: {
      for (final o in ordenes.entries)
        if (enPagina(o)) o.key,
    },
  );
}
