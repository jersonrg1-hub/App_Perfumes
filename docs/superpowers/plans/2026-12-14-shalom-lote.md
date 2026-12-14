# Shalom: tanda de vouchers, orden repetida, avisos y clave sugerida — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Escanear varios vouchers Shalom en una tanda, avisar si un Nro. de orden ya está en otra venta, resaltar órdenes dudosas, mostrar el destinatario leído y sugerir la clave del día.

**Architecture:** Lógica pura nueva en `core/utils/comprobante_shalom.dart` (validador, regla de clave, agencia, `TandaShalom`), persistencia de la última clave en `shared_preferences`, y el sheet `envio_shalom_sheet.dart` se reabre en cadena con la cola de fotos. El backend rechaza con 409 `orden_repetida` salvo `permitir_repetida`.

**Tech Stack:** Flutter + Riverpod, ML Kit document scanner, image_picker, shared_preferences; FastAPI + pandas + pytest.

Spec: `docs/superpowers/specs/2026-12-14-shalom-lote-design.md`.

**Ramas:** raíz `feat/flutter-shalom-lote` (ya creada, desde `master`). Backend: dentro de `pythonProject/`, `git checkout -b feat/backend-shalom-orden-repetida` desde `main`; push con `git -C pythonProject push -u origin feat/backend-shalom-orden-repetida:feat/backend-shalom-orden-repetida-backend`. No commitear los archivos `generated_plugin*` modificados en la raíz ni `build_apk.ps1`.

---

## Archivos

| Archivo | Cambio |
|---|---|
| `pythonProject/backend/api/models.py` | `ShalomEnvioUpdate.permitir_repetida` |
| `pythonProject/backend/api/routes/ventas.py` | `_orden_shalom_en_otra_venta` + 409 en `guardar_envio_shalom` |
| `pythonProject/tests/test_shalom_envio.py` | tests orden repetida |
| `perfuteca_flutter/lib/core/utils/comprobante_shalom.dart` | `validarOrdenShalom`, `claveDelMes`, `claveSugerida`, `agenciaDeZona`, `TandaShalom` |
| `perfuteca_flutter/test/shalom_lote_test.dart` | tests de lo anterior |
| `perfuteca_flutter/lib/core/errors/app_exception.dart` | `OrdenShalomRepetidaException` |
| `perfuteca_flutter/lib/repositories/ventas_repository.dart` | `permitirRepetida` + traducir 409 |
| `perfuteca_flutter/lib/features/ventas/providers/shalom_provider.dart` | escáner multipágina, `ClaveShalomStore`, `permitirRepetida` en notifier |
| `perfuteca_flutter/test/clave_shalom_store_test.dart` | test del store |
| `perfuteca_flutter/lib/features/ventas/widgets/envio_shalom_sheet.dart` | ámbar, destinatario, clave sugerida, diálogo repetida, tanda |

---

### Task 1: Backend — orden repetida

**Files:**
- Modify: `pythonProject/backend/api/models.py` (clase `ShalomEnvioUpdate`, ~línea 277)
- Modify: `pythonProject/backend/api/routes/ventas.py` (`guardar_envio_shalom`, ~línea 527)
- Test: `pythonProject/tests/test_shalom_envio.py`

- [ ] **Step 1: Rama**

```powershell
cd pythonProject; git checkout main; git pull; git checkout -b feat/backend-shalom-orden-repetida
```

- [ ] **Step 2: Tests que fallan** — agregar al final de `tests/test_shalom_envio.py`:

```python
# ── Orden repetida en otra venta ──────────────────────────────────────────────

def _cache_con(filas):
    deps._cache_ventas.clear()
    repo_cache = MagicMock()
    repo_cache.fetch_sales.return_value = pd.DataFrame(filas)
    deps.get_ventas_cached(repo_cache)


_FILA_V9 = {"ID_Compra": "V9", "Comprador": "Ana Salazar", "Estado": "Entregado",
            "fila_sheet": 9, "Shalom_Orden": "100000001", "Shalom_Codigo": "K7PX",
            "Shalom_Clave": "0240"}
_FILA_V1 = {"ID_Compra": "V1", "Comprador": "Luz", "Estado": "Pendiente",
            "fila_sheet": 2, "Shalom_Orden": "", "Shalom_Codigo": "", "Shalom_Clave": ""}


def test_guardar_shalom_orden_repetida_en_otra_venta_409():
    _cache_con([_FILA_V9, _FILA_V1])
    repo = _repo_de("V1")
    with pytest.raises(HTTPException) as exc:
        ventas_route.guardar_envio_shalom("V1", _body(filas_sheet=[2]), repo=repo)
    assert exc.value.status_code == 409
    assert exc.value.detail == {
        "codigo": "orden_repetida", "id_venta": "V9", "comprador": "Ana Salazar",
    }
    repo.update_sales_multi_batch.assert_not_called()
    deps._cache_ventas.clear()


def test_guardar_shalom_misma_venta_no_es_repetida():
    _cache_con([{**_FILA_V9, "ID_Compra": "V1", "fila_sheet": 2}])
    repo = _repo_de("V1")
    ventas_route.guardar_envio_shalom("V1", _body(filas_sheet=[2]), repo=repo)
    repo.update_sales_multi_batch.assert_called_once()
    deps._cache_ventas.clear()


def test_guardar_shalom_permitir_repetida():
    _cache_con([_FILA_V9, _FILA_V1])
    repo = _repo_de("V1")
    ventas_route.guardar_envio_shalom(
        "V1", _body(filas_sheet=[2], permitir_repetida=True), repo=repo)
    repo.update_sales_multi_batch.assert_called_once()
    deps._cache_ventas.clear()
```

