// Tanda Shalom Pro: los envíos elegidos en Shalom Pro se guardan juntos
// (una clave para todos, la foto de cada voucher ubicada sola) y luego se
// mandan uno por uno por el panel Compartir. Pantalla:
// screens/tanda_shalom_pro_screen.dart. Lo puro: core/utils/tanda_shalom_pro.dart.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/core/utils/tanda_shalom_pro.dart';
import 'package:perfuteca/features/ventas/providers/shalom_provider.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/orden_agrupada.dart';

/// OCR de una foto de voucher. Provider para cambiarlo en pruebas.
final lectorComprobanteShalomProvider =
    Provider<Future<ComprobanteShalom> Function(String ruta)>(
        (_) => leerComprobanteShalom);

enum EstadoFilaPro { porGuardar, guardando, guardada, error }

/// Un envío de la tanda con su venta, su foto y en qué va.
class FilaTandaPro {
  const FilaTandaPro({
    required this.envio,
    this.venta,
    this.dudosa = false,
    this.foto,
    this.estado = EstadoFilaPro.porGuardar,
    this.error,
    this.repetida,
    this.enviada = false,
  });

  final EnvioShalomPro envio;
  final OrdenAgrupada? venta;

  /// La venta propuesta solo coincide en nombre: revisarla.
  final bool dudosa;

  /// Foto del voucher: la elegida o, ya guardada, la de la carpeta de la app.
  final String? foto;
  final EstadoFilaPro estado;
  final String? error;

  /// El Nro. de orden ya estaba en otra venta: se pide confirmar.
  final OrdenShalomRepetidaException? repetida;

  /// Se abrió Compartir con su mensaje.
  final bool enviada;

  String get orden => envio.orden;
  bool get guardada => estado == EstadoFilaPro.guardada;

  /// Aún se puede cambiar venta y foto.
  bool get editable =>
      estado == EstadoFilaPro.porGuardar || estado == EstadoFilaPro.error;

  FilaTandaPro copyWith({
    OrdenAgrupada? Function()? venta,
    bool? dudosa,
    String? Function()? foto,
    EstadoFilaPro? estado,
    String? Function()? error,
    OrdenShalomRepetidaException? Function()? repetida,
    bool? enviada,
  }) =>
      FilaTandaPro(
        envio: envio,
        venta: venta != null ? venta() : this.venta,
        dudosa: dudosa ?? this.dudosa,
        foto: foto != null ? foto() : this.foto,
        estado: estado ?? this.estado,
        error: error != null ? error() : this.error,
        repetida: repetida != null ? repetida() : this.repetida,
        enviada: enviada ?? this.enviada,
      );
}

class TandaProState {
  const TandaProState({
    this.filas = const [],
    this.clave = '',
    this.leyendoFotos = false,
    this.guardando = false,
    this.sinUbicar = const [],
    this.entregar = true,
    this.iniciada = false,
  });

  /// Ya se cargaron los envíos (antes, la pantalla muestra que carga).
  final bool iniciada;

  final List<FilaTandaPro> filas;

  /// La misma para todas las clientas del día.
  final String clave;
  final bool leyendoFotos;
  final bool guardando;

  /// Fotos que no se pudieron ubicar solas: la usuaria elige de quién son.
  final List<String> sinUbicar;

  /// Marcar las ventas entregadas al guardar.
  final bool entregar;

  bool get claveValida => validarClaveShalom(clave) == null;

  /// idCompra elegidos para más de un envío.
  Set<String> get ventasRepetidas {
    final vistas = <String>{};
    return {
      for (final f in filas)
        if (f.venta case final v? when !vistas.add(v.idCompra)) v.idCompra,
    };
  }

  Iterable<FilaTandaPro> get porGuardar => filas.where((f) => !f.guardada);

  bool get puedeGuardar =>
      !guardando &&
      !leyendoFotos &&
      claveValida &&
      porGuardar.isNotEmpty &&
      porGuardar.every((f) => f.venta != null) &&
      ventasRepetidas.isEmpty;

  int get faltanEnviar => filas.where((f) => !f.enviada).length;

  TandaProState copyWith({
    List<FilaTandaPro>? filas,
    String? clave,
    bool? leyendoFotos,
    bool? guardando,
    List<String>? sinUbicar,
    bool? entregar,
  }) =>
      TandaProState(
        filas: filas ?? this.filas,
        clave: clave ?? this.clave,
        leyendoFotos: leyendoFotos ?? this.leyendoFotos,
        guardando: guardando ?? this.guardando,
        sinUbicar: sinUbicar ?? this.sinUbicar,
        entregar: entregar ?? this.entregar,
        iniciada: iniciada,
      );
}

