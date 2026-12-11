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

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({
    required this.paso,
    required this.onTapPaso,
    required this.identificador,
    required this.cestaCount,
    this.bloqueado = false,
  });
  final int                paso;
  final void Function(int) onTapPaso;
  final String             identificador; // celular o alias, lo que se haya llenado
  final int                cestaCount;
  final bool                bloqueado;

  @override
  Widget build(BuildContext context) {
    final esNumerico = RegExp(r'^\d+$').hasMatch(identificador);
    final step1Sub = paso > 1 && identificador.length >= 4
        ? (esNumerico
            ? '···${identificador.substring(identificador.length - 4)}'
            : '@${_sinArroba(identificador)}')
        : null;
    final step2Sub = paso > 2 && cestaCount > 0
        ? '$cestaCount ítem${cestaCount != 1 ? 's' : ''}'
        : null;

    return Container(
      padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.sm, horizontal: AppSpacing.lg),
      color: AppColors.surface,
      child: Row(
        children: [
          _Dot(n: 1, label: 'Celular',   sublabel: step1Sub,
              activo: paso >= 1, actual: paso == 1,
              onTap: paso > 1 && !bloqueado ? () => onTapPaso(1) : null),
          _Linea(activa: paso >= 2),
          _Dot(n: 2, label: 'Perfumes',  sublabel: step2Sub,
              activo: paso >= 2, actual: paso == 2,
              onTap: paso > 2 && !bloqueado ? () => onTapPaso(2) : null),
          _Linea(activa: paso >= 3),
          _Dot(n: 3, label: 'Confirmar', sublabel: null,
              activo: paso >= 3, actual: paso == 3,
              onTap: null),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({
    required this.n,
    required this.label,
    this.sublabel,
    required this.activo,
    required this.actual,
    this.onTap,
  });
  final int           n;
  final String        label;
  final String?       sublabel;
  final bool          activo;
  final bool          actual;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final estado = actual
        ? 'en edición'
        : activo
            ? 'completado'
            : 'pendiente';
    return Expanded(
        child: Semantics(
          button: onTap != null,
          label: 'Paso $n: $label, $estado'
              '${sublabel != null ? ' — $sublabel' : ''}'
              '${onTap != null ? '. Toca para editar' : ''}',
          child: GestureDetector(
          onTap: onTap,
          // opaque: la zona tappeable pasa a ser todo el ancho/alto de la
          // columna (icono + label + sublabel), no solo el círculo de
          // 24-30px — ese solo era menor al mínimo táctil recomendado (48dp).
          behavior: HitTestBehavior.opaque,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: _kNormal,
                width:  actual ? 30 : 24,
                height: actual ? 30 : 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: activo ? AppColors.primary : AppColors.primaryLight,
                  boxShadow: onTap != null
                      ? [BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.3),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        )]
                      : null,
                ),
                child: Center(
                  child: actual
                      ? const Icon(Icons.edit_rounded, size: 14, color: Colors.white)
                      : activo
                          ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                          : Text('$n', style: AppTextStyles.priceLabel.copyWith(
                              fontSize: 11, fontWeight: FontWeight.w700,
                              color: AppColors.textMuted)),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: AppTextStyles.priceLabel.copyWith(
                  color: activo ? AppColors.primaryDark : AppColors.textFaint,
                  fontWeight: actual ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              // sublabel con info de paso completado
              AnimatedSwitcher(
                duration: _kNormal,
                child: sublabel != null
                    ? Text(
                        sublabel!,
                        key: ValueKey(sublabel),
                        style: AppTextStyles.priceLabel.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                        overflow: TextOverflow.ellipsis,
                      )
                    : const SizedBox.shrink(key: ValueKey('empty')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Linea extends StatelessWidget {
  const _Linea({required this.activa});
  final bool activa;

  @override
  Widget build(BuildContext context) => Expanded(
        flex: 2,
        child: AnimatedContainer(
          duration: _kNormal,
          height: 2,
          color: activa ? AppColors.primary : AppColors.primaryLight,
        ),
      );
}

// ── Toggle celular / alias (mutuamente excluyentes) ───────────────────────────

class _ModoIdentificadorToggle extends StatelessWidget {
  const _ModoIdentificadorToggle({required this.modo, required this.onChanged});
  final String modo;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.primaryPale,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
        child: Row(
          children: [
            Expanded(child: _ModoBoton(
              label: 'Celular',
              icon:  Icons.phone_outlined,
              activo: modo == 'celular',
              onTap:  () => onChanged('celular'),
            )),
            Expanded(child: _ModoBoton(
              label: 'Alias',
              icon:  Icons.alternate_email_rounded,
              activo: modo == 'alias',
              onTap:  () => onChanged('alias'),
            )),
          ],
        ),
      );
}

class _ModoBoton extends StatelessWidget {
  const _ModoBoton({
    required this.label,
    required this.icon,
    required this.activo,
    required this.onTap,
  });
  final String       label;
  final IconData     icon;
  final bool         activo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: activo,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          child: AnimatedContainer(
            duration: _kFast,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: activo ? AppColors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 15,
                    color: activo ? Colors.white : AppColors.textMuted),
                const SizedBox(width: 6),
                Text(label,
                    style: AppTextStyles.button.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: activo ? Colors.white : AppColors.textMuted,
                    )),
              ],
            ),
          ),
        ),
      );
}

// ── Paso 1: Celular ───────────────────────────────────────────────────────────

class _Paso1 extends ConsumerStatefulWidget {
  const _Paso1({required this.onSiguiente});
  final VoidCallback onSiguiente;

