# Agradecimiento post-entrega — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Al marcar una venta como entregada, aparece en una nueva pestaña "Agradecer" desde donde se envía por WhatsApp Business un mensaje de agradecimiento prediseñado (singular/plural según cantidad de decants).

**Architecture:** Nueva columna `Agradecido` (col N) en la hoja `Ventas_Pendientes`. El backend la pone en `Pendiente` en la misma escritura batch que marca `Estado=Entregado`; dos endpoints nuevos listan (`GET /ventas/por-agradecer`) y actualizan (`PUT /ventas/{id}/agradecimiento`). Flutter agrega una 4ª pestaña con tarjetas que abren WhatsApp y marcan `Enviado` de forma optimista con "Deshacer". `Estado` nunca cambia → estadísticas intactas.

**Tech Stack:** FastAPI + gspread + pytest (backend) · Flutter + Riverpod + freezed + dio (app).

**Spec:** [docs/superpowers/specs/2026-12-11-agradecimiento-post-entrega-design.md](../specs/2026-12-11-agradecimiento-post-entrega-design.md)

**Branch:** `feature/agradecimiento-entrega` (ya creada).

---

## File map

| Archivo | Cambio |
|---|---|
| `pythonProject/backend/core/config.py` | `"Agradecido"` en `COLUMNAS_VENTAS`, `COL_AGRADECIDO_NUM` |
| `pythonProject/backend/repositories/sheets_repository.py` | fila nueva escribe `""` en col 14 |
| `pythonProject/backend/api/models.py` | `VentaResponse.agradecido`, `AgradecimientoUpdate` |
| `pythonProject/backend/api/routes/ventas.py` | Entregado → Agradecido=Pendiente; `GET /por-agradecer`; `PUT /{id}/agradecimiento` |
| `pythonProject/tests/test_agradecimiento.py` | **nuevo** — tests backend |
| `perfuteca_flutter/lib/core/utils/mensaje_agradecimiento.dart` | **nuevo** — función pura del mensaje |
| `perfuteca_flutter/test/mensaje_agradecimiento_test.dart` | **nuevo** |
| `perfuteca_flutter/lib/models/venta.dart` (+ `.freezed/.g` regenerados) | campo `agradecido` |
| `perfuteca_flutter/lib/models/orden_agrupada.dart` | getter `alias` |
| `perfuteca_flutter/lib/core/constants/api_constants.dart` | 2 rutas nuevas |
| `perfuteca_flutter/lib/repositories/ventas_repository.dart` | `getPorAgradecer`, `marcarAgradecimiento` |
| `perfuteca_flutter/lib/features/ventas/providers/ventas_provider.dart` | `porAgradecerProvider`, `agradecimientoRemovidosProvider`, `agradecimientoProvider`; invalidación tras entregar |
| `perfuteca_flutter/lib/features/ventas/screens/agradecer_screen.dart` | **nuevo** — pantalla + tarjeta |
| `perfuteca_flutter/lib/features/ventas/screens/ventas_screen.dart` | 4ª pestaña + badge + refresh |
| `pythonProject/CLAUDE.md`, `perfuteca_flutter/CLAUDE.md` | documentar columna/endpoints/pantalla |

Comandos backend se corren desde `pythonProject/` con el venv: `.venv_n/Scripts/python -m pytest ...`.
Comandos Flutter desde `perfuteca_flutter/`.

---

### Task 1: Backend — columna `Agradecido` en config y en filas nuevas

**Files:**
- Modify: `pythonProject/backend/core/config.py:64-72`
- Modify: `pythonProject/backend/repositories/sheets_repository.py:590-607`
- Test: `pythonProject/tests/test_agradecimiento.py` (crear)

- [ ] **Step 1: Write the failing test**

Crear `pythonProject/tests/test_agradecimiento.py`:

```python
"""Tests del flujo de agradecimiento post-entrega (columna Agradecido)."""
from unittest.mock import MagicMock, patch

import pandas as pd
import pytest
from fastapi import HTTPException

from backend.core.config import COLUMNAS_VENTAS, COL_AGRADECIDO_NUM, COL_ESTADO_NUM
from backend.repositories.sheets_repository import SheetsRepository


def _repo_fake():
    repo = SheetsRepository.__new__(SheetsRepository)
    repo._worksheets = {}
    repo._client = None
    repo._spreadsheet = None
    repo._credentials_info = {}
    return repo


def test_columna_agradecido_es_la_14_despues_de_alias():
    assert COLUMNAS_VENTAS[-1] == "Agradecido"
    assert COLUMNAS_VENTAS[-2] == "alias"
    assert COL_AGRADECIDO_NUM == 14


def test_register_complete_sale_escribe_agradecido_vacio():
    repo = _repo_fake()
    ws = MagicMock()
    ws.col_values.return_value = ["ID_Compra"]

    cesta = [{"id_perfume": "P001", "ml": 5, "precio": 25.0, "metodo": "Yape"}]
    cliente = {
        "fecha": "2026-12-11", "comprador": "ana", "celular": "987654321",
        "direccion": "av test 123", "distrito": "surco", "tipo_envio": "Shalom",
    }

    with patch.object(repo, "_get_worksheet", return_value=ws), \
         patch.object(repo, "_ejecutar_con_reintento", side_effect=lambda fn, ctx: fn()), \
         patch.object(repo, "fetch_catalog", return_value=MagicMock(empty=True)):
        try:
            repo.register_complete_sale(cesta, cliente, merma_pct=0.04)
        except Exception:
            pass  # update_stock_batch falla con catálogo mockeado — irrelevante acá

    filas = ws.append_rows.call_args[0][0]
    assert len(filas[0]) == len(COLUMNAS_VENTAS)
    assert filas[0][13] == ""
```

