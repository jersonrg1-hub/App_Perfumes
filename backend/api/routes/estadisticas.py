"""
backend/api/routes/estadisticas.py — Métricas pre-agregadas para el dashboard Flutter.
Agrega en el back en vez de mandar las ventas crudas al cliente.
Cachés (TTL 5 min) en dependencies.py: cache_resumen / cache_clientes /
cache_historico, invalidados juntos con invalidar_derivados_ventas().
"""
from datetime import date, timedelta
from typing import Optional, List

import pandas as pd
from fastapi import APIRouter, Depends, Query

from backend.api.dependencies import (
    get_repo, get_ventas_cached, verify_api_key, paginate, cargar_o_503,
    cache_resumen, cache_clientes, cache_historico, refrescar_cache_ventas,
)
from backend.repositories.sheets_repository import SheetsRepository
from backend.core.config import es_decant, hoy_peru  # hoy_peru retorna date directamente

router = APIRouter(dependencies=[Depends(verify_api_key)])

# Estados que cuentan como venta en TODAS las métricas (resumen, clientes,
# histórico). fetch_sales ya excluye "Anulado"; filtrar por la lista
# explícita deja fuera también filas con Estado vacío o mal escrito a mano,
# igual en los tres endpoints.
ESTADOS_VALIDOS = ("Entregado", "Pendiente")


def _ventas_validas(df: pd.DataFrame) -> pd.DataFrame:
    if df.empty or "Estado" not in df.columns:
        return df.iloc[0:0]
    return df[df["Estado"].isin(ESTADOS_VALIDOS)]


def _ordenes(df: pd.DataFrame) -> int:
    """Ventas = ID_Compra distintos (una venta de 3 decants ocupa 3 filas)."""
    return int(df["ID_Compra"].nunique()) if "ID_Compra" in df.columns else 0


def _soles(df: pd.DataFrame) -> float:
    return float(df["Precio_Cobrado"].sum()) if "Precio_Cobrado" in df.columns else 0.0


def _ml(df: pd.DataFrame) -> int:
    """ml vendidos en decants (2/5/10). Los completos no cuentan: un frasco
    de 100 ml inflaría la cifra y no sale del stock por ml."""
    if df.empty or "Ml_Vendido" not in df.columns:
        return 0
    ml = df["Ml_Vendido"]
    return int(ml[ml.map(es_decant)].sum())


def _totales(df: pd.DataFrame, *, con_ml: bool = True) -> dict:
    t = {"ventas": _ordenes(df), "total": _soles(df)}
    if con_ml:
        t["ml"] = _ml(df)
    return t