- [ ] **Step 3: Correr y ver fallar**

Run: `pytest tests/test_shalom_envio.py -k repetida -v` (desde `pythonProject/`, venv activo)
Expected: FAIL (`permitir_repetida` no existe / no se lanza 409).

- [ ] **Step 4: Modelo** — en `ShalomEnvioUpdate`, después de `filas_sheet`:

```python
    permitir_repetida: bool = Field(
        False, description="Guardar aunque el Nro. de orden ya esté en otra venta"
    )
```

- [ ] **Step 5: Ruta** — en `ventas.py`, antes de `guardar_envio_shalom`:

```python
def _orden_shalom_en_otra_venta(repo: SheetsRepository, orden: str, id_venta: str):
    """(id, comprador) de otra venta con ese Nro. de orden Shalom, o None.
    Usa el caché de ventas (se parchea en cada guardado). Si no se puede
    cargar, no bloquea el guardado."""
    try:
        df = get_ventas_cached(repo)
    except Exception as e:
        logger.warning("[orden repetida] no se pudo revisar: %s", e)
        return None
    if df.empty or "Shalom_Orden" not in df.columns:
        return None
    otras = df[
        (df["Shalom_Orden"].astype(str).str.strip() == orden)
        & (df["ID_Compra"].astype(str).str.strip() != id_venta)
    ]
    if otras.empty:
        return None
    fila = otras.iloc[0]
    return str(fila["ID_Compra"]).strip(), str(fila.get("Comprador", "") or "").strip()
```

Y en `guardar_envio_shalom`, justo después de `_filas_de_la_venta(...)`:

```python
    if not body.permitir_repetida:
        otra = _orden_shalom_en_otra_venta(repo, body.orden, id_venta)
        if otra:
            raise HTTPException(status_code=409, detail={
                "codigo": "orden_repetida", "id_venta": otra[0], "comprador": otra[1],
            })
```

Actualizar el docstring: "409 `orden_repetida` si el Nro. de orden ya está en otra venta (salvo `permitir_repetida`)."

- [ ] **Step 6: Correr todo**

Run: `pytest tests/test_shalom_envio.py -v` → todo PASS. Luego `pytest` → sin fallos nuevos.

- [ ] **Step 7: Commit (dentro de pythonProject)**

```powershell
git add backend/api/models.py backend/api/routes/ventas.py tests/test_shalom_envio.py
git commit -m "feat(backend): avisar Nro. de orden Shalom repetido en otra venta"
```

---

### Task 2: Flutter — lógica pura

**Files:**
- Modify: `perfuteca_flutter/lib/core/utils/comprobante_shalom.dart`
- Create: `perfuteca_flutter/test/shalom_lote_test.dart`