- [ ] **Step 2: Run test to verify it fails**

Run: `.venv_n/Scripts/python -m pytest tests/test_agradecimiento.py -v`
Expected: FAIL — `ImportError: cannot import name 'COL_AGRADECIDO_NUM'`

- [ ] **Step 3: Implement**

En `backend/core/config.py`, reemplazar el bloque `COLUMNAS_VENTAS` + `COL_ESTADO_NUM` por:

```python
COLUMNAS_VENTAS: list[str] = [
    "ID_Compra", "Fecha", "Comprador", "Celular",
    "ID_Perfume", "Ml_Vendido", "Precio_Cobrado",
    "Metodo_Pago", "Tipo_Envio", "Direccion", "Distrito", "Estado",
    "alias", "Agradecido",
]

# Posición 1-indexed de la columna "Estado" en COLUMNAS_VENTAS (para batch_update)
COL_ESTADO_NUM: int = COLUMNAS_VENTAS.index("Estado") + 1

# Posición 1-indexed de "Agradecido" (col N): "" | Pendiente | Enviado | Omitido.
# Se pone en "Pendiente" al marcar Entregado; Estado nunca cambia por esto.
COL_AGRADECIDO_NUM: int = COLUMNAS_VENTAS.index("Agradecido") + 1
```

En `backend/repositories/sheets_repository.py`, dentro de `register_complete_sale`, la lista de cada fila termina hoy en `cliente.get("alias") or "",`. Agregar una línea después:

```python
                "Pendiente",
                cliente.get("alias") or "",
                "",  # Agradecido — se llena al marcar Entregado
            ]
```

- [ ] **Step 4: Run tests**

Run: `.venv_n/Scripts/python -m pytest tests/test_agradecimiento.py tests/test_alias_repository.py tests/test_perf_fixes.py -v`
Expected: PASS todos.

- [ ] **Step 5: Commit**

```bash
git add pythonProject/backend/core/config.py pythonProject/backend/repositories/sheets_repository.py pythonProject/tests/test_agradecimiento.py
git commit -m "feat(backend): columna Agradecido en Ventas_Pendientes"
```

---

### Task 2: Backend — marcar Entregado pone Agradecido=Pendiente

**Files:**
- Modify: `pythonProject/backend/api/routes/ventas.py:48` (import) y `:329-340` (rama no-Anulado)
- Test: `pythonProject/tests/test_agradecimiento.py`

- [ ] **Step 1: Write the failing tests**

Agregar al final de `tests/test_agradecimiento.py`:

```python
from backend.api.models import EstadoVentaUpdate
from backend.api.routes import ventas as ventas_route


def _sin_caches():
    return (
        patch.object(ventas_route, "invalidar_cache_ventas"),
        patch.object(ventas_route, "invalidar_cache_catalogo"),
        patch.object(ventas_route._estadisticas_mod, "_invalidar_cache_stats"),
        patch.object(ventas_route._estadisticas_mod, "_invalidar_cache_clientes"),
    )


def test_entregado_escribe_estado_y_agradecido_pendiente():
    repo = MagicMock()
    body = EstadoVentaUpdate(nuevo_estado="Entregado", filas_sheet=[10, 11])
    a, b, c, d = _sin_caches()
    with a, b, c, d:
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)

    cambios = repo.update_sales_multi_batch.call_args[0][0]
    assert cambios == [
        (10, {COL_ESTADO_NUM: "Entregado", COL_AGRADECIDO_NUM: "Pendiente"}),
        (11, {COL_ESTADO_NUM: "Entregado", COL_AGRADECIDO_NUM: "Pendiente"}),
    ]


def test_anulado_no_toca_agradecido():
    repo = MagicMock()
    repo.get_sale_rows_batch.return_value = {
        10: {"ID_Perfume": "P001", "Ml_Vendido": "100", "Estado": "Pendiente"},
    }
    body = EstadoVentaUpdate(nuevo_estado="Anulado", filas_sheet=[10])
    a, b, c, d = _sin_caches()
    with a, b, c, d:
        ventas_route.actualizar_estado_venta("V001", body, repo=repo)

    cambios = repo.update_sales_multi_batch.call_args[0][0]
    assert cambios == [(10, {COL_ESTADO_NUM: "Anulado"})]
```

- [ ] **Step 2: Run to verify failure**

Run: `.venv_n/Scripts/python -m pytest tests/test_agradecimiento.py -v -k "entregado or anulado"`
Expected: `test_entregado_escribe_estado_y_agradecido_pendiente` FAIL (falta la clave `COL_AGRADECIDO_NUM`); `test_anulado_no_toca_agradecido` PASS.

- [ ] **Step 3: Implement**

En `backend/api/routes/ventas.py` cambiar el import:

```python
from backend.core.config import COL_AGRADECIDO_NUM, COL_ESTADO_NUM, COL_ESTADO_COT, es_decant
```

