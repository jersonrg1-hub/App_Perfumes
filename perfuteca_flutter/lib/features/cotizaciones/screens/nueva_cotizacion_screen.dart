import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/whatsapp_launcher.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart';
import 'package:perfuteca/features/cotizaciones/providers/nueva_cotizacion_provider.dart';
import 'package:perfuteca/features/ventas/providers/cotizaciones_hoy_provider.dart';
import 'package:perfuteca/features/ventas/widgets/item_cesta_card.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/models/venta.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:shimmer/shimmer.dart';

part 'nueva_cotizacion/step_indicator.dart';
part 'nueva_cotizacion/paso1_cliente.dart';
part 'nueva_cotizacion/paso2_perfumes.dart';
part 'nueva_cotizacion/paso3_resumen.dart';
part 'nueva_cotizacion/ticket_exito.dart';
part 'nueva_cotizacion/cesta_panel.dart';

// Timings unificados (H)
const _kFast   = Duration(milliseconds: 160);
const _kNormal = Duration(milliseconds: 220);
const _kPage   = Duration(milliseconds: 300);

String _fmtPrecio(double p) =>
    p == p.truncateToDouble() ? p.toInt().toString() : p.toStringAsFixed(2);

// Quita un '@' inicial si el usuario lo tipeó al guardar el alias — evita
// mostrar '@@alias' cuando se le antepone el ícono/prefijo '@' en UI.
String _sinArroba(String alias) =>
    alias.startsWith('@') ? alias.substring(1) : alias;

class NuevaCotizacionScreen extends ConsumerStatefulWidget {
  const NuevaCotizacionScreen({super.key});

  @override
  ConsumerState<NuevaCotizacionScreen> createState() =>
      _NuevaCotizacionScreenState();
}

class _NuevaCotizacionScreenState
    extends ConsumerState<NuevaCotizacionScreen> {
  late final PageController _pageCtrl;

  // Paso1/Paso2/Paso3 se construyen UNA sola vez y se reusan como la misma
  // instancia en cada build de este State — si se reconstruyeran acá (como
  // antes), Flutter fuerza el rebuild de esos hijos cada vez que este
  // widget padre rebuildea (ej. al tipear el celular, que cambia
  // `identificador` de abajo), sin importar qué tan acotado sea el
  // `ref.watch`/`select` interno de cada paso — un widget nuevo (aunque con
  // los mismos campos) nunca es `identical` al anterior, así que Flutter
  // igual llama a su build(). Cachear la instancia es lo único que evita
  // esa cascada.
  late final Widget _paso1 = _Paso1(onSiguiente: () => _irA(2));
  late final Widget _paso2 =
      _Paso2(onAnterior: () => _irA(1), onSiguiente: () => _irA(3));
  late final Widget _paso3 = _Paso3(
    onAnterior: () => _irA(2),
    onGuardar: () => ref.read(nuevaCotizacionProvider.notifier).guardar(),
  );

  @override
  void initState() {
    super.initState();
    // Si el tab se recrea (ej. usuario cambia de tab y vuelve) el estado del
    // provider sobrevive pero un PageController nuevo arranca en página 0
    // por defecto — lo sincronizamos con el paso guardado para no mostrar
    // "Paso 1" en pantalla mientras el estado interno sigue en otro paso.
    final pasoInicial = ref.read(nuevaCotizacionProvider).paso;
    _pageCtrl = PageController(initialPage: pasoInicial - 1);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _irA(int paso) {
    FocusScope.of(context).unfocus();
    ref.read(nuevaCotizacionProvider.notifier).irPaso(paso);
    _pageCtrl.animateToPage(
      paso - 1,
      duration: _kPage,
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    // select() acotado a lo que este build realmente usa (StepIndicator +
    // decidir Paso3 vs Ticket) — así este widget (y por lo tanto la cascada
    // de rebuild hacia Paso1/Paso2/Paso3 cacheados arriba) no se dispara por
    // cambios que no le importan (ej. toggle de descuento/delivery en Paso3).
    final paso       = ref.watch(nuevaCotizacionProvider.select((s) => s.paso));
    final celular    = ref.watch(nuevaCotizacionProvider.select((s) => s.celular));
    final alias      = ref.watch(nuevaCotizacionProvider.select((s) => s.alias));
    final cestaCount = ref.watch(nuevaCotizacionProvider.select((s) => s.cesta.length));
    final registrada = ref.watch(nuevaCotizacionProvider.select((s) => s.registrada));

    // Cuando se registra exitosamente, salta a paso 3.
    // OJO: paso==3 también se alcanza al pulsar "Revisar cotización" en el
    // Paso 2, ANTES de guardar nada (state.registrada sigue null en ese
    // caso) — chequear solo el paso invalidaba cotizacionesHoyProvider y
    // re-animaba el PageView cada vez que el usuario solo iba a revisar,
    // no cuando se registraba de verdad.
    ref.listen(nuevaCotizacionProvider, (prev, next) {
      if (prev?.registrada != next.registrada && next.registrada != null) {
        _pageCtrl.animateToPage(2, duration: _kPage, curve: Curves.easeInOut);
        ref.invalidate(cotizacionesHoyProvider);
      }
    });

    return Column(
      children: [
        // step indicator con info contextual de pasos completados
        _StepIndicator(
          paso:       paso,
          onTapPaso:  _irA,
          identificador: celular.isNotEmpty ? celular : alias,
          cestaCount: cestaCount,
          // Ya registrada — navegar a paso 1/2 desde acá resetea todo el
          // estado (irPaso lo trata como "cotización nueva"). Bloqueamos los
          // dots para que ese borrado no ocurra sin que el usuario lo pida
          // explícitamente vía "Nueva cotización".
          bloqueado:  registrada != null,
        ),
        Expanded(
          child: PageView(
            controller: _pageCtrl,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _paso1,
              _paso2,
              registrada != null
                  ? _TicketExito(
                      idCotizacion: registrada.idCotizacion,
                      celular:      celular,
                      alias:        alias,
                      total: ref.watch(nuevaCotizacionProvider
                          .select((s) => s.totalConDelivery)),
                      cesta: ref.watch(
                          nuevaCotizacionProvider.select((s) => s.cesta)),
                      costoDelivery: ref.watch(nuevaCotizacionProvider
                          .select((s) => s.costoDelivery)),
                      indicesConDescuento: ref.watch(nuevaCotizacionProvider
                          .select((s) => s.indicesConDescuento)),
                      onNueva:      () {
                        ref.read(nuevaCotizacionProvider.notifier).reset();
                        _irA(1);
                      },
                    )
                  : _paso3,
            ],
          ),
        ),
      ],
    );
  }
}

// ── Indicador de pasos (G: info contextual + H: timings) ─────────────────────
