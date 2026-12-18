# Agradecer solo cuando toca — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** La pestaña Agradecer muestra arriba solo lo que se puede agradecer hoy (Motorizado: día siguiente a la entrega al motorizado; Shalom: ya no aparece en "Seguimiento de envíos" de Shalom Pro); lo demás queda plegado en "Más adelante".

**Architecture:** Backend guarda `Fecha_Entregado` (col R) al marcar Entregado. Flutter decide "¿listo hoy?" con funciones puras (`agradecer_cuando.dart`), reusa la pantalla Shalom Pro en modo `revisar` (lee órdenes sin abrir "Ver detalle") y guarda en SharedPreferences qué órdenes Shalom ya se recogieron.

**Tech Stack:** FastAPI + gspread + pytest · Flutter + Riverpod + freezed + flutter_inappwebview + shared_preferences.

Spec: [../specs/2026-12-17-agradecer-cuando-toca-design.md](../specs/2026-12-17-agradecer-cuando-toca-design.md)

---

## Archivos

Backend (`pythonProject/`, rama `feature/fecha-entregado`):
- Modify `backend/core/config.py` — `COLUMNAS_VENTAS` + `COL_FECHA_ENTREGADO_NUM`.
- Modify `backend/repositories/sheets_repository.py` — `fetch_sales` normaliza `Fecha_Entregado` a `yyyy-mm-dd`.
- Modify `backend/api/routes/ventas.py` — PUT estado Entregado escribe la fecha.
- Modify `backend/api/models.py` — `VentaResponse.fecha_entregado`.
- Modify `tests/test_agradecimiento.py`, `tests/test_shalom_envio.py`.
- Modify `CLAUDE.md` (tabla de hojas + estado de campos).

Flutter (`perfuteca_flutter/`, rama raíz `feature/agradecer-cuando-toca`):
- Modify `lib/models/venta.dart` (+ regenerar), `lib/models/orden_agrupada.dart`.
- Create `lib/core/utils/agradecer_cuando.dart` — reglas puras.
- Modify `lib/core/utils/shalom_pro.dart` — JS acepta `sinDetalle`, devuelve `total` de los contadores; `LecturaShalomPro.total`.
- Create `lib/features/ventas/providers/agradecer_shalom_provider.dart` — store + notifier de revisión.
- Modify `lib/features/ventas/providers/ventas_provider.dart` — `agradecerOrdenesProvider` con espera por orden + reloj.
- Modify `lib/features/ventas/screens/shalom_pro_screen.dart` — modo revisar.
- Modify `lib/features/ventas/screens/agradecer_screen.dart` — "Para hoy" / "Más adelante", botón revisar, "Ya lo recogió".
- Modify `lib/features/ventas/screens/ventas_screen.dart` — badge cuenta solo listos.
- Tests: `test/agradecer_cuando_test.dart` (nuevo), `test/agradecer_ordenes_provider_test.dart`, `test/shalom_pro_test.dart`, `test/agradecer_shalom_provider_test.dart` (nuevo).
- Modify `perfuteca_flutter/CLAUDE.md` (helpers).

---

### Task 1: Backend — columna Fecha_Entregado

- [ ] Test (falla): `COLUMNAS_VENTAS[17] == "Fecha_Entregado"`, `COL_FECHA_ENTREGADO_NUM == 18`; actualizar `test_columnas_shalom_van_despues_de_agradecido` a `COLUMNAS_VENTAS[14:17]`.
- [ ] Test (falla): `PUT estado=Entregado` → cada fila `{COL_ESTADO_NUM: "Entregado", COL_AGRADECIDO_NUM: "Pendiente", COL_FECHA_ENTREGADO_NUM: "'2026-12-17"}` (parchear `ventas_route.hoy_peru` a `date(2026,12,17)`); `parchear_cache_ventas` recibe `"Fecha_Entregado": "2026-12-17"`.
- [ ] Test (falla): `fetch_sales` con `Fecha_Entregado` = `"2026-12-17"`, `46373` (serial) y `""` → `"2026-12-17"`, `"2026-12-17"`, `""`.
- [ ] Test (falla): `VentaResponse(fecha_entregado="2026-12-17")`.
- [ ] Implementar: config, `fetch_sales` (`_fecha_iso` usando `_parse_fecha`), ruta (texto con apóstrofo, USER_ENTERED), modelo.
- [ ] `pytest` completo verde. Commit `feat(backend): guardar Fecha_Entregado al marcar Entregado`.

### Task 2: Flutter — modelo