- [ ] **Step 1: Tests que fallan** — `test/shalom_lote_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/comprobante_shalom.dart';

void main() {
  group('validarOrdenShalom', () {
    test('vacío', () => expect(validarOrdenShalom(''), 'Falta el Nro. de orden'));
    test('8 dígitos', () =>
        expect(validarOrdenShalom('10739594'), 'El Nro. de orden son 9 números'));
    test('10 dígitos', () =>
        expect(validarOrdenShalom('1073959450'), 'El Nro. de orden son 9 números'));
    test('9 dígitos con espacios', () => expect(validarOrdenShalom(' 107395945 '), isNull));
  });

  group('claveDelMes', () {
    test('enero', () => expect(claveDelMes(1), '0102'));
    test('junio', () => expect(claveDelMes(6), '0612'));
    test('diciembre', () => expect(claveDelMes(12), '1224'));
  });

  group('claveSugerida', () {
    final hoy = DateTime(2026, 12, 14, 18, 30);
    test('sin dato → 0240', () => expect(claveSugerida(hoy: hoy), '0240'));
    test('hoy mismo → la de hoy', () => expect(
        claveSugerida(hoy: hoy, ultimaClave: '1224', ultimaFecha: DateTime(2026, 12, 14, 8)),
        '1224'));
    test('ayer 0240 → la del mes', () => expect(
        claveSugerida(hoy: hoy, ultimaClave: '0240', ultimaFecha: DateTime(2026, 12, 13, 23)),
        '1224'));
    test('ayer la del mes → 0240', () => expect(
        claveSugerida(hoy: hoy, ultimaClave: '1224', ultimaFecha: DateTime(2026, 12, 13)),
        '0240'));
    test('hace 2 días → 0240', () => expect(
        claveSugerida(hoy: hoy, ultimaClave: '0240', ultimaFecha: DateTime(2026, 12, 12)),
        '0240'));
    test('cambio de mes: 30-nov 0240 → 1-dic usa diciembre', () => expect(
        claveSugerida(
            hoy: DateTime(2026, 12, 1), ultimaClave: '0240', ultimaFecha: DateTime(2026, 11, 30)),
        '1224'));
    test('fecha futura (reloj cambiado) → 0240', () => expect(
        claveSugerida(hoy: hoy, ultimaClave: '1224', ultimaFecha: DateTime(2026, 12, 20)),
        '0240'));
  });

  group('agenciaDeZona', () {
    test('primera línea no vacía de la cabecera', () => expect(
        agenciaDeZona('\nCAÑETE - SAN VICENTE DE CANET\nTERRESTRE'),
        'CAÑETE - SAN VICENTE DE CANET'));
    test('sin cabecera quita "DESTINO:"', () =>
        expect(agenciaDeZona('DESTINO: JR. INVENTADO 9,\nSAN VICENTE'), 'JR. INVENTADO 9,'));
    test('vacía', () => expect(agenciaDeZona(''), ''));
    test('recorta a 40', () => expect(agenciaDeZona('A' * 60).length, 40));
  });

  group('TandaShalom', () {
    test('una sola foto no es tanda', () => expect(TandaShalom.desde(['a']), isNull));
    test('desde varias', () {
      final t = TandaShalom.desde(['a', 'b', 'c'])!;
      // Los Set no se comparan por contenido dentro de un record: por separado.
      expect((t.actual, t.numero, t.total), ('a', 1, 3));
      expect(t.guardadas, isEmpty);
    });
    test('siguiente acumula guardadas', () {
      final t = TandaShalom.desde(['a', 'b', 'c'])!
          .siguiente(guardada: 'V1')!
          .siguiente()!;
      expect((t.actual, t.numero, t.total), ('c', 3, 3));
      expect(t.guardadas, {'V1'});
    });
    test('última → null', () {
      final t = TandaShalom.desde(['a', 'b'])!.siguiente()!;
      expect(t.siguiente(guardada: 'V2'), isNull);
    });
  });
}
```

- [ ] **Step 2: Correr y ver fallar**

Run: `flutter test test/shalom_lote_test.dart` (desde `perfuteca_flutter/`)
Expected: FAIL de compilación (funciones no definidas).

- [ ] **Step 3: Implementar** — en `comprobante_shalom.dart`:

Agregar junto a los validadores del código (sección `// ── Código`), antes de ella:

```dart
// ── Nro. de orden ─────────────────────────────────────────────────────────────

/// Validador del campo Nro. de orden: null si es válido. Siempre 9 dígitos
/// ([_largoOrden]).
String? validarOrdenShalom(String? v) {
  final o = (v ?? '').trim();
  if (o.isEmpty) return 'Falta el Nro. de orden';
  if (!RegExp(r'^\d{9}$').hasMatch(o)) return 'El Nro. de orden son 9 números';
  return null;
}

/// Agencia leída del comprobante para mostrarla junto a la venta: primera
/// línea no vacía de [ComprobanteShalom.zonaDestino], sin "DESTINO:".
String agenciaDeZona(String zona) {
  for (final l in zona.split('\n')) {
    final t = _unirEspacios(l.replaceFirst(RegExp(r'^\s*DEST[I1L]N[O0]\s*[:;.]?\s*'), ''));
    if (t.isNotEmpty) return t.length > 40 ? t.substring(0, 40) : t;
  }
  return '';
}
```

Al final de la sección `// ── Clave`:

```dart
/// Clave fija que la usuaria alterna con la del mes.
const claveFijaShalom = '0240';

/// "Mes y su doble": diciembre → 1224, enero → 0102.
String claveDelMes(int mes) =>
    mes.toString().padLeft(2, '0') + (mes * 2).toString().padLeft(2, '0');

/// Clave a sugerir hoy. Shalom no deja repetir la clave dos días seguidos y
/// todos los paquetes del día llevan la misma: hoy repite la de hoy; ayer
/// 0240 → la del mes; ayer otra → 0240; sin dato o más atrás → 0240.
String claveSugerida({
  required DateTime hoy,
  String? ultimaClave,
  DateTime? ultimaFecha,
}) {
  if (ultimaClave == null || ultimaClave.isEmpty || ultimaFecha == null) {
    return claveFijaShalom;
  }
  // En UTC para que la diferencia sean días exactos.
  final d = DateTime.utc(hoy.year, hoy.month, hoy.day);
  final u = DateTime.utc(ultimaFecha.year, ultimaFecha.month, ultimaFecha.day);
  final dias = d.difference(u).inDays;
  if (dias == 0) return ultimaClave;
  if (dias == 1) {
    return ultimaClave == claveFijaShalom ? claveDelMes(hoy.month) : claveFijaShalom;
  }
  return claveFijaShalom;
}
```

Al final del archivo:

```dart
// ── Tanda de vouchers ─────────────────────────────────────────────────────────

/// Varios vouchers escaneados juntos: se guardan uno tras otro reabriendo
/// el sheet. [fotos] empieza por la actual. [guardadas]: idCompra ya
/// guardados en la tanda, que no se vuelven a sugerir.
class TandaShalom {
  const TandaShalom._(this.fotos, this.numero, this.total, this.guardadas);

  /// null si hay menos de 2 fotos (no es tanda).
  static TandaShalom? desde(List<String> fotos) =>
      fotos.length < 2 ? null : TandaShalom._(fotos, 1, fotos.length, const {});

  final List<String> fotos;
  final int numero;
  final int total;
  final Set<String> guardadas;

  String get actual => fotos.first;

  /// La tanda sin la foto actual (null si era la última). [guardada]: la
  /// venta que se guardó con ella, si se guardó.
  TandaShalom? siguiente({String? guardada}) => fotos.length < 2
      ? null
      : TandaShalom._(fotos.sublist(1), numero + 1, total,
          {...guardadas, if (guardada != null) guardada});
}
```

- [ ] **Step 4: Correr**

Run: `flutter test test/shalom_lote_test.dart test/comprobante_shalom_test.dart` → PASS.

- [ ] **Step 5: Commit (raíz)**

```powershell
git add perfuteca_flutter/lib/core/utils/comprobante_shalom.dart perfuteca_flutter/test/shalom_lote_test.dart
git commit -m "feat(flutter): reglas de clave, orden y tanda Shalom"
```

---

### Task 3: Flutter — orden repetida en repositorio y notifier

**Files:**
- Modify: `perfuteca_flutter/lib/core/errors/app_exception.dart`
- Modify: `perfuteca_flutter/lib/repositories/ventas_repository.dart:206-226`
- Modify: `perfuteca_flutter/lib/features/ventas/providers/shalom_provider.dart` (`EnvioShalomNotifier.guardar`)

- [ ] **Step 1: Excepción** — en `app_exception.dart`, después de `ServerException`:

```dart
/// El Nro. de orden Shalom ya está guardado en otra venta (409
/// `orden_repetida`). Se puede reintentar con permitirRepetida.
class OrdenShalomRepetidaException extends AppException {
  const OrdenShalomRepetidaException({required this.idVenta, required this.comprador})
      : super('Nro. de orden ya usado en otra venta');
  final String idVenta;
  final String comprador;
}
```

`AppException` es `sealed`: revisar con `flutter analyze` que ningún `switch` exhaustivo sobre `AppException` quede incompleto (grep `switch (e)` / `case NetworkException`); si hay alguno, agregar el caso con el mismo trato que `ServerException`.

- [ ] **Step 2: Repositorio** — reemplazar `guardarEnvioShalom`:

```dart
  Future<void> guardarEnvioShalom({
    required String idVenta,
    required List<int> filasSheet,
    required String orden,
    required String codigo,
    required String clave,
    bool permitirRepetida = false,
  }) async {
    try {
      await _dio.put<dynamic>(
        ApiConstants.ventaShalom(idVenta),
        data: {
          'filas_sheet': filasSheet,
          'orden': orden,
          'codigo': codigo,
          'clave': clave,
          'permitir_repetida': permitirRepetida,
        },
      );
    } on DioException catch (e) {
      final data = e.response?.data;
      final detail = data is Map ? data['detail'] : null;
      if (e.response?.statusCode == 409 &&
          detail is Map &&
          detail['codigo'] == 'orden_repetida') {
        throw OrdenShalomRepetidaException(
          idVenta: '${detail['id_venta'] ?? ''}',
          comprador: '${detail['comprador'] ?? ''}',
        );
      }
      throw mapDioError(e);
    }
  }
```