  @override
  ConsumerState<_Paso1> createState() => _Paso1State();
}

String _normalizarCelular(String input) {
  final digits = input.replaceAll(RegExp(r'\D'), '');
  String numero;
  if (digits.length >= 11 && digits.startsWith('51')) {
    numero = digits.substring(2);
  } else if (digits.length >= 12 && digits.startsWith('051')) {
    numero = digits.substring(3);
  } else {
    numero = digits;
  }
  return numero.length > 9 ? numero.substring(0, 9) : numero;
}

class _Paso1State extends ConsumerState<_Paso1> {
  late final TextEditingController _celCtrl;
  late final TextEditingController _aliasCtrl;

  @override
  void initState() {
    super.initState();
    _celCtrl = TextEditingController(
      text: ref.read(nuevaCotizacionProvider).celular,
    );
    _aliasCtrl = TextEditingController(
      text: ref.read(nuevaCotizacionProvider).alias,
    );
  }

  @override
  void dispose() {
    _celCtrl.dispose();
    _aliasCtrl.dispose();
    super.dispose();
  }

  void _onCelularChanged(String raw, NuevaCotizacionNotifier notifier) {
    final normalizado = _normalizarCelular(raw);
    if (normalizado != raw) {
      _celCtrl.value = TextEditingValue(
        text: normalizado,
        selection: TextSelection.collapsed(offset: normalizado.length),
      );
    }
    notifier.setCelular(normalizado);
  }

