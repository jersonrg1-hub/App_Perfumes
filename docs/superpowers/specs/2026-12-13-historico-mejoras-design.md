# Mejoras Estadísticas > Histórico — Design

Fecha: 2026-12-13 · Rama: `feature/historico-mejoras` (raíz y `pythonProject/`)

## Objetivo

Cuatro mejoras en el sub-tab Histórico (`historico_tab.dart`):

1. Comparar meses más útil.
2. Evolución mensual con tendencia y mes en curso.
3. Top perfumes separado por tipo y ordenable.
4. Un filtro de período que afecte a todo el bloque de detalle (desglose, top perfumes, distritos).

## Enfoque

Ampliar `GET /api/v1/estadisticas/historico` para que cada mes traiga todo lo que el filtro de período necesita. El Flutter elige la lista según el período, sin pedidos extra. Se descartan dos alternativas: un endpoint `?mes=`, que haría un pedido por chip y complicaría la caché, y el cálculo en el cliente, que choca con el tope de 500 de `/ventas`.

## Backend (`pythonProject/backend/api/routes/estadisticas.py`)

Cambios en `_compute_historico`. Todos son aditivos: los campos actuales se mantienen igual.

**Por mes (`por_mes[i]`)**
- `top_perfumes`, `top_decants`, `top_completos`: **sin tope** (antes `n=10`). Hay unos 32 perfumes, así que el payload crece poco.
- Nuevo `distritos`: misma forma que `ranking_distritos` (`nombre`, `pedidos`, `total_soles`), mismo orden (`-pedidos`, `-total_soles`) y misma normalización.

**Total**
- Nuevo `top_decants_total` y `top_completos_total`: `_top_por_tipo(entregadas)` sin tope.

**Refactor mínimo**
- Extraer el cálculo de distritos a `_ranking_distritos(df) -> List[dict]` y usarlo en el total y en cada mes.

**Tests** (`pythonProject/tests/test_historico_periodo.py`)
- Un DataFrame con dos meses y distritos distintos: `por_mes[i].distritos` solo cuenta ese mes, y la normalización de tildes y mayúsculas se aplica igual.
- Un mes con más de 10 perfumes: `top_decants` devuelve todos.
- `top_decants_total` y `top_completos_total` separan por `es_decant`; los completos se ordenan por `cantidad`.
- `_empty_historico` incluye las claves nuevas.

**Git**: commit dentro de `pythonProject/` y luego un commit en la raíz que actualiza el puntero del submódulo.

## Flutter

### Provider (`estadisticas_provider.dart`)

- `MesStatHistorico` suma `ticketPromedio` (getter `total / numOrdenes`, 0 si no hay órdenes).
- Funciones puras testeables:
  - `variacionPct(double actual, double anterior) -> double?`: `null` si `anterior == 0`.
  - `proyeccionMes(double totalAlDia, DateTime hoy) -> double?`: `total / hoy.day * díasDelMes`; `null` si `hoy.day < 3` (una proyección del día 1-2 sale absurda).
  - `mesAnteriorClave(String clave) -> String` (`2026-01` → `2025-12`).
- Nuevo `historicoPeriodoProvider = FutureProvider.family<HistoricoPeriodo, String>` con `periodo` en `'todo' | 'YYYY-MM'`. El chip "Este mes" se resuelve a la clave del mes actual en hora de Perú (`nowPeru()`) antes de llamar. Devuelve:
  - `desgloseTamanio`, `desgloseEnvio` (`List<DesgloseItem>`, con los helpers existentes `tamaniosDesglose`/`tiposEnvioDesglose`)
  - `topDecants`, `topCompletos`, `topTodos` (`List<TopPerfume>`, con `_topPerfumeFromJson` + `perfumesMap`)
  - `distritos` (`List<DistritoStat>`)
  - Con `'todo'` lee los campos `*_total`, `top_perfumes` y `ranking_distritos`. Con un mes lee la entrada de `por_mes`. Un mes sin datos devuelve todas las listas vacías.