Importar `app_exception.dart` si el archivo no lo importa.

- [ ] **Step 3: Notifier** — en `EnvioShalomNotifier.guardar` agregar parámetro `bool permitirRepetida = false,` y pasarlo: `permitirRepetida: permitirRepetida,` en la llamada a `guardarEnvioShalom`.

- [ ] **Step 4: Verificar**

Run: `flutter analyze lib/core/errors lib/repositories lib/features/ventas/providers` → No issues.

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/core/errors/app_exception.dart perfuteca_flutter/lib/repositories/ventas_repository.dart perfuteca_flutter/lib/features/ventas/providers/shalom_provider.dart
git commit -m "feat(flutter): detectar Nro. de orden Shalom repetido"
```

---

### Task 4: Flutter — ClaveShalomStore

**Files:**
- Modify: `perfuteca_flutter/lib/features/ventas/providers/shalom_provider.dart`
- Create: `perfuteca_flutter/test/clave_shalom_store_test.dart`

- [ ] **Step 1: Test que falla**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/ventas/providers/shalom_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final store = ClaveShalomStore();

  test('sin dato sugiere 0240', () async {
    expect(await store.sugerida(hoy: DateTime(2026, 12, 14)), '0240');
  });

  test('recuerda la de ayer y alterna', () async {
    await store.recordar('0240', hoy: DateTime(2026, 12, 13, 20));
    expect(await store.sugerida(hoy: DateTime(2026, 12, 14, 9)), '1224');
  });

  test('mismo día repite', () async {
    await store.recordar('1224', hoy: DateTime(2026, 12, 14, 9));
    expect(await store.sugerida(hoy: DateTime(2026, 12, 14, 18)), '1224');
  });
}
```

- [ ] **Step 2: Ver fallar** — `flutter test test/clave_shalom_store_test.dart` → FAIL (no existe).

- [ ] **Step 3: Implementar** — en `shalom_provider.dart` (import `package:shared_preferences/shared_preferences.dart`), nueva sección antes de `// ── Guardar y enviar`:

```dart
// ── Clave del día ─────────────────────────────────────────────────────────────

/// Última clave usada y su día, en el celular, para sugerir la de hoy
/// ([claveSugerida]).
class ClaveShalomStore {
  static const _kClave = 'shalom_ultima_clave';
  static const _kFecha = 'shalom_ultima_clave_fecha';

  Future<String> sugerida({DateTime? hoy}) async {
    final p = await SharedPreferences.getInstance();
    final f = p.getString(_kFecha);
    return claveSugerida(
      hoy: hoy ?? DateTime.now(),
      ultimaClave: p.getString(_kClave),
      ultimaFecha: f == null ? null : DateTime.tryParse(f),
    );
  }

  Future<void> recordar(String clave, {DateTime? hoy}) async {
    final d = hoy ?? DateTime.now();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kClave, clave);
    await p.setString(_kFecha,
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
  }
}

final claveShalomStoreProvider = Provider<ClaveShalomStore>((ref) => ClaveShalomStore());
```

En `EnvioShalomNotifier.guardar`, tras el bloque que guarda en Sheets (fuera del `if (!sinCambios)`, siempre que no haya lanzado):

```dart
    try {
      await ref.read(claveShalomStoreProvider).recordar(clave);
    } catch (_) {
      // Solo sirve para sugerir: nunca debe impedir guardar.
    }
```

- [ ] **Step 4: Correr** — `flutter test test/clave_shalom_store_test.dart` → PASS.

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/features/ventas/providers/shalom_provider.dart perfuteca_flutter/test/clave_shalom_store_test.dart
git commit -m "feat(flutter): recordar la clave Shalom del día"
```

---

### Task 5: Sheet — orden en ámbar, 9 dígitos, destinatario leído

**Files:**
- Modify: `perfuteca_flutter/lib/features/ventas/widgets/envio_shalom_sheet.dart`

- [ ] **Step 1: Getter de orden dudosa** — en `_EnvioShalomSheetState`, junto a `_reemplazaOtro`:

```dart
  /// La orden no tiene 9 dígitos, o vino del OCR sin confirmarse (no
  /// apareció igual dos veces en el comprobante).
  bool get _ordenDudosa {
    final o = _nroOrden.text.trim();
    if (o.isEmpty) return false;
    if (o.length != 9) return true;
    final l = _leido;
    return l != null && l.orden == o && !l.ordenConfirmada;
  }