Reemplazar la rama `else:` de `actualizar_estado_venta` (la que hoy hace `repo.update_sales_multi_batch([(fila, {COL_ESTADO_NUM: body.nuevo_estado}) ...])`) por:

```python
    else:
        cambios: dict[int, str] = {COL_ESTADO_NUM: body.nuevo_estado}
        if body.nuevo_estado == "Entregado":
            # Entra a la cola de "Agradecer" en la misma escritura batch —
            # sin round-trip extra a Sheets. Estado sigue "Entregado", así que
            # estadísticas/ingresos no cambian.
            cambios[COL_AGRADECIDO_NUM] = "Pendiente"
        try:
            repo.update_sales_multi_batch([
                (fila, dict(cambios)) for fila in body.filas_sheet
            ])
        except Exception as e:
            raise HTTPException(status_code=500, detail=f"Error al actualizar estado: {e}")

        invalidar_cache_ventas()
        _estadisticas_mod._invalidar_cache_stats()
        _estadisticas_mod._invalidar_cache_clientes()
```

- [ ] **Step 4: Run tests**

Run: `.venv_n/Scripts/python -m pytest tests/test_agradecimiento.py tests/test_stock_excluye_completos.py -v`
Expected: PASS todos.

- [ ] **Step 5: Commit**

```bash
git add pythonProject/backend/api/routes/ventas.py pythonProject/tests/test_agradecimiento.py
git commit -m "feat(backend): marcar entregado encola agradecimiento"
```

---

### Task 3: Backend — `GET /ventas/por-agradecer`

**Files:**
- Modify: `pythonProject/backend/api/models.py:95` (`VentaResponse`)
- Modify: `pythonProject/backend/api/routes/ventas.py` (nueva ruta después de `listar_pendientes`)
- Test: `pythonProject/tests/test_agradecimiento.py`

- [ ] **Step 1: Write the failing tests**

Agregar a `tests/test_agradecimiento.py`:

```python
def _df_ventas():
    base = {"Comprador": "Ana", "Celular": "987654321", "ID_Perfume": "P1"}
    return pd.DataFrame([
        {**base, "ID_Compra": "V001", "Estado": "Entregado", "Agradecido": "Pendiente", "fila_sheet": 2},
        {**base, "ID_Compra": "V001", "Estado": "Entregado", "Agradecido": "Pendiente", "fila_sheet": 3},
        {**base, "ID_Compra": "V002", "Estado": "Entregado", "Agradecido": "", "fila_sheet": 4},
        {**base, "ID_Compra": "V003", "Estado": "Entregado", "Agradecido": "Enviado", "fila_sheet": 5},
        {**base, "ID_Compra": "V004", "Estado": "Entregado", "Agradecido": "Omitido", "fila_sheet": 6},
        {**base, "ID_Compra": "V005", "Estado": "Pendiente", "Agradecido": "", "fila_sheet": 7},
    ])


def test_por_agradecer_solo_entregados_con_agradecido_pendiente(monkeypatch):
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: _df_ventas())
    r = ventas_route.listar_por_agradecer(repo=None)
    assert [v["fila_sheet"] for v in r] == [2, 3]
    assert all(v["agradecido"] == "Pendiente" for v in r)


def test_por_agradecer_sin_columna_devuelve_vacio(monkeypatch):
    df = _df_ventas().drop(columns=["Agradecido"])
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: df)
    assert ventas_route.listar_por_agradecer(repo=None) == []


def test_por_agradecer_df_vacio(monkeypatch):
    monkeypatch.setattr(ventas_route, "get_ventas_cached", lambda repo: pd.DataFrame())
    assert ventas_route.listar_por_agradecer(repo=None) == []


def test_venta_response_acepta_agradecido():
    from backend.api.models import VentaResponse
    v = VentaResponse(
        id_compra="V001", comprador="Ana", celular="987654321",
        id_perfume="P1", agradecido="Pendiente",
    )
    assert v.agradecido == "Pendiente"
```

- [ ] **Step 2: Run to verify failure**

Run: `.venv_n/Scripts/python -m pytest tests/test_agradecimiento.py -v -k "por_agradecer or acepta_agradecido"`
Expected: FAIL — `AttributeError: module ... has no attribute 'listar_por_agradecer'`.

- [ ] **Step 3: Implement**

En `backend/api/models.py`, en `VentaResponse`, después de `alias: Optional[str] = None` agregar:

```python
    agradecido: Optional[str] = None
```

En `backend/api/routes/ventas.py`, justo después de la función `listar_pendientes` (antes de `@router.get("/cliente/{celular}"...)`):

```python
@router.get(
    "/por-agradecer",
    response_model=list[VentaResponse],
    summary="Ventas entregadas pendientes de agradecimiento",
)
def listar_por_agradecer(repo: SheetsRepository = Depends(get_repo)):
    """
    Ventas con Estado='Entregado' y Agradecido='Pendiente'.
    Para Flutter: pestaña "Agradecer". Ventas históricas tienen Agradecido
    vacío y nunca aparecen. Sin la columna en la hoja → [].
    """
    try:
        df = get_ventas_cached(repo)
    except Exception as e:
        raise HTTPException(status_code=503, detail=f"Error al cargar ventas: {e}")

    if df.empty or "Estado" not in df.columns or "Agradecido" not in df.columns:
        return []

    mask = (df["Estado"] == "Entregado") & (
        df["Agradecido"].astype(str).str.strip() == "Pendiente"
    )
    return df_to_json_list(df[mask], snake=True)
```

