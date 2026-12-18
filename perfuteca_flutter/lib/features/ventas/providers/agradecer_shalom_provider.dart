// Revisión de Shalom para Agradecer: qué órdenes ya recogió el cliente y
// cuáles siguen en Seguimiento de envíos. Vive en el celular
// (SharedPreferences): la app la usa una sola persona en un solo equipo.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/agradecer_cuando.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RevisionShalom {
  const RevisionShalom({
    this.recogidas = const {},
    this.recogidaEl = const {},
    this.enCamino = const {},
    this.ultima,
  });

  /// Claves ([claveShalom]) confirmadas como recogidas.
  final Set<String> recogidas;

  /// Día (a medianoche) en que se vio recogida cada clave de [recogidas]:
  /// desde ahí cuenta la antigüedad del agradecimiento.
  final Map<String, DateTime> recogidaEl;

  /// Claves vistas en Seguimiento en la última revisión válida.
  final Set<String> enCamino;

  /// Cuándo fue la última revisión en Shalom Pro.
  final DateTime? ultima;
}

const _kRecogidas = 'agradecer_shalom_recogidas';
// 'clave|yyyy-mm-dd' por recogida.
const _kRecogidaEl = 'agradecer_shalom_recogida_el';
const _kEnCamino = 'agradecer_shalom_en_camino';
const _kUltima = 'agradecer_shalom_ultima';

class RevisionShalomNotifier extends AsyncNotifier<RevisionShalom> {
  @override
  Future<RevisionShalom> build() async {
    final p = await SharedPreferences.getInstance();
    final ultimaTxt = p.getString(_kUltima);
    final ultima = ultimaTxt == null ? null : DateTime.tryParse(ultimaTxt);
    final recogidas = {...?p.getStringList(_kRecogidas)};
    final recogidaEl = <String, DateTime>{};
    for (final par in p.getStringList(_kRecogidaEl) ?? const <String>[]) {
      final i = par.lastIndexOf('|');
      final dia = i < 0 ? null : DateTime.tryParse(par.substring(i + 1));
      if (dia != null) recogidaEl[par.substring(0, i)] = dia;
    }
    // Recogidas guardadas antes de recordar el día: la última revisión es
    // la mejor aproximación. Solo la primera vez (aún sin la clave nueva):
    // después, una recogida sin día se queda sin día (cuenta desde la venta)
    // en vez de tomar el de una revisión posterior.
    if (ultima != null && !p.containsKey(_kRecogidaEl)) {
      for (final c in recogidas) {
        recogidaEl.putIfAbsent(c, () => _dia(ultima));
      }
    }
    return RevisionShalom(
      recogidas: recogidas,
      recogidaEl: Map.fromEntries(
          recogidaEl.entries.where((e) => recogidas.contains(e.key))),
      enCamino: {...?p.getStringList(_kEnCamino)},
      ultima: ultima,
    );
  }

  static DateTime _dia(DateTime t) => DateTime(t.year, t.month, t.day);

  /// [antes] + [nuevas] (con día [cuando] si no tenían), podado a [vigentes].
  static Map<String, DateTime> _conDia(
    Map<String, DateTime> antes,
    Iterable<String> nuevas,
    DateTime cuando,
    Set<String> vigentes,
  ) =>
      {
        for (final e in antes.entries)
          if (vigentes.contains(e.key)) e.key: e.value,
        for (final c in nuevas)
          if (vigentes.contains(c) && !antes.containsKey(c)) c: _dia(cuando),
      };

  /// Guarda una revisión válida. Recogidas se suman a las de antes; "en
  /// camino" se reemplaza. Ambas se podan a [vigentes] (claves de las Shalom
  /// que siguen por agradecer) para que no crezcan sin fin.
  Future<void> aplicar(
    ResultadoRevisionShalom r, {
    required Set<String> vigentes,
    DateTime? ahora,
  }) async {
    final antes = await future;
    final cuando = ahora ?? DateTime.now();
    final recogidas =
        {...antes.recogidas, ...r.recogidas}.intersection(vigentes);
    final enCamino = r.enCamino.difference(recogidas).intersection(vigentes);
    await _guardar(RevisionShalom(
      recogidas: recogidas,
      recogidaEl: _conDia(antes.recogidaEl, r.recogidas, cuando, vigentes),
      enCamino: enCamino,
      ultima: cuando,
    ));
  }

  /// "Ya lo recogió" a mano (órdenes sin Nro. de orden).
  Future<void> marcarRecogido(
    String clave, {
    required Set<String> vigentes,
    DateTime? ahora,
  }) async {
    final antes = await future;
    await _guardar(RevisionShalom(
      recogidas: {...antes.recogidas, clave}.intersection(vigentes),
      recogidaEl: _conDia(
          antes.recogidaEl, [clave], ahora ?? DateTime.now(), vigentes),
      enCamino: antes.enCamino.difference({clave}).intersection(vigentes),
      ultima: antes.ultima,
    ));
  }

  Future<void> _guardar(RevisionShalom r) async {
    state = AsyncData(r);
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_kRecogidas, r.recogidas.toList());
    await p.setStringList(_kRecogidaEl, [
      for (final e in r.recogidaEl.entries)
        '${e.key}|${e.value.toIso8601String().substring(0, 10)}',
    ]);
    await p.setStringList(_kEnCamino, r.enCamino.toList());
    if (r.ultima != null) {
      await p.setString(_kUltima, r.ultima!.toIso8601String());
    }
  }
}

final revisionShalomProvider =
    AsyncNotifierProvider<RevisionShalomNotifier, RevisionShalom>(
        RevisionShalomNotifier.new);