def _compute_resumen(df: pd.DataFrame, pendientes_count: int) -> dict:
    if df.empty:
        return _empty_resumen(pendientes_count)

    entregadas = _ventas_validas(df)

    hoy: date = hoy_peru()  # retorna date, sin .date()

    # Fecha normalizada a medianoche (sin hora), parseada una sola vez —
    # antes se convertía a date y de vuelta a Timestamp, copiando el df entero.
    _fechas_ts = pd.to_datetime(entregadas["Fecha"], errors="coerce").dt.normalize()
    _valid = _fechas_ts.notna()
    _fechas_date = pd.Series(_fechas_ts.dt.date, index=_fechas_ts.index)

    hoy_df = entregadas[_valid & (_fechas_date == hoy)]
    prev = hoy.replace(day=1) - timedelta(days=1)
    mes_df = entregadas[
        _valid & (_fechas_ts.dt.year == hoy.year) & (_fechas_ts.dt.month == hoy.month)
    ]
    _mask_prev = (
        _valid & (_fechas_ts.dt.year == prev.year) & (_fechas_ts.dt.month == prev.month)
    )
    mes_prev_df = entregadas[_mask_prev]
    # Mes pasado hasta el mismo día del mes (comparación justa con el mes en
    # curso). Si el mes pasado es más corto (ej. 31 mar → feb), entra completo.
    mes_prev_a_fecha_df = entregadas[
        _mask_prev & (_fechas_ts.dt.day <= min(hoy.day, prev.day))
    ]

    # Semanal (lunes a domingo de la semana actual)
    inicio_semana = hoy - timedelta(days=hoy.weekday())
    semanal = []
    for i in range(7):
        dia = inicio_semana + timedelta(days=i)
        dia_df = entregadas[_valid & (_fechas_date == dia)]
        semanal.append({
            "fecha": dia.isoformat(),
            "ordenes": _ordenes(dia_df),
            "total": _soles(dia_df),
            "ml": _ml(dia_df),
        })

    # Semana anterior para variación
    inicio_ant = inicio_semana - timedelta(days=7)
    fin_ant = inicio_semana - timedelta(days=1)
    sem_ant_df = entregadas[
        _valid & (_fechas_date >= inicio_ant) & (_fechas_date <= fin_ant)
    ]
    # Semana anterior hasta el mismo día de la semana (lunes→hoy-7): la
    # semana en curso va por la mitad, compararla contra la semana pasada
    # completa daba caídas falsas los primeros días.
    sem_ant_a_fecha_df = entregadas[
        _valid & (_fechas_date >= inicio_ant)
        & (_fechas_date <= hoy - timedelta(days=7))
    ]

    # Tamaños y top perfumes del mes — mismos helpers que /historico, así
    # ambos endpoints agregan Ml_Vendido/ID_Perfume de forma idéntica y no
    # pueden divergir en un fix futuro.
    tamanios = _tamanios_por_ml(mes_df)
    top_perfumes = _top_perfumes(mes_df, n=10)
    top_decants, top_completos = _top_por_tipo(mes_df, n=10)

    # Clientes top del mes
    clientes_top = []
    if "Celular" in mes_df.columns and not mes_df.empty:
        cli_group = (
            mes_df.groupby("Celular")
            .agg(
                ordenes=("ID_Compra", "nunique"),
                total=("Precio_Cobrado", "sum"),
            )
            .sort_values("total", ascending=False)
            .head(10)
            .reset_index()
        )
        clientes_top = [
            {"celular": str(r.Celular), "ordenes": int(r.ordenes), "total": float(r.total)}
            for r in cli_group.itertuples(index=False)
        ]

    sem_total_ant = _soles(sem_ant_df)
    sem_total_act = sum(d["total"] for d in semanal)

    return {
        "hoy": _totales(hoy_df),
        "mes": _totales(mes_df),
        "mes_pasado": _totales(mes_prev_df, con_ml=False),
        "mes_pasado_a_fecha": _totales(mes_prev_a_fecha_df, con_ml=False),
        "pendientes": pendientes_count,
        "semanal": semanal,
        "semana_anterior_total": sem_total_ant,
        "semana_anterior_a_fecha_total": _soles(sem_ant_a_fecha_df),
        "variacion_semana_pct": (
            (sem_total_act - sem_total_ant) / sem_total_ant * 100
            if sem_total_ant > 0 else 0.0
        ),
        "tamanios": tamanios,
        "top_perfumes": top_perfumes,
        "top_decants": top_decants,
        "top_completos": top_completos,
        "clientes_top": clientes_top,
    }


def _empty_resumen(pendientes_count: int) -> dict:
    return {
        "hoy": {"ventas": 0, "total": 0.0, "ml": 0},
        "mes": {"ventas": 0, "total": 0.0, "ml": 0},
        "mes_pasado": {"ventas": 0, "total": 0.0},
        "mes_pasado_a_fecha": {"ventas": 0, "total": 0.0},
        "pendientes": pendientes_count,
        "semanal": [],
        "semana_anterior_total": 0.0,
        "semana_anterior_a_fecha_total": 0.0,
        "variacion_semana_pct": 0.0,
        "tamanios": [],
        "top_perfumes": [],
        "top_decants": [],
        "top_completos": [],
        "clientes_top": [],
    }