- [ ] **Step 4: Run tests**

Run: `.venv_n/Scripts/python -m pytest tests/test_agradecimiento.py -v`
Expected: PASS todos.

- [ ] **Step 5: Commit**

```bash
git add pythonProject/backend/api/models.py pythonProject/backend/api/routes/ventas.py pythonProject/tests/test_agradecimiento.py
git commit -m "feat(backend): GET /ventas/por-agradecer"
```

---

### Task 4: Backend — `PUT /ventas/{id}/agradecimiento`

**Files:**
- Modify: `pythonProject/backend/api/models.py` (después de `EstadoVentaUpdate`)
- Modify: `pythonProject/backend/api/routes/ventas.py` (import modelo + ruta al final)
- Test: `pythonProject/tests/test_agradecimiento.py`

- [ ] **Step 1: Write the failing tests**

Agregar a `tests/test_agradecimiento.py`:

```python
from backend.api.models import AgradecimientoUpdate


@pytest.mark.parametrize("valor", ["Enviado", "Omitido", "Pendiente"])
def test_agradecimiento_escribe_valor_en_todas_las_filas(valor):
    repo = MagicMock()
    body = AgradecimientoUpdate(valor=valor, filas_sheet=[10, 11])
    with patch.object(ventas_route, "invalidar_cache_ventas") as inval:
        r = ventas_route.actualizar_agradecimiento("V001", body, repo=repo)

    assert repo.update_sales_multi_batch.call_args[0][0] == [
        (10, {COL_AGRADECIDO_NUM: valor}),
        (11, {COL_AGRADECIDO_NUM: valor}),
    ]
    inval.assert_called_once()
    assert r == {"id_venta": "V001", "agradecido": valor}


def test_agradecimiento_valor_invalido_422():
    repo = MagicMock()
    body = AgradecimientoUpdate(valor="Quizas", filas_sheet=[10])
    with pytest.raises(HTTPException) as exc:
        ventas_route.actualizar_agradecimiento("V001", body, repo=repo)
    assert exc.value.status_code == 422
    repo.update_sales_multi_batch.assert_not_called()


def test_agradecimiento_error_sheets_500():
    repo = MagicMock()
    repo.update_sales_multi_batch.side_effect = RuntimeError("sheets caido")
    body = AgradecimientoUpdate(valor="Enviado", filas_sheet=[10])
    with pytest.raises(HTTPException) as exc:
        ventas_route.actualizar_agradecimiento("V001", body, repo=repo)
    assert exc.value.status_code == 500
```

- [ ] **Step 2: Run to verify failure**

Run: `.venv_n/Scripts/python -m pytest tests/test_agradecimiento.py -v`
Expected: FAIL — `ImportError: cannot import name 'AgradecimientoUpdate'`.

- [ ] **Step 3: Implement**

En `backend/api/models.py`, después de la clase `EstadoVentaUpdate`:

```python
class AgradecimientoUpdate(BaseModel):
    """Body para PUT /ventas/{id}/agradecimiento."""
    valor: str = Field(..., description="Enviado | Omitido | Pendiente (deshacer)")
    filas_sheet: list[int] = Field(
        ..., min_length=1, description="Filas fila_sheet de todos los items de la orden"
    )
```

En `backend/api/routes/ventas.py`:

1. Agregar `AgradecimientoUpdate,` al import de `backend.api.models`.
2. Debajo de `_ESTADOS_VALIDOS`:

```python
_AGRADECIMIENTO_VALIDOS = {"Pendiente", "Enviado", "Omitido"}
```

3. Al final del archivo:

```python
@router.put(
    "/{id_venta}/agradecimiento",
    summary="Marcar agradecimiento de una venta entregada",
)
def actualizar_agradecimiento(
    id_venta: str,
    body: AgradecimientoUpdate,
    repo: SheetsRepository = Depends(get_repo),
):
    """
    Escribe Agradecido (Enviado / Omitido / Pendiente para deshacer) en todas
    las filas de la orden, en 1 escritura batch. No toca Estado ni stock, así
    que no invalida stats/clientes — solo el cache de ventas.
    """
    if body.valor not in _AGRADECIMIENTO_VALIDOS:
        raise HTTPException(
            status_code=422,
            detail=f"Valor invalido. Validos: {sorted(_AGRADECIMIENTO_VALIDOS)}",
        )
    try:
        repo.update_sales_multi_batch([
            (fila, {COL_AGRADECIDO_NUM: body.valor}) for fila in body.filas_sheet
        ])
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Error al actualizar agradecimiento: {e}")

    invalidar_cache_ventas()
    return {"id_venta": id_venta, "agradecido": body.valor}
```

- [ ] **Step 4: Run full backend suite**

Run: `.venv_n/Scripts/python -m pytest -q`
Expected: todos PASS.

- [ ] **Step 5: Commit**

```bash
git add pythonProject/backend/api/models.py pythonProject/backend/api/routes/ventas.py pythonProject/tests/test_agradecimiento.py
git commit -m "feat(backend): PUT /ventas/{id}/agradecimiento"
```

