"""POST /ventas/ con id_cotizacion: ubica la cotización con find_quote
(columnas ID + Estado, fresco) en vez de bajar la hoja entera."""
from unittest.mock import MagicMock, patch

import pytest
from fastapi import HTTPException

from backend.api.models import VentaRequest
from backend.api.routes import ventas as ventas_route


def _body(id_cot="C007"):
    return VentaRequest(
        comprador="Ana", celular="987654321", direccion="Av 1", tipo_envio="Shalom",
        fecha="2026-12-29", id_cotizacion=id_cot,
        items=[{"perfume": "P", "marca": "M", "id_perfume": "1", "ml": 5,
                "precio": 10.0, "metodo": "Yape"}],
    )


@pytest.fixture
def sin_caches():
    with patch.object(ventas_route, "_invalidar_caches_venta"):
        yield


def test_conversion_usa_find_quote_y_marca_aceptada(sin_caches):
    repo = MagicMock()
    repo.find_quote.return_value = (9, "Enviado")
    repo.register_complete_sale.return_value = "V042"

    r = ventas_route.registrar_venta(_body(), repo)

    assert r.id_compra == "V042" and r.warning is None
    repo.find_quote.assert_called_once_with("C007")
    repo.fetch_quotes.assert_not_called()
    kw = repo.update_quote_status.call_args.kwargs
    assert kw["nuevo_estado"] == "Aceptada" and kw["fila_sheet"] == 9


def test_conversion_cotizacion_inexistente_404(sin_caches):
    repo = MagicMock()
    repo.find_quote.return_value = None
    with pytest.raises(HTTPException) as exc:
        ventas_route.registrar_venta(_body(), repo)
    assert exc.value.status_code == 404
    repo.register_complete_sale.assert_not_called()


@pytest.mark.parametrize("estado", ["Aceptada", "Anulado", "Vencida"])
def test_conversion_estado_no_pendiente_409_con_texto_para_flutter(sin_caches, estado):
    repo = MagicMock()
    repo.find_quote.return_value = (9, estado)
    with pytest.raises(HTTPException) as exc:
        ventas_route.registrar_venta(_body(), repo)
    assert exc.value.status_code == 409
    # Flutter busca "aceptada" en este texto: no cambiar el formato
    assert exc.value.detail == (
        f"Esta cotización no se puede convertir (estado actual: {estado})"
    )
    repo.register_complete_sale.assert_not_called()


def test_conversion_sheets_caido_503_sin_registrar(sin_caches):
    repo = MagicMock()
    repo.find_quote.side_effect = ConnectionError("timeout")
    with pytest.raises(HTTPException) as exc:
        ventas_route.registrar_venta(_body(), repo)
    assert exc.value.status_code == 503
    assert "timeout" not in str(exc.value.detail)
    repo.register_complete_sale.assert_not_called()
