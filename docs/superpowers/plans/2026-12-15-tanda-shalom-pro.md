# Tanda Shalom Pro Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the one-sheet-per-envío Shalom Pro flow with a single "Tanda Shalom Pro" screen: one clave, all voucher photos at once (auto-matched by OCR orden), "Guardar todos", then "Enviar" per clienta; message agency taken from Shalom Pro.

**Architecture:** Pure logic in `lib/core/utils/tanda_shalom_pro.dart` (agency formatting, photo↔envío matching). State + side effects in an autoDispose Riverpod `Notifier` (`tanda_shalom_pro_provider.dart`). UI-only screen `tanda_shalom_pro_screen.dart`. Reuses `envioShalomProvider.guardar`, `compartirEnvioShalom`, `leerComprobanteShalom`, `cambioEstadoDiferidoProvider`. Spec: `docs/superpowers/specs/2026-12-15-tanda-shalom-pro-design.md`.

**Tech Stack:** Flutter, flutter_riverpod 2.6, image_picker, google_mlkit (existing), share_plus.

All paths below relative to `perfuteca_flutter/`. Run tests from `perfuteca_flutter/`.

---

### Task 1: `agenciaDeShalomPro` (pure)

**Files:** Create `lib/core/utils/tanda_shalom_pro.dart`; Test `test/tanda_shalom_pro_test.dart`

- [ ] Step 1 — failing tests:

```dart
group('agenciaDeShalomPro', () {
  test('4 partes: agencia — distrito, departamento (sin repetir)', () {
    expect(agenciaDeShalomPro('Av Univ. Retablo / Lima / Lima / Comas'),
        'Av Univ. Retablo — Comas, Lima');
  });
  test('3 partes', () {
    expect(agenciaDeShalomPro('Jr Leoncio Prado / San Martin / Tarapoto'),
        'Jr Leoncio Prado — Tarapoto, San Martin');
  });
  test('2 partes', () => expect(agenciaDeShalomPro('Av Lima / Arequipa'), 'Av Lima — Arequipa'));
  test('1 parte', () => expect(agenciaDeShalomPro('Tumbes Puyango'), 'Tumbes Puyango'));
  test('vacío → null', () {
    expect(agenciaDeShalomPro(''), isNull);
    expect(agenciaDeShalomPro(' / '), isNull);
  });
  test('distrito igual al departamento sale una vez', () {
    expect(agenciaDeShalomPro('Av Uno / Tumbes / Tumbes / Tumbes'), 'Av Uno — Tumbes');
  });
});
```

- [ ] Step 2 — run `flutter test test/tanda_shalom_pro_test.dart` → FAIL (no definido).
- [ ] Step 3 — implement:

```dart
String? agenciaDeShalomPro(String destino) {
  final p = [for (final s in destino.split('/')) if (s.trim().isNotEmpty) s.trim()];
  if (p.isEmpty) return null;
  if (p.length == 1) return p.first;
  final lugar = <String>[];
  for (final s in [if (p.length > 2) p.last, p[1]]) {
    if (!lugar.any((l) => l.toLowerCase() == s.toLowerCase())) lugar.add(s);
  }
  return '${p.first} — ${lugar.join(', ')}';
}
```

- [ ] Step 4 — run → PASS. Step 5 — commit `feat(flutter): agencia de Shalom Pro para el mensaje`.

### Task 2: `mensajeShalom(agencia:)`

**Files:** Modify `lib/core/utils/comprobante_shalom.dart` (`mensajeShalom`); Test `test/comprobante_shalom_test.dart`

- [ ] Test: with `agencia: 'Av Univ. Retablo — Comas, Lima'` the line is `📍 Agencia: Av Univ. Retablo — Comas, Lima` (not `orden.direccion`); without it, unchanged.
- [ ] Implement: optional `String? agencia`; `final lugar = (agencia?.trim().isNotEmpty ?? false) ? agencia!.trim() : orden.direccion?.trim() ?? '';`.
- [ ] Run tests, commit.

### Task 3: `emparejarFotos` (pure)

**Files:** `lib/core/utils/tanda_shalom_pro.dart`; `test/tanda_shalom_pro_test.dart`

Signature:

```dart
typedef FotoLeida = ({String ruta, ComprobanteShalom lectura});
typedef Emparejamiento = ({Map<String, String> asignadas, List<String> sinUbicar});
Emparejamiento emparejarFotos(List<FotoLeida> fotos, List<EnvioShalomPro> envios);
```