---

### Task 5: Flutter — función pura del mensaje

**Files:**
- Create: `perfuteca_flutter/lib/core/utils/mensaje_agradecimiento.dart`
- Test: `perfuteca_flutter/test/mensaje_agradecimiento_test.dart`

- [ ] **Step 1: Write the failing test**

Crear `perfuteca_flutter/test/mensaje_agradecimiento_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/core/utils/mensaje_agradecimiento.dart';

void main() {
  group('mensajeAgradecimiento', () {
    test('1 decant usa singular', () {
      final m = mensajeAgradecimiento(comprador: 'Ana', cantidad: 1);
      expect(m, startsWith('¡Hola Ana! 🌸'));
      expect(m, contains('tu decant te acompañe'));
      expect(m, contains('te haga sentir especial cada vez que lo uses'));
      expect(m, contains('qué te pareció,'));
      expect(m, isNot(contains('decants')));
    });

    test('2+ decants usa plural con cantidad', () {
      final m = mensajeAgradecimiento(comprador: 'Ana', cantidad: 3);
      expect(m, contains('tus 3 decants te acompañen'));
      expect(m, contains('te hagan sentir especial cada vez que los uses'));
      expect(m, contains('qué te parecieron,'));
    });

    test('usa solo el primer nombre', () {
      final m = mensajeAgradecimiento(comprador: '  María José López ', cantidad: 1);
      expect(m, startsWith('¡Hola María! 🌸'));
    });

    test('sin nombre saluda genérico', () {
      expect(mensajeAgradecimiento(comprador: null, cantidad: 1),
          startsWith('¡Hola! 🌸'));
      expect(mensajeAgradecimiento(comprador: '   ', cantidad: 2),
          startsWith('¡Hola! 🌸'));
    });

    test('incluye agradecimiento por la confianza y cierre', () {
      final m = mensajeAgradecimiento(comprador: 'Ana', cantidad: 1);
      expect(m, contains('Muchísimas gracias por tu confianza'));
      expect(m, contains('familia Perfuteca'));
      expect(m, endsWith('¡Un abrazo grande!'));
    });
  });
}
```

- [ ] **Step 2: Run to verify failure**

Run: `flutter test test/mensaje_agradecimiento_test.dart`
Expected: FAIL — archivo `mensaje_agradecimiento.dart` no existe.

- [ ] **Step 3: Implement**

Crear `perfuteca_flutter/lib/core/utils/mensaje_agradecimiento.dart`:

```dart
/// Mensaje de agradecimiento post-entrega para WhatsApp.
///
/// [cantidad] = ítems de la orden. 1 → singular ("tu decant"),
/// 2+ → plural ("tus N decants"). Usa solo el primer nombre de
/// [comprador]; si está vacío, saludo genérico.
String mensajeAgradecimiento({
  required String? comprador,
  required int cantidad,
}) {
  final partes = (comprador ?? '').trim().split(RegExp(r'\s+'));
  final nombre = partes.first;
  final saludo = nombre.isEmpty ? '¡Hola! 🌸' : '¡Hola $nombre! 🌸';

  final plural = cantidad > 1;
  final deseo = plural
      ? 'Esperamos que tus $cantidad decants te acompañen en tus mejores '
          'momentos y te hagan sentir especial cada vez que los uses ✨'
      : 'Esperamos que tu decant te acompañe en tus mejores momentos y '
          'te haga sentir especial cada vez que lo uses ✨';
  final parecio = plural ? 'parecieron' : 'pareció';

  return '$saludo\n\n'
      'Muchísimas gracias por tu confianza y por elegirnos. $deseo\n\n'
      'Para nosotros es un gusto enorme que formes parte de la familia '
      'Perfuteca. Si tienes cualquier duda o quieres contarnos qué te '
      '$parecio, aquí estamos siempre para ti 💛\n\n'
      '¡Un abrazo grande!';
}
```

- [ ] **Step 4: Run tests**

Run: `flutter test test/mensaje_agradecimiento_test.dart`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit**

```bash
git add perfuteca_flutter/lib/core/utils/mensaje_agradecimiento.dart perfuteca_flutter/test/mensaje_agradecimiento_test.dart
git commit -m "feat(flutter): mensaje de agradecimiento singular/plural"
```

---

### Task 6: Flutter — modelo, repositorio y providers

**Files:**
- Modify: `perfuteca_flutter/lib/models/venta.dart:38` (+ regenerar `venta.freezed.dart`, `venta.g.dart`)
- Modify: `perfuteca_flutter/lib/models/orden_agrupada.dart:42`
- Modify: `perfuteca_flutter/lib/core/constants/api_constants.dart`
- Modify: `perfuteca_flutter/lib/repositories/ventas_repository.dart`
- Modify: `perfuteca_flutter/lib/features/ventas/providers/ventas_provider.dart`

- [ ] **Step 1: Modelo**

En `lib/models/venta.dart`, dentro de `VentaResponse`, después de la línea de `alias`:

```dart
    @JsonKey(                        fromJson: _toStrNullable)                 String? agradecido,
```

En `lib/models/orden_agrupada.dart`, después de `String? get estado => items.first.estado;`:

```dart
  String? get alias => items.first.alias;
```

