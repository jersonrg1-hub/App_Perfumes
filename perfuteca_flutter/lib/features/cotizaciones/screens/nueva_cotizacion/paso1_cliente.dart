part of '../nueva_cotizacion_screen.dart';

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
