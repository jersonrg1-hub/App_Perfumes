# Etiquetas: aviso con sonido y vibración — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Avisar con tono de notificación y vibración cuando termina un pedido, termina el lote o falla la impresión.

**Architecture:** Lógica pura (`avisoAlTerminar`, `patronAviso`) + interfaz `AvisoEtiquetas` con implementación sobre `flutter_ringtone_player` y `vibration`, expuesta por provider; la pantalla la llama al terminar cada tramo. Preferencia on/off en SharedPreferences.

**Tech Stack:** Flutter 3.41, Riverpod 2.6, vibration 3.3.0, flutter_ringtone_player 4.0.0+4, shared_preferences.

Spec: `docs/superpowers/specs/2027-01-02-etiquetas-avisos-design.md`. Comandos desde `perfuteca_flutter/`. No usar `dart format`.

### Task 1: `aviso_etiquetas.dart` (lógica + providers)

- [ ] Test `test/aviso_etiquetas_test.dart`: casos de `avisoAlTerminar` (error → fallo; terminada + quedan → pedidoListo; terminada sin quedan con 2+ → loteListo; con 1 → null; otras fases → null), patrones distintos entre sí, `avisosEtiquetasActivosProvider` por defecto true y `cambiar(false)` persiste.
- [ ] Implementar `lib/features/etiquetas/aviso_etiquetas.dart` según el spec.
- [ ] `flutter test test/aviso_etiquetas_test.dart` PASS. Commit `feat(flutter): avisos de etiquetas (sonido y vibración)`.

### Task 2: Pantalla

- [ ] Tests en `test/etiquetas_screen_test.dart`: `_montar` sobrescribe `avisoEtiquetasProvider` con un falso que guarda los tipos y acepta `avisos: bool` (mock `etiquetas_avisos`). Casos: un pedido de 3 → `[loteListo]`; dos pedidos → `[pedidoListo]` y tras "Imprimir siguiente pedido" `[pedidoListo, loteListo]`; fallo → `[fallo]`; apagado → `[]`; una sola etiqueta → `[]`; menú "Avisos con sonido" apaga y guarda.
- [ ] `_imprimir`: tras `controller.imprimir`, `avisoAlTerminar(fase, quedanPedidos: _tramo + 1 < tramos.length, etiquetasLote: n total)`; si no null y `avisosEtiquetasActivosProvider` true → `unawaited(aviso.avisar(t))`. Menú con `CheckedPopupMenuItem`.
- [ ] `flutter test` + `flutter analyze` sin issues. Commit `feat(flutter): avisar al terminar o fallar la impresión`.

### Task 3: Docs

- [ ] Fila de etiquetas en `perfuteca_flutter/CLAUDE.md`: avisos (`aviso_etiquetas.dart`). Commit `docs(flutter): avisos de etiquetas`.