Run: `dart run build_runner build --delete-conflicting-outputs`
Expected: termina con `Succeeded`; `venta.freezed.dart` y `venta.g.dart` contienen `agradecido`.

- [ ] **Step 2: Constantes API**

En `lib/core/constants/api_constants.dart`, después de `ventasPendientes`:

```dart
  static const String ventasPorAgradecer   = '/api/v1/ventas/por-agradecer';
```

y después de `ventaEstado(...)`:

```dart
  static String ventaAgradecimiento(String idVenta) =>
      '/api/v1/ventas/${Uri.encodeComponent(idVenta)}/agradecimiento';
```

- [ ] **Step 3: Repositorio**

En `lib/repositories/ventas_repository.dart`, después de `getPendientes()`:

```dart
  // Por agradecer: siempre frescos — sin caché (igual que pendientes)
  Future<List<VentaResponse>> getPorAgradecer() async {
    try {
      final res = await _dio.get<List<dynamic>>(
        ApiConstants.ventasPorAgradecer,
        options: _cache.noCache,
      );
      return res.data!
          .map((e) => VentaResponse.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw mapDioError(e);
    } catch (_) {
      throw const ParseException();
    }
  }
```

y al final de la clase, después de `actualizarEstadoOrden`:

```dart
  /// valor: 'Enviado' | 'Omitido' | 'Pendiente' (deshacer).
  Future<void> marcarAgradecimiento({
    required String idVenta,
    required String valor,
    required List<int> filasSheet,
  }) async {
    try {
      await _dio.put<dynamic>(
        ApiConstants.ventaAgradecimiento(idVenta),
        data: {'valor': valor, 'filas_sheet': filasSheet},
      );
    } on DioException catch (e) {
      throw mapDioError(e);
    }
  }
```

- [ ] **Step 4: Providers**

En `lib/features/ventas/providers/ventas_provider.dart`, después de `pendientesProvider`:

```dart
// ── Ventas por agradecer ──────────────────────────────────────────────────────

final porAgradecerProvider = FutureProvider<List<VentaResponse>>((ref) {
  return ref.watch(ventasRepositoryProvider).getPorAgradecer();
});

/// IDs de órdenes ocultadas optimistamente en "Agradecer" (enviadas/omitidas)
/// antes de que el API confirme. Público porque también lo lee el badge de
/// la pestaña en ventas_screen.
final agradecimientoRemovidosProvider =
    StateProvider<Set<String>>((ref) => const {});

class AgradecimientoNotifier extends Notifier<void> {
  @override
  void build() {}

  /// Retorna true si el API confirmó. No invalida porAgradecerProvider: la
  /// tarjeta ya se ocultó vía agradecimientoRemovidosProvider, refetchear
  /// solo agregaría un parpadeo.
  Future<bool> marcar({
    required String idVenta,
    required String valor,
    required List<int> filasSheet,
  }) async {
    try {
      await ref.read(ventasRepositoryProvider).marcarAgradecimiento(
            idVenta: idVenta,
            valor: valor,
            filasSheet: filasSheet,
          );
      return true;
    } catch (_) {
      return false;
    }
  }
}

final agradecimientoProvider =
    NotifierProvider<AgradecimientoNotifier, void>(AgradecimientoNotifier.new);
```

En `EstadoVentaNotifier.actualizar`, junto a `ref.invalidate(pendientesProvider);` agregar:

```dart
      ref.invalidate(porAgradecerProvider);
```

- [ ] **Step 5: Analyze + tests**

Run: `flutter analyze lib/models lib/repositories lib/core lib/features/ventas/providers`
Expected: `No issues found!`
Run: `flutter test`
Expected: todos PASS.

- [ ] **Step 6: Commit**

```bash
git add perfuteca_flutter/lib/models perfuteca_flutter/lib/core/constants/api_constants.dart perfuteca_flutter/lib/repositories/ventas_repository.dart perfuteca_flutter/lib/features/ventas/providers/ventas_provider.dart
git commit -m "feat(flutter): datos y providers de agradecimiento"
```

---

### Task 7: Flutter — pantalla Agradecer

**Files:**
- Create: `perfuteca_flutter/lib/features/ventas/screens/agradecer_screen.dart`

- [ ] **Step 1: Crear la pantalla**

