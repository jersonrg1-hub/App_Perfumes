import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/errors/app_exception.dart';
import 'package:perfuteca/core/utils/validators.dart';
import 'package:perfuteca/models/cotizacion.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:perfuteca/repositories/cotizaciones_repository.dart';

double _round10(double p) => (p * 10).round() / 10.0;

// Única fuente de la fórmula de descuento (10%) — usada por el provider y
// reutilizada en nueva_cotizacion_screen.dart para que la cesta/recibo
// siempre muestren el mismo precio que se guarda al confirmar.
double precioConDescuento(double precio) => _round10(precio * 0.90);

class NuevaCotizacionState {
  const NuevaCotizacionState({
    this.paso                = 1,
    this.modo                = 'celular',
    this.celular             = '',
    this.alias               = '',
    this.cesta               = const [],
    this.conDelivery         = false,
    this.montoDelivery       = 10.0,
    this.indicesConDescuento = const {},
    this.registrando         = false,
    this.registrada,
    this.error,
  });

  final int                   paso;
  // 'celular' | 'alias' — mutuamente excluyentes, solo uno se envía al backend
  final String                modo;
  final String                celular;
  final String                alias;
  final List<ItemCesta>       cesta;
  final bool                  conDelivery;
  // Monto elegido entre opcionesDelivery — solo cuenta si conDelivery.
  final double                montoDelivery;
  final Set<int>               indicesConDescuento;
  final bool                  registrando;
  final CotizacionRegistrada? registrada;
  final String?               error;

  static const List<double> opcionesDelivery = [10.0, 12.0];

  double get costoDelivery => conDelivery ? montoDelivery : 0;

  // Items que admiten descuento (excluye completos — precio fijo de lista).
  int get _itemsElegibles => cesta.where((i) => !i.esCompleto).length;

  // True solo si TODOS los items elegibles de la cesta tienen descuento —
  // estado del switch "seleccionar todos". Compara contra _itemsElegibles,
  // no contra cesta.length: si comparara contra cesta.length, con al menos
  // un completo en la cesta esto nunca sería true (los completos no entran
  // a indicesConDescuento), y toggleDescuento() quedaría trabado siempre en
  // "seleccionar" sin poder volver a "limpiar todos".
  bool get conDescuento =>
      _itemsElegibles > 0 && indicesConDescuento.length == _itemsElegibles;

  // True si AL MENOS un item tiene descuento (parcial o total)
  bool get algunDescuento => indicesConDescuento.isNotEmpty;

  bool itemConDescuento(int index) => indicesConDescuento.contains(index);

  // Precio efectivo de un item según si ESE item tiene descuento
  double precioEfectivoIndex(int index, double precio) =>
      itemConDescuento(index) ? precioConDescuento(precio) : precio;

  // Subtotal SIN descuento (precios originales)
  double get subtotalOriginal => cesta.fold(0.0, (s, i) => s + i.precio);

  // Subtotal CON descuento aplicado solo a los items seleccionados
  double get subtotalDescuento => cesta.asMap().entries.fold(
      0.0, (s, e) => s + precioEfectivoIndex(e.key, e.value.precio));

  // Ahorro total = diferencia entre subtotales
  double get ahorro => subtotalOriginal - subtotalDescuento;

  // Backward-compat: subtotal = working subtotal (discounted when applicable)
  double get subtotal => subtotalDescuento;

  // lo que se guarda en Sheets (sin delivery)
  double get total => subtotalDescuento;

  // Backward-compat: totalConDelivery uses discounted base
  double get totalConDelivery => subtotalDescuento + costoDelivery;

  bool get paso1Valido => modo == 'celular'
      ? esCelularPeruValido(celular)
      : alias.trim().isNotEmpty;
  bool get cestaValida => cesta.isNotEmpty;

  NuevaCotizacionState copyWith({
    int?                  paso,
    String?               modo,
    String?               celular,
    String?               alias,
    List<ItemCesta>?      cesta,
    bool?                 conDelivery,
    double?               montoDelivery,
    Set<int>?             indicesConDescuento,
    bool?                 registrando,
    CotizacionRegistrada? registrada,
    String?               error,
    bool                  clearError      = false,
    bool                  clearRegistrada = false,
  }) => NuevaCotizacionState(
    paso:                paso                ?? this.paso,
    modo:                modo                ?? this.modo,
    celular:             celular             ?? this.celular,
    alias:               alias               ?? this.alias,
    cesta:               cesta               ?? this.cesta,
    conDelivery:         conDelivery         ?? this.conDelivery,
    montoDelivery:       montoDelivery       ?? this.montoDelivery,
    indicesConDescuento: indicesConDescuento ?? this.indicesConDescuento,
    registrando:         registrando         ?? this.registrando,
    registrada:          clearRegistrada ? null : (registrada ?? this.registrada),
    error:               clearError   ? null : (error        ?? this.error),
  );
}

