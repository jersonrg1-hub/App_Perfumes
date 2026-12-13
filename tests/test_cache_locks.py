"""Recargas de cachés distintos no deben esperarse entre sí."""
import threading
from unittest.mock import MagicMock

import pandas as pd

import backend.api.dependencies as deps


def test_miss_ventas_no_espera_recarga_catalogo():
    deps.invalidar_cache_catalogo()
    deps.invalidar_cache_ventas()

    catalogo_en_curso = threading.Event()
    liberar_catalogo = threading.Event()

    def fetch_catalog_lento():
        catalogo_en_curso.set()
        liberar_catalogo.wait(timeout=5)
        return pd.DataFrame()

    repo = MagicMock()
    repo.fetch_catalog.side_effect = fetch_catalog_lento
    repo.fetch_sales.return_value = pd.DataFrame({"x": [1]})

    hilo = threading.Thread(target=deps.get_catalogo_cached, args=(repo,))
    hilo.start()
    try:
        assert catalogo_en_curso.wait(timeout=5)

        resultado = {}
        t = threading.Thread(
            target=lambda: resultado.setdefault("df", deps.get_ventas_cached(repo))
        )
        t.start()
        t.join(timeout=2)
        # Con el lock global, ventas quedaba bloqueado hasta liberar catálogo.
        assert not t.is_alive()
        assert len(resultado["df"]) == 1
    finally:
        liberar_catalogo.set()
        hilo.join(timeout=5)
        deps.invalidar_cache_catalogo()
        deps.invalidar_cache_ventas()