class TandaShalomProNotifier extends AutoDisposeNotifier<TandaProState> {
  @override
  TandaProState build() => const TandaProState();

  /// Arranca con los envíos elegidos y la venta que la lista propuso.
  void iniciar(List<PropuestaShalomPro> propuestas, {required String clave}) {
    state = TandaProState(
      iniciada: true,
      clave: clave,
      filas: [
        for (final p in propuestas)
          FilaTandaPro(
            envio: p.envio,
            venta: p.venta,
            dudosa: p.venta != null && !p.probable,
          ),
      ],
    );
  }

  /// La clave sugerida para hoy, si aún no se escribió una.
  Future<void> cargarClaveSugerida() async {
    try {
      final c = await ref.read(claveShalomStoreProvider).sugerida();
      if (state.clave.isEmpty) state = state.copyWith(clave: c);
    } catch (_) {
      // Solo es una sugerencia.
    }
  }

  void cambiarClave(String clave) => state = state.copyWith(clave: clave.trim());

  void cambiarEntregar(bool v) => state = state.copyWith(entregar: v);

  void elegirVenta(String orden, OrdenAgrupada? venta) => _cambiar(
        orden,
        (f) => f.editable
            ? f.copyWith(venta: () => venta, dudosa: false)
            : f,
      );

  /// Lee las fotos y pone cada una con su envío ([emparejarFotos]); las que
  /// no calzan quedan en [TandaProState.sinUbicar]. Solo envíos aún sin
  /// guardar.
  Future<void> agregarFotos(List<String> rutas) async {
    if (rutas.isEmpty) return;
    state = state.copyWith(leyendoFotos: true);
    final leer = ref.read(lectorComprobanteShalomProvider);
    final leidas = <FotoLeida>[];
    for (final r in rutas) {
      ComprobanteShalom l;
      try {
        l = await leer(r);
      } catch (_) {
        l = const ComprobanteShalom();
      }
      leidas.add((ruta: r, lectura: l));
    }
    final abiertas = [
      for (final f in state.filas)
        if (f.editable) f.envio,
    ];
    final e = emparejarFotos(leidas, abiertas);
    state = state.copyWith(
      leyendoFotos: false,
      filas: [
        for (final f in state.filas)
          if (e.asignadas[f.orden] case final ruta?)
            f.copyWith(foto: () => ruta)
          else
            f,
      ],
      sinUbicar: [...state.sinUbicar, ...e.sinUbicar],
    );
  }

  /// Pone [ruta] como foto del envío [orden] (y la saca de las sin ubicar).
  void asignarFoto(String ruta, String orden) {
    _cambiar(orden, (f) => f.editable ? f.copyWith(foto: () => ruta) : f);
    descartarFoto(ruta);
  }

  void descartarFoto(String ruta) => state = state.copyWith(
      sinUbicar: [...state.sinUbicar.where((r) => r != ruta)]);

  /// Cambia la foto de un envío. Si ya está guardado, la guarda en la
  /// carpeta de la app en lugar de la anterior y queda por reenviar.
  Future<void> cambiarFoto(String orden, String ruta) async {
    final f = _fila(orden);
    if (f == null) return;
    if (f.editable) {
      _cambiar(orden, (f) => f.copyWith(foto: () => ruta));
      return;
    }
    final venta = f.venta;
    if (!f.guardada || venta == null) return;
    var nueva = ruta;
    try {
      nueva = await ref
          .read(comprobantesShalomStoreProvider)
          .guardar(venta.idCompra, ruta);
    } catch (_) {
      // Sin copia en la carpeta igual se manda la elegida.
    }
    _cambiar(orden, (f) => f.copyWith(foto: () => nueva, enviada: false));
  }

  /// Saca de la tanda un envío aún sin guardar (no es venta, o su venta ya
  /// no está pendiente): no impide guardar los demás.
  void quitarEnvio(String orden) => state = state.copyWith(filas: [
        for (final f in state.filas)
          if (f.orden != orden || f.guardada) f,
      ]);

  void quitarFoto(String orden) =>
      _cambiar(orden, (f) => f.editable ? f.copyWith(foto: () => null) : f);