class NuevaCotizacionNotifier extends Notifier<NuevaCotizacionState> {
  @override
  NuevaCotizacionState build() => const NuevaCotizacionState();

  CotizacionesRepository get _repo =>
      ref.read(cotizacionesRepositoryProvider);

  void setCelular(String v)    => state = state.copyWith(celular: v);
  void setAlias(String v)      => state = state.copyWith(alias: v);

  // Alterna entre modo celular/alias — mutuamente excluyentes: cambiar de
  // modo limpia el campo del modo anterior para que solo uno llegue al backend.
  void setModo(String m) {
    if (m == state.modo) return;
    state = state.copyWith(
      modo:    m,
      celular: m == 'celular' ? state.celular : '',
      alias:   m == 'alias'   ? state.alias   : '',
    );
  }

  // Navegar tras haber registrado ya una cotización (usuario no tocó
  // "Nueva cotización" y volvió a este flujo, ej. cambiando de tab y
  // regresando) significa que está empezando una cotización distinta.
  // Se limpia todo (celular, alias, modo, cesta, descuentos, delivery,
  // registrada) — es una cotización nueva, no se asume que sea el mismo
  // cliente.
  void irPaso(int p) {
    if (state.registrada != null) {
      state = NuevaCotizacionState(paso: p);
    } else {
      state = state.copyWith(paso: p, clearError: true);
    }
  }
  void toggleDelivery()        => state = state.copyWith(conDelivery: !state.conDelivery);

  // Elegir un monto implica querer delivery — se activa si estaba apagado.
  void setMontoDelivery(double monto) =>
      state = state.copyWith(conDelivery: true, montoDelivery: monto);

  // Shortcut "seleccionar todos": si ya estan todos seleccionados, limpia; si no, selecciona todos.
  // Los completos nunca entran — precio fijo de lista, no admite descuento por ítem.
  void toggleDescuento() {
    if (state.conDescuento) {
      state = state.copyWith(indicesConDescuento: {});
    } else {
      state = state.copyWith(
        indicesConDescuento: {
          for (var i = 0; i < state.cesta.length; i++)
            if (!state.cesta[i].esCompleto) i,
        },
      );
    }
  }

  void toggleItemDescuento(int index) {
    if (index < 0 || index >= state.cesta.length) return;
    if (state.cesta[index].esCompleto) return; // completos no admiten descuento
    final nuevos = Set<int>.from(state.indicesConDescuento);
    if (nuevos.contains(index)) {
      nuevos.remove(index);
    } else {
      nuevos.add(index);
    }
    state = state.copyWith(indicesConDescuento: nuevos);
  }

  CompletoPerfume? _completoDe(Perfume perfume, int ml) {
    for (final c in perfume.completos) {
      if (c.ml == ml) return c;
    }
    return null;
  }

  void agregarItem(Perfume perfume, int ml) {
    // La UI solo permite un tamaño por perfume en la cesta (una vez
    // agregado, los botones de ml se ocultan) — pero eso depende del
    // rebuild, que llega después de la animación de _MlBtn (~320ms). Un
    // doble-tap rápido puede disparar dos llamadas antes de que el botón
    // desaparezca, duplicando el ítem silenciosamente. Se bloquea acá.
    // Aplica igual a decants y completos: un perfume, un ítem en la cesta.
    if (state.cesta.any((i) => i.perfume.idPerfume == perfume.idPerfume)) {
      return;
    }
    final precioDecant = switch (ml) {
      2  => perfume.precio2ml,
      5  => perfume.precio5ml,
      10 => perfume.precio10ml,
      _  => null,
    };
    final esCompleto = precioDecant == null;
    final precio = precioDecant ?? _completoDe(perfume, ml)?.precio;
    if (precio == null) return;

    final item = ItemCesta(
      perfume:    perfume,
      ml:         ml,
      precio:     precio,
      metodo:     'Cotización',
      esCompleto: esCompleto,
    );
    state = state.copyWith(cesta: [...state.cesta, item]);
  }