```

- [ ] **Step 2: Campo Nro. de orden** — reemplazar `decoration:` y `validator:` del `TextFormField` de `_nroOrden`:

```dart
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(9),
                ],
                decoration: InputDecoration(
                  labelText: 'Nro. de orden',
                  prefixIcon: const Icon(Icons.tag_rounded),
                  filled: _ordenDudosa,
                  fillColor: AppColors.warningSurface,
                  enabledBorder: _ordenDudosa
                      ? OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                          borderSide: const BorderSide(color: AppColors.warning, width: 1.5),
                        )
                      : null,
                  helperText: _ordenDudosa ? 'Revisa que coincida con el comprobante' : null,
                  helperStyle: const TextStyle(color: AppColors.warning),
                ),
                validator: validarOrdenShalom,
```

(Quitar el `inputFormatters` anterior de ese campo. Si el tema usa otro radio para los inputs, usar el mismo que `inputDecorationTheme` en `lib/theme/`.)

- [ ] **Step 3: Destinatario leído** — en `build`, justo después del `_SelectorVenta(...)` y antes de su `SizedBox`:

```dart
                if ((_leido?.destinatario ?? '').isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'En el comprobante: ${_leido!.destinatario}'
                    '${agenciaDeZona(_leido!.zonaDestino).isEmpty ? '' : ' · ${agenciaDeZona(_leido!.zonaDestino)}'}',
                    style: AppTextStyles.bodySmall,
                  ),
                ],
```

- [ ] **Step 4: Verificar** — `flutter analyze lib/features/ventas/widgets/envio_shalom_sheet.dart` → No issues; `flutter test` → PASS.

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/features/ventas/widgets/envio_shalom_sheet.dart
git commit -m "feat(flutter): orden dudosa en ámbar y destinatario leído en Shalom"
```

---

### Task 6: Sheet — clave sugerida y diálogo de orden repetida

**Files:**
- Modify: `perfuteca_flutter/lib/features/ventas/widgets/envio_shalom_sheet.dart`

- [ ] **Step 1: Prellenar clave** — en `initState`, después de `_elegida = widget.orden;`:

```dart
    if ((widget.orden?.shalomClave ?? '').trim().isEmpty) {
      ref.read(claveShalomStoreProvider).sugerida().then((c) {
        if (mounted && _clave.text.isEmpty) setState(() => _clave.text = c);
      });
    }
```

(El foco automático en `_leerFoto` ya solo ocurre si `_clave.text.isEmpty`: con la clave prellenada no salta el teclado.)

- [ ] **Step 2: Reintento con repetida** — en `_guardar`, cambiar la firma a `Future<void> _guardar({required bool enviar, bool permitirRepetida = false})`, pasar `permitirRepetida: permitirRepetida,` a `guardar(...)`, y en el `catch (e)` del guardado, antes de `_aviso(...)`:

```dart
      if (e is OrdenShalomRepetidaException) {
        final seguir = await _confirmarRepetida(nroOrden, e);
        if (seguir && mounted) {
          await _guardar(enviar: enviar, permitirRepetida: true);
        }
        return;
      }
```

(El `setState(() => _guardando = false)` ya se hace antes en ese `catch`; dejarlo antes de este bloque.)

- [ ] **Step 3: Diálogo** — nuevo método en el state:

```dart
  Future<bool> _confirmarRepetida(String nroOrden, OrdenShalomRepetidaException e) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nro. de orden repetido'),
        content: Text(
          'El Nro. $nroOrden ya está en la venta #${e.idVenta}'
          '${e.comprador.isEmpty ? '' : ' (${e.comprador})'}. ¿Guardar igual?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar igual')),
        ],
      ),
    );
    return r ?? false;
  }
```

- [ ] **Step 4: Verificar** — `flutter analyze` → No issues; `flutter test` → PASS.

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/features/ventas/widgets/envio_shalom_sheet.dart
git commit -m "feat(flutter): clave Shalom sugerida y aviso de orden repetida"
```

---

### Task 7: Escáner y galería multipágina

**Files:**
- Modify: `perfuteca_flutter/lib/features/ventas/providers/shalom_provider.dart:107-126`

- [ ] **Step 1: Escáner devuelve lista** — reemplazar `escanearDocumentoShalom`:

```dart
/// Máximo de vouchers en una tanda.
const maxVouchersTanda = 10;

