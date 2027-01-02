# Etiquetas: varios pedidos por lote + pedidos ya impresos — diseño

Fecha: 2027-01-02. Sigue a `2027-01-01-etiquetas-niimbot-design.md` (PR #66, #67).

## Problema

La usuaria imprime etiquetas Niimbot desde la tarjeta de cada pedido en Pendientes. Según el día imprime
pedido por pedido o todos juntos. Hoy:

- No sabe qué pedidos ya tienen sus etiquetas impresas (puede repetir u olvidar uno).
- Para imprimir todos los del día abre pedido por pedido.

## Decisiones de la usuaria

- Marcar pedidos ya impresos: sí.
- Varios pedidos en un lote: sí, con **pausa entre pedidos** (no sticker separador; no solo en pantalla).
- Ya impresos salen **desmarcados** en el lote de varios pedidos.
- Botón en Pendientes sobre la lista del grupo activo (Motorizado / Shalom / Otros).

## Diseño

### 1. Pedidos ya impresos

- `EtiquetasImpresasStore` (SharedPreferences, clave `etiquetas_impresas`, lista de `idCompra`). Local: un solo
  dispositivo, sin backend.
- `etiquetasImpresasProvider` (`AsyncNotifier<Set<String>>`): `marcar(idCompra)`, `podar(vigentes)`.
- Un pedido se marca cuando su tramo del lote termina (`FaseImpresion.terminada`), también si se llegó con
  "La N sí salió" o si se desmarcaron frascos a propósito. Imprimir desde la ficha del perfume no marca nada.
- Poda: cuando `pendientesProvider` trae datos, se quitan los `idCompra` que ya no están pendientes (se usa la
  lista del API, no la filtrada por removidos optimistas, para que "Deshacer" no borre la marca).
- Tarjeta de pedido: chip "✓ Etiquetas impresas" y botón "Reimprimir etiquetas (n)" (antes "Etiquetas (n)").

### 2. Varios pedidos en un lote

- Modelo `PedidoEtiquetas { idCompra?, cliente?, perfumes, sinCatalogo }` en
  `lib/features/etiquetas/lote_etiquetas.dart`. Ficha del perfume = pedido sin `idCompra`. Tarjeta = 1 pedido.
  `EtiquetasScreen(pedidos: [...])` reemplaza `perfumes:`/`sinCatalogo:`.
- Pendientes: `_BotonEtiquetasGrupo` bajo el banner, "Etiquetas de N pedidos", visible con ≥ 2 pedidos con
  etiquetas en el grupo activo. Orden = el de Pendientes (más antiguo primero).
- Pantalla con más de un pedido:
  - Encabezado por pedido: casilla tri-estado (incluye/quita todas sus filas), cliente, cantidad, chip
    "✓ ya impresas" si corresponde. Filas del pedido debajo, numeradas 1, 2, 3… **por pedido**.
  - Por defecto se excluyen las filas de pedidos ya impresos (solo si hay más de un pedido; con uno, "Reimprimir"
    las trae marcadas).
- Impresión por tramos (un tramo = filas marcadas de un pedido), `PlanLote.tramos` (función pura):
  - "Imprimir" prepara e imprime el tramo actual con el `ImpresionController` de siempre.
  - Al terminar un tramo: se marca el pedido; si quedan tramos se muestra la pausa: "Listo el pedido de Ana (3).
    Siguiente: Luis (2)" + "Imprimir siguiente pedido" + "Terminar aquí". La conexión sigue abierta.
  - Error dentro del tramo: igual que hoy (Reintentar desde la N, La N sí salió, Empezar de nuevo = ese pedido).
  - Estado de filas: tramos anteriores = impresa; tramo actual = `estadoEtiqueta`; siguientes = pendiente.
  - Durante la pausa la selección queda fija; "Terminar aquí" o cambiar la selección al terminar vuelve al inicio.
  - Salir mientras imprime pide confirmar (como hoy); en la pausa se sale sin aviso.
- Copias (+/−) solo cuando hay una sola fila en total (como hoy).

## Fuera de alcance

Sticker separador, copias por frasco en el lote, revisión de etiquetas generadas, un solo trabajo de impresión
por lote.

## Pruebas

- Unit: store/provider de impresos (marcar, podar), `PlanLote.tramos` (exclusión, orden, numeración por pedido).
- Widget: pantalla con 2 pedidos (encabezados, excluidos por defecto, pausa, siguiente, terminar, marca al
  terminar), tarjeta con chip/"Reimprimir", botón de grupo visible con ≥ 2 pedidos.
- Prueba real en la D11_H: lote de 2–3 pedidos con pausa.
