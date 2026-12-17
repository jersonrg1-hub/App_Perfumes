// Revisión de Shalom para Agradecer: qué órdenes ya recogió el cliente y
// cuáles siguen en Seguimiento de envíos. Vive en el celular
// (SharedPreferences): la app la usa una sola persona en un solo equipo.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/agradecer_cuando.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RevisionShalom {
  const RevisionShalom({
    this.recogidas = const {},
    this.enCamino = const {},
    this.ultima,
  });

  /// Claves ([claveShalom]) confirmadas como recogidas.
  final Set<String> recogidas;

  /// Claves vistas en Seguimiento en la última revisión válida.
  final Set<String> enCamino;

  /// Cuándo fue la última revisión en Shalom Pro.
  final DateTime? ultima;
}

const _kRecogidas = 'agradecer_shalom_recogidas';
const _kEnCamino = 'agradecer_shalom_en_camino';
const _kUltima = 'agradecer_shalom_ultima';

class RevisionShalomNotifier extends AsyncNotifier<RevisionShalom> {
  @override
  Future<RevisionShalom> build() async {
    final p = await SharedPreferences.getInstance();
    final ultima = p.getString(_kUltima);
    return RevisionShalom(
      recogidas: {...?p.getStringList(_kRecogidas)},
      enCamino: {...?p.getStringList(_kEnCamino)},
      ultima: ultima == null ? null : DateTime.tryParse(ultima),
    );
  }

  /// Guarda una revisión válida. Recogidas se suman a las de antes; "en
  /// camino" se reemplaza. Ambas se podan a [vigentes] (claves de las Shalom
  /// que siguen por agradecer) para que no crezcan sin fin.
  Future<void> aplicar(
    ResultadoRevisionShalom r, {
    required Set<String> vigentes,
    DateTime? ahora,
  }) async {
    final antes = await future;
    final recogidas =
        {...antes.recogidas, ...r.recogidas}.intersection(vigentes);
    final enCamino = r.enCamino.difference(recogidas).intersection(vigentes);
    await _guardar(RevisionShalom(
      recogidas: recogidas,
      enCamino: enCamino,
      ultima: ahora ?? DateTime.now(),
    ));
  }

  /// "Ya lo recogió" a mano (órdenes sin Nro. de orden).
  Future<void> marcarRecogido(
    String clave, {
    required Set<String> vigentes,
  }) async {
    final antes = await future;
    await _guardar(RevisionShalom(
      recogidas: {...antes.recogidas, clave}.intersection(vigentes),
      enCamino: antes.enCamino.difference({clave}).intersection(vigentes),
      ultima: antes.ultima,
    ));
  }

  Future<void> _guardar(RevisionShalom r) async {
    state = AsyncData(r);
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_kRecogidas, r.recogidas.toList());
    await p.setStringList(_kEnCamino, r.enCamino.toList());
    if (r.ultima != null) {
      await p.setString(_kUltima, r.ultima!.toIso8601String());
    }
  }
}

final revisionShalomProvider =
    AsyncNotifierProvider<RevisionShalomNotifier, RevisionShalom>(
        RevisionShalomNotifier.new);