Crear `lib/features/ventas/screens/agradecer_screen.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/core/utils/mensaje_agradecimiento.dart';
import 'package:perfuteca/core/utils/whatsapp_launcher.dart';
import 'package:perfuteca/features/ventas/providers/ventas_provider.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';
import 'package:perfuteca/widgets/common/app_error_widget.dart';
import 'package:perfuteca/widgets/common/app_loading_widget.dart';
import 'package:perfuteca/widgets/common/empty_state_widget.dart';
import 'package:perfuteca/widgets/common/staggered_list_item.dart';

/// 'yyyy-mm-dd...' → 'dd/mm'. Fallback: texto original.
String _fechaCorta(String? fecha) {
  final d = fecha == null ? null : DateTime.tryParse(fecha);
  if (d == null) return fecha ?? '—';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

class AgradecerScreen extends ConsumerStatefulWidget {
  const AgradecerScreen({super.key});

  @override
  ConsumerState<AgradecerScreen> createState() => _AgradecerScreenState();
}

class _AgradecerScreenState extends ConsumerState<AgradecerScreen> {
  final Set<String> _yaAnimadas = {};

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(porAgradecerProvider);
    final removidos = ref.watch(agradecimientoRemovidosProvider);

    Future<void> onRefresh() async {
      ref.read(agradecimientoRemovidosProvider.notifier).state = const {};
      ref.invalidate(porAgradecerProvider);
      await ref.read(porAgradecerProvider.future);
    }

    return async.when(
      loading: () => const AppLoadingWidget(),
      error: (e, _) => AppErrorWidget(
        error: e,
        title: 'Error al cargar agradecimientos',
        subtitle: 'No se pudo conectar. Verifica tu conexión e intenta de nuevo.',
        onRetry: () {
          ref.read(agradecimientoRemovidosProvider.notifier).state = const {};
          ref.invalidate(porAgradecerProvider);
        },
      ),
      data: (ventas) {
        // Más recientes primero — se agradece lo último que se entregó.
        final ordenes = agruparOrdenes(ventas)
            .where((o) => !removidos.contains(o.idCompra))
            .toList()
          ..sort((a, b) => (b.fecha ?? '').compareTo(a.fecha ?? ''));

        if (ordenes.isEmpty) {
          return RefreshIndicator(
            color: AppColors.primary,
            onRefresh: onRefresh,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: const EmptyStateWidget(
                    icon: Icons.favorite_border_rounded,
                    title: '¡Todos agradecidos!',
                    subtitle: 'Las ventas que entregues aparecerán aquí',
                  ),
                ),
              ),
            ),
          );
        }

        return RefreshIndicator(
          color: AppColors.primary,
          onRefresh: onRefresh,
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            itemCount: ordenes.length,
            itemBuilder: (_, i) {
              final id = ordenes[i].idCompra;
              return StaggeredListItem(
                key: ValueKey(id),
                id: id,
                index: i,
                yaAnimadas: _yaAnimadas,
                child: _AgradecerCard(orden: ordenes[i]),
              );
            },
          ),
        );
      },
    );
  }
}

class _AgradecerCard extends ConsumerStatefulWidget {
  const _AgradecerCard({required this.orden});
  final OrdenAgrupada orden;

  @override
  ConsumerState<_AgradecerCard> createState() => _AgradecerCardState();
}

class _AgradecerCardState extends ConsumerState<_AgradecerCard> {
  bool _procesando = false;

  /// Oculta la tarjeta, marca [valor] en el backend y ofrece Deshacer.
  /// Patrón de Pendientes: container + messenger capturados ANTES del hide,
  /// porque la tarjeta se desmonta en el mismo frame.
  Future<void> _resolver(String valor, {bool abrirWhatsApp = false}) async {
    if (_procesando) return;
    _procesando = true;

    final orden = widget.orden;
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final removidos = container.read(agradecimientoRemovidosProvider.notifier);
    final notifier = container.read(agradecimientoProvider.notifier);

    if (abrirWhatsApp) {
      await abrirWhatsAppBusiness(
        celular: orden.celular,
        alias: orden.alias,
        mensaje: mensajeAgradecimiento(
          comprador: orden.comprador,
          cantidad: orden.items.length,
        ),
      );
    }

    removidos.update((s) => {...s, orden.idCompra});

    final ok = await notifier.marcar(
      idVenta: orden.idCompra,
      valor: valor,
      filasSheet: orden.filas,
    );
    _procesando = false;

    if (!ok) {
      removidos.update((s) => {...s}..remove(orden.idCompra));
      container.invalidate(porAgradecerProvider);
      messenger.showSnackBar(const SnackBar(
        content: Text('Error al guardar el agradecimiento'),
        backgroundColor: AppColors.error,
      ));
      return;
    }

    messenger.showSnackBar(SnackBar(
      content: Text(valor == 'Enviado'
          ? 'Agradecimiento enviado · #${orden.idCompra}'
          : 'Omitido · #${orden.idCompra}'),
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () async {
          removidos.update((s) => {...s}..remove(orden.idCompra));
          final okUndo = await notifier.marcar(
            idVenta: orden.idCompra,
            valor: 'Pendiente',
            filasSheet: orden.filas,
          );
          if (!okUndo) {
            container.invalidate(porAgradecerProvider);
            messenger.showSnackBar(const SnackBar(
              content: Text('No se pudo deshacer'),
              backgroundColor: AppColors.error,
            ));
          }
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final orden = widget.orden;
    final n = orden.items.length;

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.primaryLight),
        boxShadow: const [
          BoxShadow(
              color: AppColors.shadowColor, blurRadius: 4, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      orden.comprador ?? '—',
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '#${orden.idCompra} · ${_fechaCorta(orden.fecha)}'
                      '${orden.celular != null ? ' · ${orden.celular}' : ''}',
                      style: AppTextStyles.bodySmall,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                decoration: BoxDecoration(
                  color: AppColors.primaryPale,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                ),
                child: Text(
                  '$n decant${n != 1 ? 's' : ''}',
                  style: AppTextStyles.priceLabel
                      .copyWith(color: AppColors.primaryDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              TextButton(
                onPressed: () => _resolver('Omitido'),
                style: TextButton.styleFrom(
                    foregroundColor: AppColors.textMuted),
                child: const Text('Omitir'),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _resolver('Enviado', abrirWhatsApp: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.whatsappDark,
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  ),
                  icon: const Icon(Icons.favorite_rounded, size: 16),
                  label: const Text('Enviar agradecimiento'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
```