  /// Guarda las filas aún sin guardar, una tras otra; una que falla no
  /// detiene a las demás. Devuelve las ventas guardadas en esta pasada.
  Future<List<OrdenAgrupada>> guardarTodos() async {
    if (!state.puedeGuardar) return const [];
    state = state.copyWith(guardando: true);
    final hechas = <OrdenAgrupada>[];
    try {
      for (final f in [...state.porGuardar]) {
        if (await _guardar(f.orden) case final v?) hechas.add(v);
      }
    } finally {
      state = state.copyWith(guardando: false);
    }
    return hechas;
  }

  /// Vuelve a guardar una fila con error. [permitirRepetida]: la usuaria
  /// confirmó usar un Nro. de orden que ya está en otra venta. Recarga antes
  /// Pendientes: si falló porque la venta cambió en la hoja, así se guarda.
  Future<OrdenAgrupada?> reintentar(String orden,
      {bool permitirRepetida = false}) async {
    if (state.guardando || !state.claveValida) return null;
    state = state.copyWith(guardando: true);
    try {
      try {
        await ref
            .refresh(pendientesProvider.future)
            .timeout(const Duration(seconds: 25));
      } catch (_) {
        // Sin recarga se intenta con lo que haya.
      }
      return await _guardar(orden, permitirRepetida: permitirRepetida);
    } finally {
      state = state.copyWith(guardando: false);
    }
  }

  Future<OrdenAgrupada?> _guardar(String orden,
      {bool permitirRepetida = false}) async {
    final f = _fila(orden);
    final elegida = f?.venta;
    if (f == null || elegida == null || f.guardada) return null;
    final venta = _alDia(elegida);
    _cambiar(
      orden,
      (f) => f.copyWith(
          estado: EstadoFilaPro.guardando,
          error: () => null,
          repetida: () => null),
    );
    try {
      final ruta = await ref.read(envioShalomProvider.notifier).guardar(
            orden: venta,
            nroOrden: f.envio.orden,
            codigo: f.envio.codigo,
            clave: state.clave,
            fotoNueva: f.foto,
            permitirRepetida: permitirRepetida,
          );
      _cambiar(
        orden,
        (f) => f.copyWith(
            estado: EstadoFilaPro.guardada, foto: () => ruta ?? f.foto),
      );
      return venta;
    } on OrdenShalomRepetidaException catch (e) {
      _cambiar(
        orden,
        (f) => f.copyWith(
          estado: EstadoFilaPro.error,
          error: () => 'Este Nro. ya está en la venta #${e.idVenta}'
              '${e.comprador.isEmpty ? '' : ' (${e.comprador})'}',
          repetida: () => e,
        ),
      );
    } catch (e) {
      _cambiar(
        orden,
        (f) => f.copyWith(
            estado: EstadoFilaPro.error,
            // Aquí Reintentar ya recarga Pendientes: no hace falta cerrar.
            error: () => e is ServerException && e.statusCode == 409
                ? 'Esta venta cambió en la hoja. Toca Reintentar.'
                : mensajeErrorGuardarShalom(e)),
      );
    }
    return null;
  }

  /// Mensaje para la clienta del envío [orden], con la agencia de Shalom Pro.
  String mensajeDe(String orden) {
    final f = _fila(orden);
    final venta = f?.venta;
    if (f == null || venta == null) return '';
    return mensajeShalom(
      orden: venta,
      nroOrden: f.envio.orden,
      codigo: f.envio.codigo,
      clave: state.clave,
      agencia: agenciaDeShalomPro(f.envio.destino),
    );
  }

  void marcarEnviada(String orden) =>
      _cambiar(orden, (f) => f.copyWith(enviada: true));

  /// [venta] como está ahora en Pendientes (filas de la hoja al día): la
  /// propuesta se cargó al abrir Shalom Pro y la hoja pudo cambiar. Si ya no
  /// está en Pendientes, la que se tenía.
  OrdenAgrupada _alDia(OrdenAgrupada venta) {
    final frescas = ref
            .read(pendientesAgrupadosProvider)
            .valueOrNull
            ?.de(GrupoEnvio.shalom) ??
        const <OrdenAgrupada>[];
    for (final o in frescas) {
      if (o.idCompra == venta.idCompra) return o;
    }
    return venta;
  }

  FilaTandaPro? _fila(String orden) {
    for (final f in state.filas) {
      if (f.orden == orden) return f;
    }
    return null;
  }

  void _cambiar(String orden, FilaTandaPro Function(FilaTandaPro) cambio) {
    state = state.copyWith(filas: [
      for (final f in state.filas) f.orden == orden ? cambio(f) : f,
    ]);
  }
}

final tandaShalomProProvider =
    NotifierProvider.autoDispose<TandaShalomProNotifier, TandaProState>(
        TandaShalomProNotifier.new);