def _pendientes_por_envio(df: pd.DataFrame) -> dict:
    """Órdenes pendientes (ID_Compra únicos) por Tipo_Envio; vacío → "Otro"."""
    if df.empty or "Estado" not in df.columns or "ID_Compra" not in df.columns:
        return {}
    pend = df[df["Estado"] == "Pendiente"]
    if pend.empty:
        return {}
    if "Tipo_Envio" in pend.columns:
        tipo = pend["Tipo_Envio"].fillna("").astype(str).str.strip()
    else:
        tipo = pd.Series("", index=pend.index)
    tipo = tipo.where(tipo != "", "Otro")
    conteo = pend.assign(_tipo=tipo).groupby("_tipo")["ID_Compra"].nunique()
    return {str(k): int(v) for k, v in conteo.items()}


@router.get("/resumen", summary="Métricas pre-agregadas para dashboard Flutter")
def get_resumen(repo: SheetsRepository = Depends(get_repo)):
    """
    Reemplaza el fetch de 500 ventas crudas desde Flutter.
    Devuelve métricas pre-computadas: hoy, mes, semana, tamaños, top perfumes.
    Cache interno 5 min — invalida automáticamente al registrar una venta.
    """
    return cache_resumen.obtener(
        lambda: _calcular_resumen(cargar_o_503(get_ventas_cached, repo, "las ventas"))
    )


def _calcular_resumen(df: pd.DataFrame) -> dict:
    # Pendientes count — unique orders, not items
    pendientes_count = 0
    if not df.empty and "Estado" in df.columns:
        pend_df = df[df["Estado"] == "Pendiente"]
        if "ID_Compra" in pend_df.columns:
            pendientes_count = int(pend_df["ID_Compra"].nunique())
        else:
            pendientes_count = len(pend_df)

    result = _compute_resumen(df, pendientes_count)
    result["pendientes_por_envio"] = _pendientes_por_envio(df)
    return result


# ── Clientes ─────────────────────────────────────────────────────────────────

def _ultimo_no_vacio(df: pd.DataFrame, col: str) -> dict:
    """Por celular, el último valor no vacío de [col] (texto) — {} si no hay columna."""
    if col not in df.columns:
        return {}
    v = df[col]
    con_dato = df[v.notna() & (v.astype(str).str.strip() != "")]
    ultimos = con_dato.groupby("Celular", sort=False).tail(1)
    return dict(zip(ultimos["Celular"], ultimos[col].astype(str)))


def _compute_clientes(df: pd.DataFrame) -> List[dict]:
    """
    Un registro por celular, ordenado por gasto. Agregado con groupby (sin
    bucle de pandas por cliente): en Render el bucle tardaba segundos con
    unos cientos de clientes.
    - nombre: Comprador de la última fila del cliente (todas las filas).
    - direccion/distrito: último valor no vacío (todas las filas).
    - compras/items/gasto: solo ventas válidas (_ventas_validas).
    - primera/ultima compra: fecha mínima/máxima (todas las filas).
    """
    if df.empty:
        return []
    df = df[df["Celular"].notna() & (df["Celular"].astype(str) != "")]
    if df.empty:
        return []

    grupos = df.groupby("Celular", sort=True)
    ultimas = grupos.tail(1).set_index("Celular")
    if "Fecha" in df.columns:
        primera = grupos["Fecha"].min()
        ultima = grupos["Fecha"].max()
    else:
        primera = ultima = pd.Series(dtype=object)

    validas = _ventas_validas(df)
    gv = validas.groupby("Celular", sort=False)
    items = gv.size()
    compras = gv["ID_Compra"].nunique() if "ID_Compra" in validas.columns else pd.Series(dtype=int)
    gastado = gv["Precio_Cobrado"].sum() if "Precio_Cobrado" in validas.columns else pd.Series(dtype=float)

    direcciones = _ultimo_no_vacio(df, "Direccion")
    distritos = _ultimo_no_vacio(df, "Distrito")
    tiene_comprador = "Comprador" in df.columns

    def _fecha(serie: pd.Series, cel):
        f = serie.get(cel)
        return None if f is None or pd.isna(f) else str(f)

    clientes = []
    for celular in grupos.groups:  # mismo orden que groupby(sort=True)
        clientes.append({
            "celular":        str(celular),
            "nombre":         str(ultimas.at[celular, "Comprador"]) if tiene_comprador else str(celular),
            "direccion":      direcciones.get(celular, ""),
            "distrito":       distritos.get(celular, ""),
            "total_compras":  int(compras.get(celular, 0)),
            "total_items":    int(items.get(celular, 0)),
            "total_gastado":  float(gastado.get(celular, 0.0)),
            "primera_compra": _fecha(primera, celular),
            "ultima_compra":  _fecha(ultima, celular),
        })

    clientes.sort(key=lambda c: c["total_gastado"], reverse=True)
    return clientes