- [ ] **Step 2: Verificar que los imports existen**

Run: `flutter analyze lib/features/ventas/screens/agradecer_screen.dart`
Expected: `No issues found!`

- [ ] **Step 3: Commit**

```bash
git add perfuteca_flutter/lib/features/ventas/screens/agradecer_screen.dart
git commit -m "feat(flutter): pantalla Agradecer"
```

---

### Task 8: Flutter — 4ª pestaña en Ventas

**Files:**
- Modify: `perfuteca_flutter/lib/features/ventas/screens/ventas_screen.dart`

- [ ] **Step 1: Pestaña, badge y refresh**

1. Import: `import 'package:perfuteca/features/ventas/screens/agradecer_screen.dart';`
2. `_subtitulos = ['Hoy', 'Cotización', 'Pendientes', 'Agradecer'];`
3. `TabController(length: 4, vsync: this);`
4. En `_onRefresh`, junto a `ref.invalidate(pendientesProvider);`:

```dart
    ref.read(agradecimientoRemovidosProvider.notifier).state = const {};
    ref.invalidate(porAgradecerProvider);
```

   y agregar `ref.read(porAgradecerProvider.future),` dentro del `Future.wait([...])`.
5. En `tabs:`, después del Tab de Pendientes:

```dart
            Tab(
              iconMargin: EdgeInsets.only(bottom: 2),
              text: 'Agradecer',
              icon: _AgradecerBadge(),
            ),
```

6. En `TabBarView.children`, después de `PendientesScreen(),`: `AgradecerScreen(),`
7. Al final del archivo:

```dart
/// Badge de órdenes por agradecer — descuenta las ya ocultadas optimistamente.
class _AgradecerBadge extends ConsumerWidget {
  const _AgradecerBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(porAgradecerProvider.select(
      (a) => (a.valueOrNull ?? const []).map((v) => v.idCompra).toSet(),
    ));
    final removidos = ref.watch(agradecimientoRemovidosProvider);
    final count = ids.difference(removidos).length;
    return Badge(
      isLabelVisible: count > 0,
      backgroundColor: AppColors.whatsappDark,
      label: Text('$count'),
      child: const Icon(Icons.favorite_border_rounded, size: 18),
    );
  }
}
```

Nota: `select` con un `Set` nuevo en cada evaluación siempre rebuild — aceptable (widget mínimo), igual que el badge de pendientes que ya recalcula.

- [ ] **Step 2: Verificar que nadie depende de 3 pestañas**

Run: `grep -rn "ventasTabProvider" lib/` — revisar que los `animateTo(n)` usen índices 0–2 (siguen válidos; Agradecer es índice 3).

- [ ] **Step 3: Analyze + test**

Run: `flutter analyze`
Expected: sin issues nuevos.
Run: `flutter test`
Expected: todos PASS.

- [ ] **Step 4: Commit**

```bash
git add perfuteca_flutter/lib/features/ventas/screens/ventas_screen.dart
git commit -m "feat(flutter): pestaña Agradecer en Ventas"
```

---

### Task 9: Docs

**Files:**
- Modify: `pythonProject/CLAUDE.md`
- Modify: `perfuteca_flutter/CLAUDE.md`

- [ ] **Step 1: Backend CLAUDE.md**

- Tabla Google Sheets, fila `Ventas_Pendientes`: agregar `` `alias`, `Agradecido` `` al final de las columnas.
- Sección "Estado de campos": agregar línea
  `- `Agradecido` ventas: `""` (histórico) | `"Pendiente"` (al marcar Entregado) | `"Enviado"` | `"Omitido"` — no afecta Estado ni stats`
- Tabla endpoints, después de `/api/v1/ventas/pendientes`:
  `| GET | `/api/v1/ventas/por-agradecer` | X-API-Key | Entregadas con Agradecido=Pendiente |`
  y después de `/api/v1/ventas/{id}/estado`:
  `| PUT | `/api/v1/ventas/{id}/agradecimiento` | X-API-Key | Agradecido = Enviado/Omitido/Pendiente |`

- [ ] **Step 2: Flutter CLAUDE.md**

En la tabla de features, fila `ventas`: agregar `agradecer_screen` a Screens.

- [ ] **Step 3: Commit**

```bash
git add pythonProject/CLAUDE.md perfuteca_flutter/CLAUDE.md
git commit -m "docs: agradecimiento post-entrega"
```

---

### Task 10: Verificación final + pasos manuales

- [ ] `cd pythonProject && .venv_n/Scripts/python -m pytest -q` → todo PASS.
- [ ] `cd perfuteca_flutter && flutter analyze && flutter test` → limpio.
- [ ] Recordar a la usuaria (no automatizable):
  1. Escribir `Agradecido` en la celda **N1** de `Ventas_Pendientes` **antes** de desplegar.
  2. Desplegar backend en Render (ver `pythonProject/DEPLOY_RENDER.md`).
  3. `flutter build apk --release` e instalar.
  4. Prueba real: marcar una pendiente como entregada → aparece en Agradecer → Enviar → abre WhatsApp con el mensaje → la venta sale de la lista; probar Deshacer y Omitir.
