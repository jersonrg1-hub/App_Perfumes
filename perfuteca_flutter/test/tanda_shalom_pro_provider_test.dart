// Tanda Shalom Pro: guardar todos, errores por fila y fotos. El guardado y
// el OCR van con dobles (sin API ni ML Kit). Datos inventados.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';
import 'package:perfuteca/core/utils/shalom_pro.dart';
import 'package:perfuteca/features/ventas/providers/shalom_provider.dart';
import 'package:perfuteca/features/ventas/providers/tanda_shalom_pro_provider.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/venta.dart';

OrdenAgrupada _venta(String id, String comprador, {int fila = 2}) =>
    OrdenAgrupada(idCompra: id, items: [
      VentaResponse(
        idCompra: id,
        comprador: comprador,
        direccion: 'Agencia guardada',
        estado: 'Pendiente',
        tipoEnvio: 'Shalom',
        filaSheet: fila,
      ),
    ]);

const _e1 = EnvioShalomPro(
  orden: '123456781',
  codigo: 'K7P3',
  nombre: 'Ana',
  destino: 'Av Uno / Lima / Lima / Comas',
);
const _e2 = EnvioShalomPro(orden: '223400001', codigo: 'W3DJ', nombre: 'Rosa');

/// Guarda en memoria; falla para las órdenes en [fallar] o [repetidas].
class _EnvioFalso extends EnvioShalomNotifier {
  final guardados =
      <({String venta, String orden, String clave, String? foto, List<int> filas})>[];
  final fallar = <String>{};
  final repetidas = <String>{};
  final conflicto = <String>{};

  @override
  Future<String?> guardar({
    required OrdenAgrupada orden,
    required String nroOrden,
    required String codigo,
    required String clave,
    String? fotoNueva,
    bool permitirRepetida = false,
  }) async {
    if (fallar.contains(nroOrden)) throw const NetworkException();
    if (conflicto.contains(nroOrden)) {
      throw const ServerException('Conflicto', statusCode: 409);
    }
    if (repetidas.contains(nroOrden) && !permitirRepetida) {
      throw const OrdenShalomRepetidaException(idVenta: 'V9', comprador: 'Otra');
    }
    guardados.add((
      venta: orden.idCompra,
      orden: nroOrden,
      clave: clave,
      foto: fotoNueva,
      filas: orden.filas,
    ));
    return fotoNueva == null ? null : 'guardada/${orden.idCompra}.jpg';
  }
}

/// Carpeta de fotos en memoria.
class _FotosFalsas extends ComprobantesShalomStore {
  final guardadas = <String, String>{};

  @override
  Future<String> guardar(String idCompra, String origen) async {
    guardadas[idCompra] = origen;
    return 'guardada/$idCompra.jpg';
  }
}

