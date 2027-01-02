# Etiquetas: aviso con sonido y vibración — diseño

Fecha: 2027-01-02. Sigue a `2027-01-02-etiquetas-varios-pedidos-design.md` (PR #68).

## Problema

Con lotes de varios pedidos la usuaria no quiere estar mirando la pantalla para saber cuándo terminó un pedido
(pausa), cuándo terminó todo o si algo falló.

## Decisiones de la usuaria

- Sonido **y** vibración (en silencio, solo vibra).
- Tres avisos distintos; opción para apagarlos.

## Diseño

- `lib/features/etiquetas/aviso_etiquetas.dart`:
  - `enum TipoAviso { pedidoListo, loteListo, fallo }`.
  - `patronAviso(tipo)`: pedido listo = 1 vibración corta `[0, 250]`; lote listo = 2 cortas
    `[0, 250, 150, 250]`; fallo = 3 largas `[0, 600, 200, 600, 200, 600]`.
  - `avisoAlTerminar({fase, quedanPedidos, etiquetasLote})` (pura): error → fallo; terminada con pedidos
    pendientes → pedidoListo; terminada sin pendientes → loteListo si el lote tenía 2+ etiquetas, si no nada.
  - `AvisoEtiquetas` (interfaz) / `AvisoSonidoVibracion`: tono de notificación del celular
    (`flutter_ringtone_player`, `playNotification`) + patrón (`vibration`); errores de plugin se ignoran.
  - `avisoEtiquetasProvider` (sobrescribible en tests) y `avisosEtiquetasActivosProvider` (AsyncNotifier<bool>,
    SharedPreferences `etiquetas_avisos`, por defecto true).
- `EtiquetasScreen`: tras cada tramo (`_imprimir`) calcula el aviso y lo dispara si está activo. Menú ⋮:
  `CheckedPopupMenuItem` "Avisos con sonido".
- Errores al preparar etiquetas (antes de conectar) no avisan: la usuaria acaba de tocar "Imprimir".
- Si la pantalla se cerró a mitad del lote, no avisa.

## Pruebas

Unit: `avisoAlTerminar`, patrones distintos, preferencia persistida. Widget: avisos en lote de un pedido, pausa
entre pedidos, fallo, apagado, una sola etiqueta sin aviso, opción del menú.