  // Snapshot del último ítem quitado — permite un solo nivel de "Deshacer"
  // (como el undo de archivar en Gmail: quitar uno nuevo descarta la
  // posibilidad de deshacer el anterior). Vive acá, no en la screen, para
  // que quitar/restaurar sea una operación atómica sobre `state` — la UI
  // solo dispara quitarItem()/quitarItemPorId() y, más tarde, si el usuario
  // se arrepiente, deshacerUltimoQuitado(), sin tener que reconstruir el
  // índice/descuento originales por su cuenta (eso vivía antes en la screen
  // y se desincronizaba si el usuario reagregaba el mismo perfume a mano
  // antes de tocar "Deshacer", o si la cotización ya se había enviado).
  ItemCesta? _ultimoQuitado;
  int?       _ultimoQuitadoIndex;
  bool       _ultimoQuitadoConDescuento = false;

  void quitarItem(int index) {
    if (index < 0 || index >= state.cesta.length) return;
    final nuevaCesta = List<ItemCesta>.from(state.cesta);
    final item = nuevaCesta.removeAt(index);
    _ultimoQuitado             = item;
    _ultimoQuitadoIndex        = index;
    _ultimoQuitadoConDescuento = state.indicesConDescuento.contains(index);
    final nuevosIndices = state.indicesConDescuento
        .where((i) => i != index)
        .map((i) => i > index ? i - 1 : i)
        .toSet();
    state = state.copyWith(cesta: nuevaCesta, indicesConDescuento: nuevosIndices);
  }

  // Resuelve el índice contra el estado vivo del notifier al momento de la
  // llamada — a diferencia de quitarItem(index), no depende de un índice
  // capturado en un build anterior que puede quedar stale si la cesta
  // cambió entre el build y el tap (evita el RangeError de removeAt con un
  // índice desfasado).
  void quitarItemPorId(String idPerfume) {
    final index = state.cesta.indexWhere((i) => i.perfume.idPerfume == idPerfume);
    if (index == -1) return;
    quitarItem(index);
  }

  // Restaura el último ítem quitado (swipe o botón) en su posición e índice
  // de descuento original. false si no hay nada que deshacer, o si la
  // cotización ya se envió — un "Deshacer" tardío (snackbar aún visible tras
  // saltar a la pantalla de ticket) no debe mutar una cotización ya
  // registrada en el backend.
  bool deshacerUltimoQuitado() {
    final item  = _ultimoQuitado;
    final index = _ultimoQuitadoIndex;
    if (item == null || index == null || state.registrada != null) {
      return false;
    }
    _ultimoQuitado      = null;
    _ultimoQuitadoIndex = null;
    // clamp: la cesta pudo cambiar de tamaño entre quitar y deshacer (ej. el
    // usuario agregó otro perfume mientras tanto).
    final destino = index.clamp(0, state.cesta.length);
    final nuevaCesta = List<ItemCesta>.from(state.cesta)..insert(destino, item);
    final nuevosIndices = state.indicesConDescuento
        .map((i) => i >= destino ? i + 1 : i)
        .toSet();
    if (_ultimoQuitadoConDescuento) nuevosIndices.add(destino);
    state = state.copyWith(cesta: nuevaCesta, indicesConDescuento: nuevosIndices);
    return true;
  }

  Future<void> guardar() async {
    state = state.copyWith(registrando: true, clearError: true);
    try {
      final registrada = await _repo.guardarCotizacion(
        celular: state.celular.isEmpty ? null : state.celular,
        alias:   state.alias.isEmpty ? null : state.alias,
        items:   state.cesta.asMap().entries.map((e) =>
            e.value.toApiMap(conDescuento: state.itemConDescuento(e.key))).toList(),
      );
      state = state.copyWith(
        registrando: false,
        registrada:  registrada,
        paso:        3,
      );
    } catch (e) {
      state = state.copyWith(
        registrando: false,
        error: appErrorMessage(
            e, 'No se pudo guardar la cotización. Intenta de nuevo.'),
      );
    }
  }

  void reset() {
    // Sin esto, un "Deshacer" con snackbar todavía visible de la cotización
    // anterior podía inyectar ese perfume en la cesta recién reseteada.
    _ultimoQuitado      = null;
    _ultimoQuitadoIndex = null;
    state = const NuevaCotizacionState();
  }
}

final nuevaCotizacionProvider =
    NotifierProvider<NuevaCotizacionNotifier, NuevaCotizacionState>(
        NuevaCotizacionNotifier.new);
