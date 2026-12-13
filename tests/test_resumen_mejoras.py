"""/estadisticas/resumen: mes pasado a la misma fecha + pendientes por envío."""
from datetime import date
from unittest.mock import patch

import pandas as pd
import pytest


def _venta(id_compra, fecha, precio, estado="Entregado", envio="Motorizado"):
    return {
        "ID_Compra": id_compra, "Fecha": pd.Timestamp(fecha), "Estado": estado,
        "Precio_Cobrado": precio, "Ml_Vendido": 5, "Tipo_Envio": envio,
    }


def _resumen(df, hoy):
    from backend.api.routes.estadisticas import _compute_resumen
    with patch("backend.api.routes.estadisticas.hoy_peru", return_value=hoy):
        return _compute_resumen(df, pendientes_count=0)


def test_mes_pasado_a_fecha_corta_en_el_mismo_dia():
    df = pd.DataFrame([
        _venta("V1", date(2026, 5, 3), 10.0),
        _venta("V2", date(2026, 5, 15), 20.0),   # mismo día del mes → entra
        _venta("V3", date(2026, 5, 16), 40.0),   # después → no entra
        _venta("V4", date(2026, 6, 10), 5.0),    # mes actual
    ])
    r = _resumen(df, date(2026, 6, 15))

    assert r["mes_pasado_a_fecha"]["total"] == pytest.approx(30.0)
    assert r["mes_pasado_a_fecha"]["ventas"] == 2
    # El mes pasado completo sigue igual
    assert r["mes_pasado"]["total"] == pytest.approx(70.0)


def test_mes_pasado_a_fecha_mes_pasado_mas_corto():
    # 31 de marzo → febrero tiene 28 días: se toma febrero completo
    df = pd.DataFrame([
        _venta("V1", date(2026, 2, 1), 10.0),
        _venta("V2", date(2026, 2, 28), 20.0),
    ])
    r = _resumen(df, date(2026, 3, 31))
    assert r["mes_pasado_a_fecha"]["total"] == pytest.approx(30.0)


def test_mes_pasado_a_fecha_en_enero_usa_diciembre():
    df = pd.DataFrame([
        _venta("V1", date(2025, 12, 5), 10.0),
        _venta("V2", date(2025, 12, 20), 99.0),
    ])
    r = _resumen(df, date(2026, 1, 10))
    assert r["mes_pasado_a_fecha"]["total"] == pytest.approx(10.0)


def test_mes_pasado_a_fecha_con_indice_duplicado():
    # El df de ventas puede venir de concatenaciones con índice repetido.
    df = pd.DataFrame([
        _venta("V1", date(2026, 5, 3), 10.0),
        _venta("V2", date(2026, 5, 20), 20.0),
    ], index=[0, 0])
    r = _resumen(df, date(2026, 6, 15))
    assert r["mes_pasado_a_fecha"]["total"] == pytest.approx(10.0)


def test_empty_resumen_tiene_mes_pasado_a_fecha():
    from backend.api.routes.estadisticas import _empty_resumen
    r = _empty_resumen(0)
    assert r["mes_pasado_a_fecha"] == {"ventas": 0, "total": 0.0}


def test_pendientes_por_envio_cuenta_ordenes_unicas():
    from backend.api.routes.estadisticas import _pendientes_por_envio
    df = pd.DataFrame([
        _venta("V1", date(2026, 6, 1), 10.0, "Pendiente", "Motorizado"),
        _venta("V1", date(2026, 6, 1), 15.0, "Pendiente", "Motorizado"),  # misma orden
        _venta("V2", date(2026, 6, 1), 10.0, "Pendiente", "Shalom"),
        _venta("V3", date(2026, 6, 1), 10.0, "Pendiente", ""),
        _venta("V4", date(2026, 6, 1), 10.0, "Entregado", "Shalom"),       # no pendiente
    ])
    assert _pendientes_por_envio(df) == {"Motorizado": 1, "Shalom": 1, "Otro": 1}


def test_pendientes_por_envio_df_vacio():
    from backend.api.routes.estadisticas import _pendientes_por_envio
    assert _pendientes_por_envio(pd.DataFrame()) == {}


def test_semana_anterior_a_fecha_corta_en_el_mismo_dia_de_semana():
    # Hoy miércoles 2026-06-17 → semana anterior lunes 8 a miércoles 10.
    df = pd.DataFrame([
        _venta("V1", date(2026, 6, 8), 10.0),    # lun anterior → entra
        _venta("V2", date(2026, 6, 10), 20.0),   # mié anterior → entra
        _venta("V3", date(2026, 6, 11), 40.0),   # jue anterior → solo completa
        _venta("V4", date(2026, 6, 16), 5.0),    # semana actual
    ])
    r = _resumen(df, date(2026, 6, 17))
    assert r["semana_anterior_a_fecha_total"] == pytest.approx(30.0)
    assert r["semana_anterior_total"] == pytest.approx(70.0)


def test_empty_resumen_tiene_semana_anterior_a_fecha():
    from backend.api.routes.estadisticas import _empty_resumen
    assert _empty_resumen(0)["semana_anterior_a_fecha_total"] == 0.0