/// Abre el escáner de documentos de Google (ML Kit, vía Google Play): detecta
/// los bordes del voucher, lo recorta, endereza y limpia. Rutas de los JPEG
/// (hasta [maxPaginas]); vacía si la usuaria cancela. Lanza si el escáner no
/// está disponible.
Future<List<String>> escanearDocumentoShalom({int maxPaginas = 1}) async {
  final escaner = DocumentScanner(
    options: DocumentScannerOptions(
      mode: ScannerMode.full, // con limpieza de sombras/manchas y filtros
      pageLimit: maxPaginas,
      isGalleryImport: true,
    ),
  );
  try {
    final r = await escaner.scanDocument();
    return r.images ?? const [];
  } on PlatformException catch (e) {
    if (e.message?.toLowerCase().contains('cancel') ?? false) return const [];
    rethrow;
  } finally {
    await escaner.close();
  }
}
```

- [ ] **Step 2: Verificar** — `flutter analyze lib/features/ventas` (fallará en el sheet hasta Task 8; seguir).

---

### Task 8: Sheet — tanda

**Files:**
- Modify: `perfuteca_flutter/lib/features/ventas/widgets/envio_shalom_sheet.dart`

- [ ] **Step 1: Resultado y parámetro** — reemplazar el typedef:

```dart
/// Lo que devuelve el sheet al cerrarse (null = cerrado sin guardar: termina
/// la tanda). [texto] null = se saltó el voucher. [entregar]: la venta a
/// marcar entregada. [siguiente]: lo que queda de la tanda.
typedef _ResultadoEnvio = ({
  String? texto,
  bool aviso,
  OrdenAgrupada? entregar,
  TandaShalom? siguiente,
});
```

`EnvioShalomSheet` gana `final TandaShalom? tanda;` (constructor `this.tanda`).

- [ ] **Step 2: `mostrarEnvioShalom` en cadena** — firma `Future<void> mostrarEnvioShalom(BuildContext context, {OrdenAgrupada? orden, TandaShalom? tanda})`; pasar `EnvioShalomSheet(orden: orden, tanda: tanda)` al builder. Tras `if (r == null) return;`:

```dart
  final texto = r.texto;
  if (texto != null) {
    final entregar = r.entregar;
    if (entregar != null) {
      cambiarEstadoConDeshacer(
        container: container,
        messenger: messenger,
        orden: entregar,
        nuevoEstado: 'Entregado',
        texto: '$texto · entregada',
      );
    } else {
      final escaneo = orden == null && r.siguiente == null;
      messenger.showSnackBar(SnackBar(
        content: Text(texto),
        backgroundColor: r.aviso ? AppColors.warning : null,
        duration: Duration(seconds: escaneo ? 8 : 4),
        persist: false,
        action: escaneo
            ? SnackBarAction(
                label: 'Escanear otro',
                onPressed: () {
                  if (context.mounted) mostrarEnvioShalom(context);
                },
              )
            : null,
      ));
    }
  }
  final siguiente = r.siguiente;
  if (siguiente != null && context.mounted) {
    await mostrarEnvioShalom(context, tanda: siguiente);
  }
```

(Elimina el `return;` que había tras `cambiarEstadoConDeshacer` y el bloque de snackbar anterior, que queda dentro del `else`.)

Nota: `context` puede ser el de una tarjeta que se desmonta al marcar entregada. En modo escaneo el sheet se abre desde el botón de la barra de Pendientes (`pendientes_screen.dart:163`), que no se desmonta: OK. Si `context.mounted` es false, la tanda termina (aceptable).

- [ ] **Step 3: Estado del sheet** — campo `TandaShalom? _tanda;`. En `initState`:

```dart
    _tanda = widget.tanda;
    final t = _tanda;
    if (t != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _leerFoto(t.actual));
    }
```

- [ ] **Step 4: Excluir ventas ya guardadas** — `_pendientesShalom`:

```dart
  List<OrdenAgrupada> _pendientesShalom(AsyncValue<OrdenesPorEnvio> v) {
    final todas = v.valueOrNull?.de(GrupoEnvio.shalom) ?? const <OrdenAgrupada>[];
    final fuera = _tanda?.guardadas ?? const <String>{};
    return fuera.isEmpty ? todas : todas.where((o) => !fuera.contains(o.idCompra)).toList();
  }