@router.get("/clientes", summary="Clientes agrupados con métricas — paginado")
def get_clientes(
    limit:  int           = Query(30, ge=1, le=500),
    offset: int           = Query(0, ge=0),
    q:      Optional[str] = Query(None, description="Buscar por nombre o celular"),
    repo:   SheetsRepository = Depends(get_repo),
):
    """
    Lista de clientes pre-agregada con paginación y búsqueda opcional.
    Sin historial de ventas por item — ese detalle lo maneja Flutter con ventasParaStatsProvider.
    Cache 5 min compartido con /resumen — se invalida al registrar venta.
    """
    cached = cache_clientes.obtener(
        lambda: _compute_clientes(cargar_o_503(get_ventas_cached, repo, "las ventas"))
    )

    resultado = cached
    if q:
        q_lower   = q.lower()
        resultado = [
            c for c in resultado
            if q_lower in c["nombre"].lower() or q_lower in c["celular"]
        ]

    return paginate(resultado, limit, offset)


# ── Histórico ────────────────────────────────────────────────────────────────
# Reemplaza ventasParaStatsProvider (getVentas(limit:500)) para historialGlobalProvider,
# mesesDisponiblesProvider y mesStatsMapProvider en Flutter. Agrega sobre el DataFrame
# completo de ventas — escala con 10k-100k registros, a diferencia del tope de 500.

_MESES_CORTOS = ["", "Ene", "Feb", "Mar", "Abr", "May", "Jun",
                 "Jul", "Ago", "Sep", "Oct", "Nov", "Dic"]

_DISTRITO_ACENTOS = str.maketrans(
    "áàäâãéèëêíìïîóòöôõúùüûÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛñÑ",
    "aaaaaeeeeiiiiooooouuuuAAAAAEEEEIIIIOOOOOUUUUnn",
)


def _normalizar_distrito(s: str) -> str:
    return s.strip().lower().translate(_DISTRITO_ACENTOS)


def _titlecase_distrito(s: str) -> str:
    return " ".join(w[:1].upper() + w[1:] for w in s.split(" ") if w)


def _tamanios_por_ml(df: pd.DataFrame) -> List[dict]:
    if df.empty or "Ml_Vendido" not in df.columns:
        return []
    g = (
        df.groupby("Ml_Vendido")
        .agg(cantidad=("Precio_Cobrado", "count"), total=("Precio_Cobrado", "sum"))
        .reset_index()
    )
    return [
        {"ml": int(r.Ml_Vendido), "cantidad": int(r.cantidad), "total": float(r.total)}
        for r in g.itertuples(index=False)
    ]


def _tipos_envio(df: pd.DataFrame) -> List[dict]:
    if df.empty or "Tipo_Envio" not in df.columns:
        return []
    # cantidad = ventas (ID_Compra únicos), no filas — una venta con 4
    # decants va en 4 filas pero es un solo envío.
    cantidad = (
        ("ID_Compra", "nunique") if "ID_Compra" in df.columns
        else ("Precio_Cobrado", "count")
    )
    g = (
        df.groupby("Tipo_Envio")
        .agg(cantidad=cantidad, total=("Precio_Cobrado", "sum"))
        .reset_index()
    )
    return [
        {"tipo": str(r.Tipo_Envio), "cantidad": int(r.cantidad), "total": float(r.total)}
        for r in g.itertuples(index=False)
        if str(r.Tipo_Envio).strip()
    ]