- [ ] `VentaResponse.fechaEntregado` (`@JsonKey(name: 'fecha_entregado', fromJson: _toStrNullable)`), `OrdenAgrupada.fechaEntregado`.
- [ ] `dart run build_runner build --delete-conflicting-outputs`.

### Task 3: Flutter — reglas puras `agradecer_cuando.dart`

API:

```dart
DateTime? diaEnvioMotorizado({String? fechaEntregado, String? fechaVenta});
DateTime? diaAgradecerMotorizado({String? fechaEntregado, String? fechaVenta});
String claveShalom(OrdenAgrupada o); // orden, o 'id:<idCompra>' sin orden
enum EsperaAgradecer { listo, desde, enCamino, sinRevisar, sinOrden }
typedef Espera = ({EsperaAgradecer tipo, DateTime? desde});
Espera esperaAgradecer(OrdenAgrupada o, {required DateTime hoy, required Set<String> recogidas, required Set<String> enCamino});
class ResultadoRevisionShalom { recogidas, enCamino, requiereConfirmar, error }
ResultadoRevisionShalom revisarRecogidos(LecturaShalomPro l, {required Set<String> ordenes, bool fallo = false, bool enSeguimiento = true});
```

- [ ] Tests (fallan): tabla lun/vie/sáb/dom; fechaEntregado manda; ilegible → null → listo; Shalom recogida/en camino/sin revisar/sin orden/marcada a mano (`id:`); Otros listo; revisarRecogidos: válida, sesión cerrada, página cambiada, incompleta (`total > envios`), fallo, vacía → requiereConfirmar, fuera de Seguimiento → error.
- [ ] Implementar. Tests verdes.

### Task 4: Flutter — lectura Shalom Pro sin detalle + total

- [ ] Test (falla) en `shalom_pro_test.dart`: `lecturaDeShalomPro('{"sesion":true,"filas":2,"total":3,"envios":[...]}').total == 3`; sin `total` → null.
- [ ] JS: `const soloLista = typeof sinDetalle !== 'undefined' && !!sinDetalle;` → `porVer` vacío; contadores con `/En\s+(origen|tr[aá]nsito|reparto|destino)\s*\((\d+)\)/gi` sobre `document.body.innerText`, `total` = suma o `null` si no hay ninguno.
- [ ] Tests verdes.

### Task 5: Flutter — store de revisión Shalom

- [ ] `RevisionShalom {Set<String> recogidas, enCamino; DateTime? ultima}`; `revisionShalomProvider` (AsyncNotifier) con `aplicar(resultado, vigentes)` y `marcarRecogido(clave, vigentes)` (ambos podan a `vigentes`), persistido en SharedPreferences (`agradecer_shalom_recogidas`, `agradecer_shalom_en_camino`, `agradecer_shalom_ultima`).
- [ ] Tests con `SharedPreferences.setMockInitialValues`: aplicar une recogidas, reemplaza enCamino, poda; persiste y recarga.

### Task 6: Flutter — provider de órdenes + badge

- [ ] `relojProvider = Provider<DateTime Function()>((_) => DateTime.now)`.
- [ ] `agradecerOrdenesProvider` agrega `espera: Map<String, Espera>` (por idCompra) usando `revisionShalomProvider.valueOrNull`.
- [ ] Badge en `ventas_screen.dart` cuenta solo `listo`.
- [ ] Test provider: motorizado futuro → `desde`; Shalom sin revisar; tras override de revisión → listo.

### Task 7: Flutter — Shalom Pro modo revisar

- [ ] `ShalomProScreen({this.revisarOrdenes})`; `revisarEnShalomPro(context, ordenes) → Future<ResultadoRevisionShalom?>`.
- [ ] En modo revisar: no precarga pendientes; JS con `sinDetalle: true`; `revisarRecogidos`; error → `_aviso` y se queda; `requiereConfirmar` → diálogo; ok → `pop(resultado)`. Botón: "Revisar envíos".

### Task 8: Flutter — UI Agradecer

- [ ] Por grupo: banner vencidas, (Shalom) botón "Revisar en Shalom Pro" + "Última revisión", tarjetas listas, sección plegable "Más adelante (N)" con `_EsperaCard` compacta (chip motivo, "Omitir", y "Ya lo recogió" si `sinOrden`). Vacío "Nada para agradecer hoy".
- [ ] SnackBar resumen tras revisar.
- [ ] `flutter analyze` + `flutter test` verdes. Commit `feat(flutter): agradecer solo cuando toca`.

### Task 9: Docs + push

- [ ] CLAUDE.md de backend y Flutter.
- [ ] Push backend `feature/fecha-entregado:feature/fecha-entregado-backend`, mover puntero en raíz, push raíz, PRs.