```

- [ ] **Step 5: Escanear / galería en tanda** — solo cuando `widget.orden == null && _tanda == null` se piden varias:

```dart
  bool get _admiteVarios => widget.orden == null && _tanda == null;

  Future<void> _escanearDocumento() async {
    final List<String> rutas;
    try {
      rutas = await escanearDocumentoShalom(
          maxPaginas: _admiteVarios ? maxVouchersTanda : 1);
    } catch (_) {
      _aviso('No se pudo abrir el escáner. Usa "Cámara" o "Galería".');
      return;
    }
    await _empezar(rutas);
  }

  /// Una foto: se lee aquí. Varias: empieza una tanda con la primera.
  Future<void> _empezar(List<String> rutas) async {
    if (rutas.isEmpty || !mounted) return;
    final t = TandaShalom.desde(rutas);
    if (t != null) setState(() => _tanda = t);
    await _leerFoto(rutas.first);
  }
```

En `_tomarFoto`, para galería con `_admiteVarios`:

```dart
  Future<void> _tomarFoto(ImageSource fuente) async {
    try {
      if (fuente == ImageSource.gallery && _admiteVarios) {
        final fotos = await ImagePicker().pickMultiImage(
            maxWidth: 2000, imageQuality: 85, limit: maxVouchersTanda);
        await _empezar([for (final f in fotos.take(maxVouchersTanda)) f.path]);
        return;
      }
      final foto = await ImagePicker().pickImage(
        source: fuente,
        maxWidth: 2000, // de sobra para leer el texto, sin fotos de 10 MB
        imageQuality: 85,
      );
      if (foto != null) await _leerFoto(foto.path);
    } catch (_) {
      _aviso('No se pudo abrir la ${fuente == ImageSource.camera ? 'cámara' : 'galería'}');
    }
  }
```

(Si `_leerFoto` lanzara dentro del try se mostraría "no se pudo abrir"; `_leerFoto` ya captura sus errores de OCR, así que no lanza.)

Ojo: dentro de una tanda, reemplazar la foto actual (otro escaneo/cámara/galería) cambia `_fotoNueva` pero no `_tanda.fotos`: correcto, la cola sigue igual.

- [ ] **Step 6: Pop con siguiente** — en `_guardar`, en los dos `navigator.pop` agregar `siguiente: _tanda?.siguiente(guardada: orden.idCompra),`. Mensaje de éxito: anteponer el número si hay tanda:

```dart
    final prefijo = _tanda == null ? '' : '${_tanda!.numero}/${_tanda!.total} · ';
```

y usar `'$prefijo…'` en ambos textos.

- [ ] **Step 7: Título y botón Saltar** — título:

```dart
              Text(
                _tanda == null
                    ? 'Comprobante Shalom'
                    : 'Comprobante Shalom · ${_tanda!.numero} de ${_tanda!.total}',
                style: AppTextStyles.heading2,
              ),
```

Después del `TextButton('Solo guardar')`:

```dart
              if (_tanda != null)
                TextButton(
                  onPressed: ocupado
                      ? null
                      : () => Navigator.of(context).pop<_ResultadoEnvio>((
                            texto: null,
                            aviso: false,
                            entregar: null,
                            siguiente: _tanda!.siguiente(),
                          )),
                  child: Text(_tanda!.numero < _tanda!.total
                      ? 'Saltar este voucher'
                      : 'Saltar y terminar'),
                ),
```

- [ ] **Step 8: Verificar**

Run: `flutter analyze` → No issues. `flutter test` → PASS (todos).

- [ ] **Step 9: Commit**

```powershell
git add perfuteca_flutter/lib/features/ventas/providers/shalom_provider.dart perfuteca_flutter/lib/features/ventas/widgets/envio_shalom_sheet.dart
git commit -m "feat(flutter): escanear varios vouchers Shalom en una tanda"
```

---

### Task 9: Verificación final y push

- [ ] **Step 1:** `pytest` en `pythonProject/` → todo PASS. `flutter analyze` y `flutter test` en `perfuteca_flutter/` → PASS.
- [ ] **Step 2: Prueba manual en el celular** (APK de la rama): escanear 3 vouchers → "1 de 3" con clave prellenada; guardar y enviar → se abre "2 de 3" sin la venta anterior en la lista; Saltar → "3 de 3"; guardar con un Nro. ya usado → diálogo "Guardar igual". Orden con 8 dígitos → ámbar + error al guardar.
- [ ] **Step 3: Push** — backend primero: `git -C pythonProject push -u origin feat/backend-shalom-orden-repetida:feat/backend-shalom-orden-repetida-backend`, PR a `main`. Luego raíz: `git push -u origin feat/flutter-shalom-lote`, PR a `master`.
- [ ] **Step 4: Avisar a la usuaria:** backend → Render al hacer merge (sin APK); Flutter → merge del PR a `master` y recompilar APK.