  // Flujo real del usuario: copia el número/alias desde WhatsApp y lo pega
  // acá — no lo tipea. Botón de pegar explícito porque el chip de sugerencia
  // del portapapeles del teclado no siempre aparece (depende de versión de
  // Android/teclado instalado).
  Future<void> _pegarCelular(NuevaCotizacionNotifier notifier) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final texto = data?.text;
    if (texto == null || texto.isEmpty) return;
    _onCelularChanged(texto, notifier);
  }

  Future<void> _pegarAlias(NuevaCotizacionNotifier notifier) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final texto = data?.text?.trim();
    if (texto == null || texto.isEmpty) return;
    _aliasCtrl.value = TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );
    notifier.setAlias(texto);
  }

  @override
  Widget build(BuildContext context) {
    // select() por campo — sin esto, cualquier cambio en Paso2/Paso3 (ml
    // agregado, descuento, delivery) reconstruía este Paso1 aunque no esté
    // visible.
    final modo        = ref.watch(nuevaCotizacionProvider.select((s) => s.modo));
    final celular     = ref.watch(nuevaCotizacionProvider.select((s) => s.celular));
    final alias       = ref.watch(nuevaCotizacionProvider.select((s) => s.alias));
    final paso1Valido = ref.watch(nuevaCotizacionProvider.select((s) => s.paso1Valido));
    final notifier    = ref.read(nuevaCotizacionProvider.notifier);

    // Mantiene los controllers sincronizados con el estado — necesario para
    // que al cambiar de modo (celular <-> alias) el campo oculto se vacíe
    // visualmente, ya que setModo() limpia el campo del modo anterior.
    if (_celCtrl.text != celular) _celCtrl.text = celular;
    if (_aliasCtrl.text != alias) _aliasCtrl.text = alias;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              const Icon(Icons.request_quote_rounded,
                  color: AppColors.primary, size: 22),
              const SizedBox(width: AppSpacing.sm),
              Text('Nueva cotización',
                  style: AppTextStyles.heading2.copyWith(fontSize: 18)),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          _ModoIdentificadorToggle(
            modo: modo,
            onChanged: notifier.setModo,
          ),
          const SizedBox(height: AppSpacing.lg),
          if (modo == 'celular') ...[
            Text(
              'Celular del cliente',
              style: AppTextStyles.body.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _celCtrl,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.phone_outlined, size: 18),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.content_paste_rounded, size: 18),
                  tooltip: 'Pegar',
                  onPressed: () => _pegarCelular(notifier),
                ),
                hintText: '+51 987654321 o 987654321',
                helperText: 'Acepta formato WhatsApp, con o sin código de país',
                counterText: '',
                filled: true,
                fillColor: AppColors.primaryPale,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  borderSide: const BorderSide(color: AppColors.primaryLight),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                ),
              ),
              onChanged: (v) => _onCelularChanged(v, notifier),
            ),
          ] else ...[
            Text(
              'Alias de WhatsApp del cliente',
              style: AppTextStyles.body.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _aliasCtrl,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.alternate_email_rounded, size: 18),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.content_paste_rounded, size: 18),
                  tooltip: 'Pegar',
                  onPressed: () => _pegarAlias(notifier),
                ),
                hintText: '@perfutecalima',
                helperText: 'Sin espacios, tal como aparece en WhatsApp',
                filled: true,
                fillColor: AppColors.primaryPale,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  borderSide: const BorderSide(color: AppColors.primaryLight),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                ),
              ),
              onChanged: notifier.setAlias,
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: paso1Valido ? widget.onSiguiente : null,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: const Text('Continuar — agregar perfumes'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Paso 2: Seleccionar perfumes ──────────────────────────────────────────────

class _Paso2 extends ConsumerStatefulWidget {
  const _Paso2({required this.onAnterior, required this.onSiguiente});
  final VoidCallback onAnterior;
  final VoidCallback onSiguiente;

  @override
  ConsumerState<_Paso2> createState() => _Paso2State();
}

class _Paso2State extends ConsumerState<_Paso2> {
  String _filtro = '';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    // El buscador filtra sobre lo ya cargado; sin esto solo se ve
    // la primera página (50 perfumes) del catálogo paginado.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(catalogoProvider.notifier).loadAll(),
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // select() por campo — antes esta pantalla re-filtraba TODO el catálogo
    // en cada rebuild disparado por cambios ajenos a ella (ej. tipear el
    // celular en Paso1), porque watcheaba el NuevaCotizacionState completo.
    final cesta               = ref.watch(nuevaCotizacionProvider.select((s) => s.cesta));
    final total                = ref.watch(nuevaCotizacionProvider.select((s) => s.total));
    final indicesConDescuento = ref.watch(nuevaCotizacionProvider.select((s) => s.indicesConDescuento));
    final cestaValida          = ref.watch(nuevaCotizacionProvider.select((s) => s.cestaValida));
    final notifier             = ref.read(nuevaCotizacionProvider.notifier);
    final catalogoState        = ref.watch(catalogoProvider);

    final perfumes = catalogoState.perfumes.where((p) {
      if (_filtro.isEmpty) return true;
      final q = _filtro.toLowerCase();
      return p.nombre.toLowerCase().contains(q) ||
          p.marca.toLowerCase().contains(q);
    }).toList();
    // Map en vez de indexWhere por fila — evita O(n·m) al renderizar la
    // lista completa de perfumes contra la cesta en cada build.
    final cestaPorPerfume = {
      for (final item in cesta) item.perfume.idPerfume: item,
    };

    return Column(
      children: [
        // _CestaPanel con estado controlado desde aquí
        if (cesta.isNotEmpty)
          _CestaPanel(
            cesta:    cesta,
            total:    total,
            indicesConDescuento: indicesConDescuento,
            onQuitar: (i) {
              HapticFeedback.lightImpact();
              notifier.quitarItem(i);
            },
          ),

        // Buscador
        Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Buscar perfume o marca...',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              // solo la X del campo, sin "Limpiar" redundante
              suffixIcon: _filtro.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _filtro = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: AppColors.primaryPale,
              contentPadding:
                  const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
              ),
            ),
            onChanged: (v) => setState(() => _filtro = v),
          ),
        ),

        // contador sin "Limpiar" duplicado
        if (!catalogoState.isLoading)
          Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md + AppSpacing.sm),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _filtro.isEmpty
                    ? '${perfumes.length} perfumes'
                    : '${perfumes.length} resultado${perfumes.length != 1 ? 's' : ''} para "$_filtro"',
                style: AppTextStyles.bodySmall
                    .copyWith(color: AppColors.textMuted),
              ),
            ),
          ),

        // Lista de perfumes
        Expanded(
          child: catalogoState.isLoading
              ? Shimmer.fromColors(
                  baseColor: AppColors.primaryLight,
                  highlightColor: AppColors.primaryPale,
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md),
                    itemCount: 6,
                    itemBuilder: (_, i) => Container(
                      height: 64,
                      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusMd),
                      ),
                    ),
                  ),
                )
              : perfumes.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.search_off_rounded,
                              size: 48, color: AppColors.textFaint),
                          const SizedBox(height: 8),
                          Text(
                            'Sin resultados para "$_filtro"',
                            style: AppTextStyles.body
                                .copyWith(color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md),
                      itemCount: perfumes.length,
                      itemBuilder: (_, i) {
                        final p = perfumes[i];
                        final itemEnCesta = cestaPorPerfume[p.idPerfume];
                        return _PerfumeRow(
                          key:         ValueKey(p.idPerfume),
                          perfume:     p,
                          itemEnCesta: itemEnCesta,
                          onAgregar: (ml) {
                            HapticFeedback.lightImpact();
                            notifier.agregarItem(p, ml);
                            // Limpia el buscador para tipear el siguiente
                            // perfume sin borrar a mano.
                            if (_filtro.isNotEmpty) {
                              _searchCtrl.clear();
                              setState(() => _filtro = '');
                            }
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(SnackBar(
                                content: Row(children: [
                                  const Icon(Icons.check_circle_rounded,
                                      size: 16, color: Colors.white),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${p.nombre} añadido',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ]),
                                duration: const Duration(milliseconds: 1600),
                                behavior: SnackBarBehavior.floating,
                                backgroundColor: AppColors.success,
                                margin: const EdgeInsets.fromLTRB(
                                    AppSpacing.md, 0,
                                    AppSpacing.md, AppSpacing.md),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusSm),
                                ),
                              ));
                          },
                          onQuitar: itemEnCesta != null
                              ? () {
                                  HapticFeedback.lightImpact();
                                  notifier.quitarItemPorId(p.idPerfume);
                                }
                              : null,
                        );
                      },
                    ),
        ),

        // Botones navegación
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: widget.onAnterior,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Atrás'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: cestaValida ? widget.onSiguiente : null,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: const Text('Revisar cotización'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Fila de perfume con botones ml (B + H) ────────────────────────────────────

class _PerfumeRow extends StatefulWidget {
  const _PerfumeRow({
    super.key,
    required this.perfume,
    required this.itemEnCesta,
    required this.onAgregar,
    this.onQuitar,
  });
  final Perfume             perfume;
  final ItemCesta?          itemEnCesta;
  final void Function(int ml) onAgregar;
  final VoidCallback?       onQuitar;

  @override
  State<_PerfumeRow> createState() => _PerfumeRowState();
}

class _PerfumeRowState extends State<_PerfumeRow> {
  // Colapsado por default: la mayoría de perfumes no tiene completos
  // configurados, y de tenerlos, la venta de decant (2/5/10ml) sigue siendo
  // el caso común — no queremos que la fila crezca por default en todas.
  bool _completoExpandido = false;