void main() {
  late _EnvioFalso envio;
  late _FotosFalsas fotos;
  late ProviderContainer c;
  late Map<String, ComprobanteShalom> ocr;
  late List<VentaResponse> pendientes;

  TandaShalomProNotifier tanda() => c.read(tandaShalomProProvider.notifier);
  TandaProState estado() => c.read(tandaShalomProProvider);

  setUp(() {
    envio = _EnvioFalso();
    ocr = {};
    pendientes = [];
    fotos = _FotosFalsas();
    c = ProviderContainer(overrides: [
      comprobantesShalomStoreProvider.overrideWithValue(fotos),
      pendientesProvider.overrideWith((_) async => pendientes),
      envioShalomProvider.overrideWith(() => envio),
      lectorComprobanteShalomProvider.overrideWithValue(
          (ruta) async => ocr[ruta] ?? const ComprobanteShalom()),
    ]);
    // autoDispose: mantenerlo vivo durante la prueba.
    c.listen(tandaShalomProProvider, (_, __) {});
    tanda().iniciar(
      [
        PropuestaShalomPro(_e1, _venta('V1', 'Ana Pérez'), probable: true),
        PropuestaShalomPro(_e2, _venta('V2', 'Rosa Díaz'), probable: false),
      ],
      clave: '0240',
    );
  });

  tearDown(() => c.dispose());

  test('arranca con la venta propuesta y la clave', () {
    final s = estado();
    expect(s.filas.map((f) => f.venta?.idCompra), ['V1', 'V2']);
    expect(s.filas.last.dudosa, isTrue);
    expect(s.clave, '0240');
    expect(s.puedeGuardar, isTrue);
  });

  test('no deja guardar con clave inválida, sin venta o venta repetida', () {
    tanda().cambiarClave('12');
    expect(estado().puedeGuardar, isFalse);
    tanda().cambiarClave('1224');
    tanda().elegirVenta(_e2.orden, null);
    expect(estado().puedeGuardar, isFalse);
    tanda().elegirVenta(_e2.orden, _venta('V1', 'Ana Pérez'));
    expect(estado().ventasRepetidas, {'V1'});
    expect(estado().puedeGuardar, isFalse);
  });

  test('guardar todos: misma clave para todas', () async {
    tanda().cambiarClave('1224');
    final hechas = await tanda().guardarTodos();
    expect(hechas.map((o) => o.idCompra), ['V1', 'V2']);
    expect(envio.guardados.map((g) => g.clave), ['1224', '1224']);
    expect(estado().filas.every((f) => f.estado == EstadoFilaPro.guardada), isTrue);
    expect(estado().puedeGuardar, isFalse);
  });

  test('una fila que falla no detiene a las demás y se reintenta', () async {
    envio.fallar.add(_e1.orden);
    final hechas = await tanda().guardarTodos();
    expect(hechas.map((o) => o.idCompra), ['V2']);
    final f1 = estado().filas.first;
    expect(f1.estado, EstadoFilaPro.error);
    expect(f1.error, isNotEmpty);

    envio.fallar.clear();
    final otra = await tanda().reintentar(_e1.orden);
    expect(otra?.idCompra, 'V1');
    expect(estado().filas.first.estado, EstadoFilaPro.guardada);
  });

  test('orden repetida: queda marcada y se guarda al confirmar', () async {
    envio.repetidas.add(_e2.orden);
    await tanda().guardarTodos();
    final f2 = estado().filas.last;
    expect(f2.estado, EstadoFilaPro.error);
    expect(f2.repetida?.idVenta, 'V9');

    await tanda().reintentar(_e2.orden, permitirRepetida: true);
    expect(estado().filas.last.estado, EstadoFilaPro.guardada);
  });

  test('fotos: cada una con su envío, las dudosas quedan sin ubicar', () async {
    ocr['a'] = const ComprobanteShalom(orden: '223400001');
    ocr['b'] = const ComprobanteShalom(codigo: 'K7P3');
    await tanda().agregarFotos(['a', 'b', 'c']);
    expect(estado().filas.map((f) => f.foto), ['b', 'a']);
    expect(estado().sinUbicar, ['c']);

    tanda().asignarFoto('c', _e1.orden);
    expect(estado().filas.first.foto, 'c');
    expect(estado().sinUbicar, isEmpty);
  });

  test('la foto se guarda y se usa la guardada para enviar', () async {
    tanda().asignarFoto('x.jpg', _e1.orden);
    await tanda().guardarTodos();
    expect(envio.guardados.first.foto, 'x.jpg');
    expect(estado().filas.first.foto, 'guardada/V1.jpg');
  });

  test('mensaje con la agencia de Shalom Pro', () {
    final m = tanda().mensajeDe(_e1.orden);
    expect(m, contains('📍 Agencia: Av Uno — Comas, Lima'));
    expect(m, contains('Clave: 0240'));
    // Sin destino en Shalom Pro: la dirección guardada.
    expect(tanda().mensajeDe(_e2.orden), contains('Agencia guardada'));
  });

  test('faltan por enviar', () async {
    await tanda().guardarTodos();
    expect(estado().faltanEnviar, 2);
    tanda().marcarEnviada(_e1.orden);
    expect(estado().faltanEnviar, 1);
    expect(estado().filas.first.enviada, isTrue);
  });

  test('guarda con la venta al día (filas de la hoja recargadas)', () async {
    // Al abrir Shalom Pro la venta estaba en la fila 2; ahora en la 5.
    pendientes = [..._venta('V1', 'Ana Pérez', fila: 5).items];
    c.invalidate(pendientesProvider);
    await c.read(pendientesProvider.future);
    await tanda().guardarTodos();
    expect(envio.guardados.first.filas, [5]);
  });

  test('cambiar la venta no olvida que la orden está repetida', () async {
    envio.repetidas.add(_e2.orden);
    await tanda().guardarTodos();
    tanda().elegirVenta(_e2.orden, _venta('V3', 'Rosa Díaz'));
    expect(estado().filas.last.repetida, isNotNull);
  });

  test('salir mientras lee fotos no rompe nada', () async {
    final sub = c.listen(tandaShalomProProvider, (_, __) {});
    final lectura = tanda().agregarFotos(['a']);
    sub.close();
    c.dispose(); // la pantalla se cerró
    await expectLater(lectura, completes);
    c = ProviderContainer(); // para el tearDown
  });

  test('quitar un envío sin venta deja guardar los demás', () async {
    tanda().elegirVenta(_e2.orden, null);
    expect(estado().puedeGuardar, isFalse);
    tanda().quitarEnvio(_e2.orden);
    expect(estado().filas.map((f) => f.orden), [_e1.orden]);
    expect(estado().puedeGuardar, isTrue);
    expect(estado().iniciada, isTrue);
  });

  test('un envío ya guardado no se quita', () async {
    await tanda().guardarTodos();
    tanda().quitarEnvio(_e1.orden);
    expect(estado().filas, hasLength(2));
  });

  test('cambiar la foto de uno ya guardado la guarda y pide reenviar', () async {
    await tanda().guardarTodos();
    tanda().marcarEnviada(_e1.orden);
    await tanda().cambiarFoto(_e1.orden, 'nueva.jpg');
    expect(fotos.guardadas['V1'], 'nueva.jpg');
    final f = estado().filas.first;
    expect(f.foto, 'guardada/V1.jpg');
    expect(f.enviada, isFalse);
  });

  test('cambiar la foto de uno sin guardar solo la pone', () async {
    await tanda().cambiarFoto(_e1.orden, 'x.jpg');
    expect(fotos.guardadas, isEmpty);
    expect(estado().filas.first.foto, 'x.jpg');
  });

  test('venta cambiada en la hoja: pide Reintentar, no cerrar', () async {
    envio.conflicto.add(_e1.orden);
    await tanda().guardarTodos();
    expect(estado().filas.first.error, 'Esta venta cambió en la hoja. Toca Reintentar.');
  });
}