Rules per photo (first tier with exactly one envío wins): exact orden → orden at 1 digit (Hamming, 9 digits) or `ordenParcial` prefix → código exacto. No unique match → sinUbicar. Two photos same envío → both sinUbicar.

- [ ] Tests (envíos inventados `123456781/K7P3`, `123456999/MN9C`, `223400001/W3DJ`): exacta; un dígito mal; parcial de 8; solo código; parcial que calza con 2 → sin ubicar; dos fotos misma orden → ambas sin ubicar; lectura vacía → sin ubicar.
- [ ] Implement, run, commit `feat(flutter): emparejar fotos de vouchers con envíos de Shalom Pro`.

### Task 4: Provider `TandaShalomProNotifier`

**Files:** Create `lib/features/ventas/providers/tanda_shalom_pro_provider.dart`; Test `test/tanda_shalom_pro_provider_test.dart`

State: `FilaTandaPro {envio, venta, foto, estado (porGuardar|guardando|guardada|error), error, repetida (OrdenShalomRepetidaException?), enviada}`; `TandaProState {filas, clave, leyendoFotos, guardando, sinUbicar}`.

Methods: `iniciar(envios, ventas, pendientes, claveSugerida)`, `cambiarClave`, `elegirVenta(orden, venta)`, `agregarFotos(rutas, {leer})` (OCR injectable for tests), `asignarFoto(ruta, orden)`, `descartarFoto(ruta)`, `quitarFoto(orden)`, `guardarTodos({permitirRepetidaEn})` → returns ventas guardadas en esta pasada, `reintentar(orden, {permitirRepetida})`, `marcarEnviada(orden)`, `mensajeDe(fila)`. Getters: `ventasRepetidas`, `puedeGuardar`, `faltanEnviar`.

- [ ] Tests with `ProviderContainer` overriding `envioShalomProvider` with a fake notifier: save all OK; one fails → others saved, failed has error; repetida → `repetida` set; `agregarFotos` assigns by orden and leaves unmatched in `sinUbicar`; `puedeGuardar` false with invalid clave / sin venta / venta repetida.
- [ ] Implement, run, commit.

### Task 5: Several-at-once entregadas snackbar

**Files:** Modify `lib/features/ventas/widgets/cambio_estado_snackbar.dart`

- [ ] Add `entregarVariasConDeshacer({container, messenger, ordenes})`: `programar` each, one snackbar "N entregadas · Deshacer"; action → `deshacer` all; else `confirmar` each, error snackbar listing failed ids.
- [ ] Commit with Task 6.

### Task 6: Screen `TandaShalomProScreen` + wire-up

**Files:** Create `lib/features/ventas/screens/tanda_shalom_pro_screen.dart`; modify `lib/features/ventas/screens/shalom_pro_screen.dart` (`traerDeShalomPro` pushes the new screen; `_ElegirEnvios` button "Seguir con N envíos"); make `_SelectorVenta` / `_Miniatura` reusable if needed.

- [ ] UI: clave field, "Agregar fotos de vouchers" (galería múltiple / escáner), rows (nombre, venta selector, orden·código, miniatura/cambiar foto, estado), "Marcar entregadas al guardar", bottom button "Guardar todos" → then rows show "Enviar"/"Reenviar". Sin ubicar → dialog "¿De quién es este voucher?". PopScope with "Faltan N por enviar". `mounted` checks after every await. Only `AppColors`/`AppTextStyles`/`AppSpacing`.
- [ ] `flutter analyze` clean, full `flutter test` passes, commit.

### Task 7: Remove dead Shalom Pro path from the sheet

**Files:** `envio_shalom_sheet.dart`, `comprobante_shalom.dart` (`TandaShalom.dePro`, `envios`, `ventas`, `saltados`, `resumenTandaPro`), `shalom_pro.dart` (`ventaParaEnvioPro`, `ventasPropuestas` if unused), their tests.

- [ ] Remove only what has no callers after Task 6 (`grep` each). Analyze + tests, commit.

### Task 8: Docs

- [ ] Update `perfuteca_flutter/CLAUDE.md` helper row for Shalom Pro (tanda screen, `agenciaDeShalomPro`, `emparejarFotos`). Commit.