def _top_perfumes(df: pd.DataFrame, n: Optional[int] = None) -> List[dict]:
    if df.empty or "ID_Perfume" not in df.columns:
        return []
    g = (
        df.groupby("ID_Perfume")
        .agg(
            total_ml=("Ml_Vendido", "sum"),
            total_soles=("Precio_Cobrado", "sum"),
            cantidad=("Precio_Cobrado", "count"),
        )
        .sort_values("total_ml", ascending=False)
    )
    if n is not None:
        g = g.head(n)
    g = g.reset_index()
    return [
        {
            "id_perfume": str(r.ID_Perfume),
            "total_ml": int(r.total_ml),
            "total_soles": float(r.total_soles),
            "cantidad": int(r.cantidad),
        }
        for r in g.itertuples(index=False)
    ]


def _top_por_tipo(df: pd.DataFrame, n: Optional[int] = None) -> tuple[List[dict], List[dict]]:
    """
    Top separado en (decants, completos) — un mismo perfume puede salir en
    ambas listas. Decants se rankean por ml (como _top_perfumes); completos
    por unidades vendidas, porque sumar ml de frascos de 100ml vs 50ml no
    dice cuál se vende más.
    """
    if df.empty or "Ml_Vendido" not in df.columns:
        return [], []
    mask = df["Ml_Vendido"].map(es_decant)
    decants = _top_perfumes(df[mask], n=n)
    completos = sorted(
        _top_perfumes(df[~mask]),
        key=lambda r: (-r["cantidad"], -r["total_soles"]),
    )
    if n is not None:
        completos = completos[:n]
    return decants, completos


def _ranking_distritos(df: pd.DataFrame) -> List[dict]:
    """Pedidos y soles por distrito normalizado (tildes/mayúsculas)."""
    if df.empty or "Distrito" not in df.columns:
        return []
    dist_rows = df[
        df["Distrito"].notna() & (df["Distrito"].astype(str).str.strip() != "")
    ].copy()
    if dist_rows.empty:
        return []
    dist_rows["distrito_norm"] = dist_rows["Distrito"].astype(str).map(_normalizar_distrito)
    g = (
        dist_rows.groupby("distrito_norm")
        .agg(pedidos=("ID_Compra", "nunique"), total_soles=("Precio_Cobrado", "sum"))
        .reset_index()
    )
    return sorted(
        (
            {
                "nombre":      _titlecase_distrito(r.distrito_norm),
                "pedidos":     int(r.pedidos),
                "total_soles": float(r.total_soles),
            }
            for r in g.itertuples(index=False)
        ),
        key=lambda d: (-d["pedidos"], -d["total_soles"]),
    )


def _empty_historico() -> dict:
    return {
        "total_ventas":      0,
        "total_ingresos":    0.0,
        "total_ml":          0,
        "clientes_unicos":   0,
        "primera_venta":     None,
        "por_mes":           [],
        "mejor_mes_clave":   None,
        "promedio_mensual":  0.0,
        "top_perfumes":      [],
        "top_decants_total":   [],
        "top_completos_total": [],
        "ranking_distritos": [],
        "tamanios_total":    [],
        "tipos_envio_total": [],
    }