  @override
  Widget build(BuildContext context) {
    final perfume     = widget.perfume;
    final itemEnCesta = widget.itemEnCesta;

    return AnimatedContainer(
      duration: _kNormal,
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: itemEnCesta != null ? AppColors.primaryPale : AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: itemEnCesta != null ? AppColors.primary : AppColors.primaryLight,
          width: itemEnCesta != null ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
          // Info del perfume
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  perfume.nombre,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  perfume.marca.toUpperCase(),
                  style: AppTextStyles.marca.copyWith(
                    fontSize: 11,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: AppSpacing.sm),

          // Chip en cesta o botones ml (B: Wrap para responsividad)
          if (itemEnCesta != null)
            Semantics(
              button: true,
              label:
                  '${itemEnCesta.ml}ml agregado por S/${_fmtPrecio(itemEnCesta.precio)}. Toca para quitar del pedido',
              child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              child: InkWell(
                onTap: widget.onQuitar,
                splashColor: AppColors.primaryDark.withValues(alpha: 0.3),
                highlightColor: AppColors.primaryDark.withValues(alpha: 0.15),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                      const SizedBox(width: 4),
                      Text(
                        '${itemEnCesta.ml}ml · S/${_fmtPrecio(itemEnCesta.precio)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.close_rounded, size: 12, color: Colors.white70),
                    ],
                  ),
                ),
              ),
            ),
            )
          else
              Row(
              children: [
                if (perfume.precio2ml != null)
                  _MlBtn(ml: 2, precio: perfume.precio2ml!, onTap: () => widget.onAgregar(2)),
                if (perfume.precio5ml != null)
                  _MlBtn(ml: 5, precio: perfume.precio5ml!, onTap: () => widget.onAgregar(5)),
                if (perfume.precio10ml != null)
                  _MlBtn(ml: 10, precio: perfume.precio10ml!, onTap: () => widget.onAgregar(10)),
              ],
            ),
            ],
          ),
          if (perfume.completos.isNotEmpty && itemEnCesta == null) ...[
            const SizedBox(height: AppSpacing.xs),
            InkWell(
              onTap: () => setState(() => _completoExpandido = !_completoExpandido),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _completoExpandido ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '¿Frasco completo?',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_completoExpandido)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final c in perfume.completos)
                      _MlBtn(ml: c.ml, precio: c.precio, onTap: () => widget.onAgregar(c.ml)),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// botón ml, animación 160ms (era 120ms)
class _MlBtn extends StatefulWidget {
  const _MlBtn({
    required this.ml,
    required this.precio,
    required this.onTap,
  });
  final int          ml;
  final double       precio;
  final VoidCallback onTap;

  @override
  State<_MlBtn> createState() => _MlBtnState();
}