- `ordenarTop(List<TopPerfume>, TopOrden)` con `TopOrden { volumen, soles }`. `volumen` significa ml en decants y todos, y frascos (`cantidad`) en completos. Es una función pura.

### UI (`historico_tab.dart`)

Orden de secciones:

1. Hero + mini cards (sin cambios, todo el tiempo)
2. **Comparar meses** (todo el tiempo)
3. **Evolución mensual** (todo el tiempo)
4. **Detalle por período**: chips de período y luego Desglose, Top perfumes y Distritos

**1. Comparar meses**
- El dropdown y `_MesCard` muestran el `label` ("Nov 2026") y no la clave. El mapa clave→label sale de `por_mes`.
- Un botón ⇄ entre los dos dropdowns intercambia `_mes1` y `_mes2`.
- `_DiferenciaBanner` muestra tres filas: **S/**, **Ventas** y **Ticket promedio**. Cada fila tiene la diferencia absoluta, el % y una flecha verde o roja. El % es relativo al Mes 2; si el valor del Mes 2 es 0, se muestra solo la diferencia absoluta.
- El banner aparece siempre que existan los dos meses (ya no depende de `stat2.total > 0`).

**2. Evolución mensual**
- En cada mes que no sea el actual: badge `▲ 12%` (verde) o `▼ 8%` (rojo) contra el **mes calendario anterior**. Sin badge si ese mes no tiene datos.
- Línea de detalle: `N ventas · X ml · ticket S/ Y`.
- Mes actual: badge neutro **"en curso"** en vez del %. Si `proyeccionMes != null`, muestra `≈ S/ Z a fin de mes` en `textMuted`.
- El top del mes al expandir se limita a 10 por tipo con `take(10)`, porque las listas ahora vienen sin tope.

**4. Detalle por período**
- Encabezado "Detalle por período" con una sola fila de chips: `Todo el tiempo · Este mes · <meses pasados, del más reciente al más antiguo>`. Reemplaza los chips que hoy están dentro de `_DesgloseSection`.
- El período elegido es estado local de una nueva sección `_DetallePeriodoSection` (ConsumerStatefulWidget) y se pasa a las tres subsecciones, que dejan de leer `historicoBackendProvider` o `HistorialGlobalStats` directamente.
- **Desglose**: igual que hoy (toggle Tamaño/Envío) pero sin chips propios.
- **Top perfumes**: SegmentedButton **Decants | Completos | Todos** (por defecto Decants) y un toggle de orden **ml/frascos | S/** (por defecto volumen). El buscador se mantiene. La fila muestra `ml` en decants y todos, y `N frascos` en completos.
- **Distritos**: la lista del período.
- Cada subsección muestra su estado vacío ("Sin ventas en este período") cuando su lista está vacía.
- Carga y error: un solo `.when` en `_DetallePeriodoSection`, con el skeleton y la tarjeta de error que hoy usa el desglose.

### Reglas de diseño

Solo `AppColors.*`, `AppTextStyles.*` y `AppSpacing.*`. Verde/rojo con `AppColors.stockOk`/`AppColors.error` (como `_DiferenciaBanner` hoy). El badge "en curso" con `primaryPale` + `primaryDark`. Se reusan `_FiltroChip`, `_ExpandableRankedList` y `_RankBadge`.

## Tests Flutter

`test/historico_mejoras_test.dart`:
- `variacionPct`: subida, bajada y anterior = 0 → null.
- `proyeccionMes`: día 15 de un mes de 30, día 2 → null, febrero.
- `mesAnteriorClave`: cambio de año.
- `ordenarTop`: por volumen y por soles; completos por `cantidad`.
- Selección por período (función pura extraída del provider, que recibe el JSON): `'todo'` lee los totales, un mes lee `por_mes` y un mes inexistente da listas vacías.

## Fuera de alcance

- Filtro de período sobre el hero, los mini cards, Comparar y el Timeline.
- Rangos multi-mes ("últimos 3 meses").
- Cambios en `/resumen` u otros tabs.