def _compute_historico(df: pd.DataFrame) -> dict:
    if df.empty:
        return _empty_historico()

    entregadas = _ventas_validas(df).copy()
    if entregadas.empty:
        return _empty_historico()

    entregadas["_fecha"] = pd.to_datetime(entregadas["Fecha"], errors="coerce")
    entregadas["_mes"]   = entregadas["_fecha"].dt.strftime("%Y-%m")

    fechas_validas = entregadas["_fecha"].dropna()

    # Listas por mes sin tope: el filtro de período del Flutter las usa como
    # ranking completo del mes (catálogo chico, el payload crece poco).
    por_mes = []
    for clave, grupo in entregadas.dropna(subset=["_mes"]).groupby("_mes"):
        year, month = clave.split("-")
        top_decants, top_completos = _top_por_tipo(grupo)
        por_mes.append({
            "clave":        clave,
            "label":        f"{_MESES_CORTOS[int(month)]} {year}",
            "num_ordenes":  int(grupo["ID_Compra"].nunique()),
            "total":        float(grupo["Precio_Cobrado"].sum()),
            "total_ml":     _ml(grupo),
            "top_perfumes": _top_perfumes(grupo),
            "top_decants":  top_decants,
            "top_completos": top_completos,
            "tamanios":     _tamanios_por_ml(grupo),
            "tipos_envio":  _tipos_envio(grupo),
            "distritos":    _ranking_distritos(grupo),
        })
    por_mes.sort(key=lambda m: m["clave"])

    top_decants_total, top_completos_total = _top_por_tipo(entregadas)

    return {
        "total_ventas":      int(entregadas["ID_Compra"].nunique()),
        "total_ingresos":    float(entregadas["Precio_Cobrado"].sum()),
        "total_ml":          _ml(entregadas),
        "clientes_unicos":   int(entregadas["Celular"].nunique()),
        "primera_venta":     fechas_validas.min().date().isoformat() if not fechas_validas.empty else None,
        "por_mes":           por_mes,
        "mejor_mes_clave":   max(por_mes, key=lambda m: m["total"])["clave"] if por_mes else None,
        "promedio_mensual":  (float(entregadas["Precio_Cobrado"].sum()) / len(por_mes)) if por_mes else 0.0,
        "top_perfumes":      _top_perfumes(entregadas),
        "top_decants_total":   top_decants_total,
        "top_completos_total": top_completos_total,
        "ranking_distritos": _ranking_distritos(entregadas),
        "tamanios_total":    _tamanios_por_ml(entregadas),
        "tipos_envio_total": _tipos_envio(entregadas),
    }


@router.get("/historico", summary="Históricos completos pre-agregados (sin tope de 500 ventas)")
def get_historico(repo: SheetsRepository = Depends(get_repo)):
    """
    Reemplaza ventasParaStatsProvider para historialGlobalProvider, mesesDisponiblesProvider
    y mesStatsMapProvider. Agrega sobre TODO el DataFrame de ventas (sin limit:500) —
    escala con 10k-100k registros. Cache interno 5 min, invalida junto con /resumen
    al registrar/actualizar una venta.
    """
    return cache_historico.obtener(
        lambda: _compute_historico(cargar_o_503(get_ventas_cached, repo, "las ventas"))
    )


# ── Precalentado en segundo plano ────────────────────────────────────────────

def precalentar_estadisticas(repo: SheetsRepository) -> None:
    """
    Relee ventas de Sheets y recalcula resumen/clientes/histórico antes de que
    venza el TTL: con caché vencida, abrir Histórico tardaba ~4 s (lectura de
    la hoja + agregado); así la request sale de memoria (~0.25 s).
    Lo llama el hilo de main.py. Las escrituras de la app siguen invalidando
    al instante; si una ocurre durante el refresco, no se guarda nada viejo
    (contadores de generación en dependencies.py).
    """
    refrescar_cache_ventas(repo)
    # df se pide DENTRO de cada cálculo (después de que refrescar() tome su
    # generación): si se tomara antes, una venta registrada entre medio
    # dejaría guardadas stats sin ella.
    cache_resumen.refrescar(lambda: _calcular_resumen(get_ventas_cached(repo)))
    cache_clientes.refrescar(lambda: _compute_clientes(get_ventas_cached(repo)))
    cache_historico.refrescar(lambda: _compute_historico(get_ventas_cached(repo)))