class _MlBtnState extends State<_MlBtn> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double>   _scale;

  @override
  void initState() {
    super.initState();
    _ctrl  = AnimationController(vsync: this, duration: _kFast);
    _scale = Tween(begin: 1.0, end: 0.88).animate(
        CurvedAnimation(parent: _ctrl, curve: Curves.easeIn));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  // El scale-in/out es puramente visual — antes se esperaba a que terminara
  // (~320ms) para recién agregar el ítem a la cesta, lo que hacía sentir
  // lento agregar varios perfumes seguidos. Ahora onTap() corre al toque y
  // la animación se dispara en paralelo, sin bloquearlo.
  void _onTap() {
    widget.onTap();
    _ctrl.forward().then((_) {
      if (mounted) _ctrl.reverse();
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: AppSpacing.sm),
        child: Semantics(
          button: true,
          label: 'Agregar ${widget.ml}ml por S/${_fmtPrecio(widget.precio)}',
          child: GestureDetector(
          onTap: _onTap,
          child: ScaleTransition(
            scale: _scale,
            child: Container(
              // vertical 10 (era 6): acerca el alto real del botón al mínimo
              // táctil de 44dp — antes rondaba 34px y generaba mis-taps al
              // agregar perfumes seguidos.
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                boxShadow: const [
                  BoxShadow(
                    color: AppColors.shadowColor,
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${widget.ml}ml',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'S/${_fmtPrecio(widget.precio)}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
      );
}

// ── Paso 3: Resumen + confirmar ───────────────────────────────────────────────

class _Paso3 extends ConsumerStatefulWidget {
  const _Paso3({required this.onAnterior, required this.onGuardar});
  final VoidCallback onAnterior;
  final VoidCallback onGuardar;

  @override
  ConsumerState<_Paso3> createState() => _Paso3State();
}

class _Paso3State extends ConsumerState<_Paso3> {
  bool _modoSeleccion = false;

  @override
  Widget build(BuildContext context) {
    // select() por campo — Paso3 usa casi todo el estado, pero al menos
    // evita rebuild cuando cambia `modo`/`paso` solos (navegación) sin que
    // cambie nada de lo que esta pantalla realmente muestra.
    final celular             = ref.watch(nuevaCotizacionProvider.select((s) => s.celular));
    final alias                = ref.watch(nuevaCotizacionProvider.select((s) => s.alias));
    final cesta                = ref.watch(nuevaCotizacionProvider.select((s) => s.cesta));
    final indicesConDescuento = ref.watch(nuevaCotizacionProvider.select((s) => s.indicesConDescuento));
    final conDescuento         = ref.watch(nuevaCotizacionProvider.select((s) => s.conDescuento));
    final algunDescuento       = ref.watch(nuevaCotizacionProvider.select((s) => s.algunDescuento));
    final ahorro                = ref.watch(nuevaCotizacionProvider.select((s) => s.ahorro));
    final conDelivery          = ref.watch(nuevaCotizacionProvider.select((s) => s.conDelivery));
    final montoDelivery        = ref.watch(nuevaCotizacionProvider.select((s) => s.montoDelivery));
    final subtotalOriginal    = ref.watch(nuevaCotizacionProvider.select((s) => s.subtotalOriginal));
    final subtotal              = ref.watch(nuevaCotizacionProvider.select((s) => s.subtotal));
    final totalConDelivery    = ref.watch(nuevaCotizacionProvider.select((s) => s.totalConDelivery));
    final error                 = ref.watch(nuevaCotizacionProvider.select((s) => s.error));
    final registrando          = ref.watch(nuevaCotizacionProvider.select((s) => s.registrando));
    final cestaValida          = ref.watch(nuevaCotizacionProvider.select((s) => s.cestaValida));
    final notifier              = ref.read(nuevaCotizacionProvider.notifier);
    bool precioTieneDescuento(int i) => indicesConDescuento.contains(i);
    double precioEfectivo(int i, double precio) =>
        precioTieneDescuento(i) ? precioConDescuento(precio) : precio;

    // Quitar + snackbar con "Deshacer" — compartido entre el swipe y el
    // ícono de borrar de ItemCestaCard, antes tenían comportamiento
    // distinto (uno ofrecía deshacer, el otro no) para la misma acción
    // sobre la misma fila. `notifier` ya está resuelto (no vuelve a leer
    // `ref`) así que "Deshacer" sigue andando aunque el usuario ya haya
    // saltado a la pantalla de ticket y esta State se haya desmontado — el
    // snapshot y el chequeo de "cotización ya enviada" viven en el
    // notifier (deshacerUltimoQuitado), no acá.
    void quitarConUndo(ItemCesta item) {
      HapticFeedback.lightImpact();
      notifier.quitarItemPorId(item.perfume.idPerfume);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('${item.perfume.nombre} eliminado'),
          action: SnackBarAction(
            label: 'Deshacer',
            onPressed: notifier.deshacerUltimoQuitado,
          ),
          duration: const Duration(seconds: 3),
        ));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Datos del cliente
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.primaryPale,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(color: AppColors.primaryLight),
            ),
            child: Row(
              children: [
                Icon(
                  celular.isNotEmpty
                      ? Icons.phone_outlined
                      : Icons.alternate_email_rounded,
                  size: 18, color: AppColors.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  celular.isNotEmpty
                      ? celular
                      : '@${_sinArroba(alias)}',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: AppSpacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Perfumes cotizados',
                style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
              ),
              TextButton(
                onPressed: () => setState(() => _modoSeleccion = !_modoSeleccion),
                child: Text(_modoSeleccion ? 'Listo' : 'Elegir productos'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),

          // Items de la cesta
          ...cesta.asMap().entries.map((e) {
            final seleccionado = precioTieneDescuento(e.key);
            return Dismissible(
              key: ValueKey('${e.value.perfume.idPerfume}_${e.value.ml}_${e.key}'),
              direction: DismissDirection.endToStart,
              onDismissed: (_) => quitarConUndo(e.value),
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: AppSpacing.lg),
                margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.errorSurface,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Icon(Icons.delete_rounded, color: AppColors.error, size: 20),
                    SizedBox(width: 4),
                    Text('Eliminar',
                        style: TextStyle(
                          color: AppColors.error,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        )),
                    SizedBox(width: AppSpacing.sm),
                  ],
                ),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ItemCestaCard(
                          item:           e.value,
                          index:          e.key,
                          onQuitar:       () => quitarConUndo(e.value),
                          nombreFontSize: 15,
                          marcaFontSize:  12,
                        ),
                      ),
                      // Completos: precio fijo de lista, sin chip de descuento
                      // (toggleItemDescuento ya lo bloquea, pero mostrarlo
                      // tappable sin efecto confunde).
                      if (_modoSeleccion && !e.value.esCompleto) ...[
                        const SizedBox(width: AppSpacing.sm),
                        _DescuentoChip(
                          seleccionado: seleccionado,
                          onTap: () => notifier.toggleItemDescuento(e.key),
                        ),
                      ],
                    ],
                  ),
                  if (seleccionado)
                    Padding(
                      padding: const EdgeInsets.only(
                          bottom: AppSpacing.sm, right: AppSpacing.md),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            'S/ ${_fmtPrecio(e.value.precio)}',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textMuted,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '→  S/ ${_fmtPrecio(precioEfectivo(e.key, e.value.precio))}',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          }),

          const SizedBox(height: AppSpacing.sm),

          // Toggle descuento 10%
          AnimatedContainer(
            duration: _kNormal,
            decoration: BoxDecoration(
              color: conDescuento
                  ? AppColors.primaryPale
                  : AppColors.surface,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(
                color: conDescuento
                    ? AppColors.primary
                    : AppColors.primaryLight,
                width: conDescuento ? 1.5 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd - 1),
              child: InkWell(
                onTap: notifier.toggleDescuento,
                splashColor: AppColors.primaryLight,
                highlightColor: AppColors.primaryPale.withValues(alpha: 0.5),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                  child: Row(
                    children: [
                      Icon(
                        Icons.local_offer_rounded,
                        size: 20,
                        color: conDescuento
                            ? AppColors.primary
                            : AppColors.textMuted,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Descuento 10%',
                              style: AppTextStyles.body.copyWith(
                                fontWeight: FontWeight.w600,
                                color: conDescuento
                                    ? AppColors.primaryDark
                                    : AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              algunDescuento
                                  ? 'ahorras S/ ${ahorro.toStringAsFixed(2)}'
                                  : 'aplica 10% sobre cada perfume',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: algunDescuento
                                    ? AppColors.success
                                    : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: conDescuento,
                        onChanged: (_) => notifier.toggleDescuento(),
                        activeThumbColor: AppColors.primary,
                        activeTrackColor: AppColors.primaryLight,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: AppSpacing.sm),

          // Toggle delivery
          AnimatedContainer(
            duration: _kNormal,
            decoration: BoxDecoration(
              color: conDelivery
                  ? AppColors.primaryPale
                  : AppColors.surface,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(
                color: conDelivery
                    ? AppColors.primary
                    : AppColors.primaryLight,
                width: conDelivery ? 1.5 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd - 1),
              child: InkWell(
                onTap: notifier.toggleDelivery,
                splashColor: AppColors.primaryLight,
                highlightColor: AppColors.primaryPale.withValues(alpha: 0.5),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                  child: Row(
                children: [
                  Icon(
                    Icons.delivery_dining_rounded,
                    size: 20,
                    color: conDelivery
                        ? AppColors.primary
                        : AppColors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Incluir delivery',
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: conDelivery
                                ? AppColors.primaryDark
                                : AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          '+S/ ${montoDelivery.toStringAsFixed(2)} (solo en el mensaje al cliente)',
                          style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: conDelivery,
                    onChanged: (_) => notifier.toggleDelivery(),
                    activeThumbColor: AppColors.primary,
                    activeTrackColor: AppColors.primaryLight,
                  ),
                ],
                  ),     // Row
                ),       // Padding
              ),         // InkWell
            ),           // ClipRRect
          ),             // AnimatedContainer

          // Monto del delivery — solo visible con delivery activo
          AnimatedSize(
            duration: _kNormal,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: conDelivery
                ? Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Row(
                      children: [
                        for (final monto
                            in NuevaCotizacionState.opcionesDelivery) ...[
                          if (monto != NuevaCotizacionState.opcionesDelivery.first)
                            const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: ChoiceChip(
                              label: SizedBox(
                                width: double.infinity,
                                child: Text(
                                  'S/ ${monto.toStringAsFixed(0)}',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              selected: montoDelivery == monto,
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                notifier.setMontoDelivery(monto);
                              },
                              showCheckmark: false,
                              selectedColor: AppColors.primary,
                              backgroundColor: AppColors.surface,
                              labelStyle: AppTextStyles.body.copyWith(
                                fontWeight: FontWeight.w700,
                                color: montoDelivery == monto
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                              side: BorderSide(
                                color: montoDelivery == monto
                                    ? AppColors.primary
                                    : AppColors.primaryLight,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusXxl),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),

          const SizedBox(height: AppSpacing.sm),

          // Total — AnimatedSize porque el bloque DESCUENTO/DELIVERY
          // aparece o desaparece según los toggles de arriba; sin esto el
          // alto del resumen saltaba de golpe en vez de acompañar la
          // transición suave que ya tienen esos toggles.
          AnimatedSize(
            duration: _kNormal,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.primaryDark,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'SUBTOTAL',
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Text(
                      algunDescuento
                          ? 'S/ ${subtotalOriginal.toStringAsFixed(2)}'
                          : 'S/ ${subtotal.toStringAsFixed(2)}',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        decoration: algunDescuento ? TextDecoration.lineThrough : null,
                        decorationColor: Colors.white54,
                      ),
                    ),
                  ],
                ),
                if (algunDescuento) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'DESCUENTO -10%',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                        ),
                      ),
                      Text(
                        '-S/ ${ahorro.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: AppColors.successOnDark,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
                if (conDelivery) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'DELIVERY',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                        ),
                      ),
                      Text(
                        'S/ ${montoDelivery.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const Divider(color: Colors.white24, height: 16),
                ],
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'TOTAL COTIZACIÓN',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Text(
                      'S/ ${totalConDelivery.toStringAsFixed(2)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            ),
          ),

          if (error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.errorSurface,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                border: Border.all(
                    color: AppColors.error.withValues(alpha: 0.3)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline_rounded,
                      size: 16, color: AppColors.error),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      error,
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.error),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: AppSpacing.lg),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: registrando ? null : widget.onAnterior,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Editar'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: registrando || !cestaValida
                      ? null
                      : widget.onGuardar,
                  icon: registrando
                      ? const SizedBox(
                          width: 16, height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                  label: Text(
                      registrando ? 'Guardando...' : 'Enviar cotización'),
                  style: FilledButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Chip de descuento por item ───────────────────────────────────────────────

class _DescuentoChip extends StatelessWidget {
  const _DescuentoChip({required this.seleccionado, required this.onTap});
  final bool         seleccionado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: _kFast,
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: 6),
          decoration: BoxDecoration(
            color: seleccionado ? AppColors.primary : AppColors.surface,
            borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
            border: Border.all(
              color: seleccionado ? AppColors.primary : AppColors.primaryLight,
              width: seleccionado ? 1.5 : 1,
            ),
          ),
          child: Text(
            '10%',
            style: AppTextStyles.priceLabel.copyWith(
              color: seleccionado ? Colors.white : AppColors.textMuted,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
}

// ── Ticket de éxito ───────────────────────────────────────────────────────────

class _TicketExito extends StatefulWidget {
  const _TicketExito({
    required this.idCotizacion,
    required this.celular,
    required this.alias,
    required this.total,
    required this.cesta,
    required this.costoDelivery,
    required this.indicesConDescuento,
    required this.onNueva,
  });
  final String          idCotizacion;
  final String          celular;
  final String?         alias;
  final double          total;
  final List<ItemCesta> cesta;
  // 0 = sin delivery
  final double          costoDelivery;
  final Set<int>        indicesConDescuento;
  final VoidCallback    onNueva;

  @override
  State<_TicketExito> createState() => _TicketExitoState();
}

class _TicketExitoState extends State<_TicketExito>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double>   _scale;
  late final Animation<double>   _fade;

  @override
  void initState() {
    super.initState();
    _ctrl  = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
    _scale = CurvedAnimation(parent: _ctrl, curve: Curves.elasticOut);
    _fade  = CurvedAnimation(parent: _ctrl, curve: Curves.easeIn);
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _abrirWhatsApp() async {
    const sep = '────────────────────';
    const numeros = ['1️⃣', '2️⃣', '3️⃣', '4️⃣', '5️⃣', '6️⃣', '7️⃣', '8️⃣', '9️⃣', '🔟'];
    final bloques = <String>[];
    var ahorroTotal = 0.0;
    for (var idx = 0; idx < widget.cesta.length; idx++) {
      final i = widget.cesta[idx];
      final nombreCompleto = '${i.perfume.marca} ${i.perfume.nombre}'.trim();
      final tieneDescuento = widget.indicesConDescuento.contains(idx);
      final precioMostrado =
          tieneDescuento ? precioConDescuento(i.precio) : i.precio;
      if (tieneDescuento) ahorroTotal += i.precio - precioMostrado;
      final precioLine = tieneDescuento
          ? '~S/ ${i.precio.toStringAsFixed(2)}~  ➡️ *S/ ${precioMostrado.toStringAsFixed(2)}*'
          : '*S/ ${precioMostrado.toStringAsFixed(2)}*';
      final numero = idx < numeros.length ? numeros[idx] : '*${idx + 1}.*';
      bloques.add(
        '$numero 🌸 *$nombreCompleto*\n'
        '     📏 ${i.ml}ml  ·  💰 $precioLine',
      );
    }
    final descuentoLine = widget.indicesConDescuento.isNotEmpty
        ? '🎉 *Descuento 10%* — ahorras S/ ${ahorroTotal.toStringAsFixed(2)}\n'
        : '';
    final deliveryLine = widget.costoDelivery > 0
        ? '🛵 Delivery: +S/ ${widget.costoDelivery.toStringAsFixed(2)}\n'
        : '';
    final texto =
        '✨ *Tu cotización — Perfuteca* ✨\n$sep\n\n'
        '${bloques.join('\n\n')}\n\n'
        '$sep\n$descuentoLine$deliveryLine'
        '💰 *Total: S/ ${widget.total.toStringAsFixed(2)}*\n$sep\n\n'
        '_Si confirmas, te envío los datos de Yape para que puedas apartar 💛_';
    final numero = widget.celular.replaceAll(RegExp(r'\D'), '');
    try {
      await abrirWhatsAppBusiness(celular: numero, alias: widget.alias, mensaje: texto);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo abrir WhatsApp'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: FadeTransition(
        opacity: _fade,
        child: Column(
          children: [
            const SizedBox(height: AppSpacing.xl),
            ScaleTransition(
              scale: _scale,
              child: Container(
                width: 80, height: 80,
                decoration: BoxDecoration(
                  color: AppColors.success,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.success.withValues(alpha: 0.35),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(Icons.check_rounded,
                    color: Colors.white, size: 44),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              '¡Cotización enviada!',
              style: AppTextStyles.heading2,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            _ReceiptCard(
              idCotizacion: widget.idCotizacion,
              celular:      widget.celular,
              alias:        widget.alias,
              cesta:        widget.cesta,
              costoDelivery: widget.costoDelivery,
              total:        widget.total,
              indicesConDescuento: widget.indicesConDescuento,
            ),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _abrirWhatsApp,
                icon: const Icon(Icons.send_rounded, size: 18),
                label: const Text('Enviar por WhatsApp'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.whatsapp,
                  side: const BorderSide(color: AppColors.whatsapp),
                  padding:
                      const EdgeInsets.symmetric(vertical: AppSpacing.md),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: widget.onNueva,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Nueva cotización'),
                style: FilledButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(vertical: AppSpacing.md),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Panel expandible de cesta ─────────────────────────────────────────────────

class _CestaPanel extends StatefulWidget {
  const _CestaPanel({
    required this.cesta,
    required this.total,
    required this.onQuitar,
    this.indicesConDescuento = const {},
  });
  final List<ItemCesta>    cesta;
  final double             total;
  final void Function(int) onQuitar;
  final Set<int>           indicesConDescuento;

  @override
  State<_CestaPanel> createState() => _CestaPanelState();
}

class _CestaPanelState extends State<_CestaPanel> {
  bool _expandido = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _kNormal,
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
      decoration: BoxDecoration(
        color: _expandido ? AppColors.surface : AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: _expandido ? AppColors.primary : AppColors.primaryLight,
          width: _expandido ? 1.5 : 1,
        ),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _expandido = !_expandido),
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Row(
                children: [
                  const Icon(Icons.shopping_bag_outlined,
                      size: 16, color: AppColors.primary),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '${widget.cesta.length} ítem${widget.cesta.length != 1 ? 's' : ''} seleccionado${widget.cesta.length != 1 ? 's' : ''}',
                    style: AppTextStyles.body
                        .copyWith(color: AppColors.primaryDark),
                  ),
                  const Spacer(),
                  Text(
                    'S/ ${widget.total.toStringAsFixed(2)}',
                    style: AppTextStyles.price
                        .copyWith(fontSize: 14, color: AppColors.primaryDark),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  AnimatedRotation(
                    turns: _expandido ? 0.5 : 0,
                    duration: _kNormal,
                    child: const Icon(Icons.expand_more_rounded,
                        size: 18, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
          if (_expandido) ...[
            const Divider(height: 1),
            ...widget.cesta.asMap().entries.map((e) => Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md, AppSpacing.sm, AppSpacing.sm, 0),
                  child: Row(
                    children: [
                      Container(
                        width: 28, height: 20,
                        decoration: BoxDecoration(
                          color: AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Center(
                          child: Text(
                            '${e.value.ml}ml',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          e.value.perfume.nombre,
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Builder(builder: (context) {
                        final conDescuento =
                            widget.indicesConDescuento.contains(e.key);
                        final precioMostrado = conDescuento
                            ? precioConDescuento(e.value.precio)
                            : e.value.precio;
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (conDescuento) ...[
                              Text(
                                'S/ ${e.value.precio.toStringAsFixed(2)}',
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textMuted,
                                  decoration: TextDecoration.lineThrough,
                                  fontSize: 10,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              'S/ ${precioMostrado.toStringAsFixed(2)}',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: conDescuento
                                    ? AppColors.success
                                    : AppColors.primaryDark,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        );
                      }),
                      IconButton(
                        icon: const Icon(Icons.close_rounded,
                            size: 16, color: AppColors.error),
                        onPressed: () => widget.onQuitar(e.key),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                            minWidth: 32, minHeight: 32),
                      ),
                    ],
                  ),
                )),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}

// ── Ticket de recibo (F: más compacto, ID prominente) ────────────────────────

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({
    required this.idCotizacion,
    required this.celular,
    this.alias,
    required this.cesta,
    required this.costoDelivery,
    required this.total,
    this.indicesConDescuento = const {},
  });
  final String          idCotizacion;
  final String          celular;
  final String?         alias;
  final List<ItemCesta> cesta;
  // 0 = sin delivery
  final double          costoDelivery;
  final double          total;
  final Set<int>        indicesConDescuento;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        boxShadow: [
          BoxShadow(color: AppColors.shadowColor, blurRadius: 20, offset: Offset(0, 6)),
          BoxShadow(color: AppColors.shadowColor, blurRadius: 4,  offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        children: [
          const _PerforatedEdge(),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
            child: Column(
              children: [
                // cabecera con icono + ID badge prominente con fondo primary
                Row(
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.local_florist_rounded,
                            size: 13, color: AppColors.primary),
                        SizedBox(width: 5),
                        Text(
                          'PERFUTECA',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: AppColors.primaryDark,
                            letterSpacing: 2,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    // ID badge fondo primary, texto blanco — más visible
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        idCotizacion,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                // Celular o alias — lo que se haya guardado
                Row(
                  children: [
                    Icon(
                      celular.isNotEmpty
                          ? Icons.phone_outlined
                          : Icons.alternate_email_rounded,
                      size: 12, color: AppColors.textMuted,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      celular.isNotEmpty
                          ? celular
                          : '@${_sinArroba(alias ?? '')}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                const _DashedDivider(),
                const SizedBox(height: AppSpacing.sm),
                // items más compactos (bottom: 5 en vez de 8)
                ...cesta.asMap().entries.map((e) {
                  final i = e.value;
                  final conDescuento = indicesConDescuento.contains(e.key);
                  final precioMostrado =
                      conDescuento ? precioConDescuento(i.precio) : i.precio;
                  return Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    children: [
                      const Icon(Icons.local_florist_outlined,
                          size: 10, color: AppColors.primary),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '${i.perfume.nombre}  ${i.ml}ml',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (conDescuento) ...[
                        Text(
                          'S/ ${i.precio.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        'S/ ${precioMostrado.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: conDescuento
                              ? AppColors.success
                              : AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  );
                }),
                if (costoDelivery > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(
                      children: [
                        const Icon(Icons.delivery_dining_rounded,
                            size: 10, color: AppColors.textMuted),
                        const SizedBox(width: 5),
                        const Expanded(
                          child: Text(
                            'Delivery',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Text(
                          '+ S/ ${costoDelivery.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                const _DashedDivider(),
                const SizedBox(height: AppSpacing.sm),
                // total más impactante con alineación clara
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text(
                      'TOTAL',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textMuted,
                        letterSpacing: 2,
                      ),
                    ),
                    Text(
                      'S/ ${total.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primaryDark,
                        height: 1,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
            ),
          ),
          const _PerforatedEdge(),
        ],
      ),
    );
  }
}

class _PerforatedEdge extends StatelessWidget {
  const _PerforatedEdge();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, constraints) {
          final count = (constraints.maxWidth / 16).floor();
          return SizedBox(
            height: 10,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                count,
                (_) => Container(
                  width: 10, height: 10,
                  decoration: const BoxDecoration(
                    color: AppColors.background,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class _DashedDivider extends StatelessWidget {
  const _DashedDivider();

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 1,
        width: double.infinity,
        child: CustomPaint(painter: _DashedLinePainter()),
      );
}

class _DashedLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.primaryLight
      ..strokeWidth = 1.2;
    double x = 0;
    const dashWidth = 5.0;
    const gapWidth  = 4.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(x + dashWidth, 0), paint);
      x += dashWidth + gapWidth;
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter _) => false;
}
