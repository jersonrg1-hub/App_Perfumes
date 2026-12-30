import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/agradecer_cuando.dart';
import 'package:perfuteca/core/utils/antiguedad_venta.dart';
import 'package:perfuteca/features/estadisticas/providers/estadisticas_provider.dart';
import 'package:perfuteca/features/ventas/providers/agradecer_shalom_provider.dart';
import 'package:perfuteca/models/grupo_envio.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:perfuteca/repositories/ventas_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

export 'package:perfuteca/models/grupo_envio.dart';

// Providers del tab Ventas, separados por pantalla. Importar siempre este
// archivo (no las partes).
part 'ventas_provider/historial_provider.dart';
part 'ventas_provider/pendientes_provider.dart';
part 'ventas_provider/agradecer_provider.dart';
