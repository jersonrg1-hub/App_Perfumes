"""Prepara los assets de etiquetas para la app.

Uso: python herramientas/etiquetas/preparar_assets.py <carpeta_canva> <catalogo.json>

- canva/<id>.png  : copia de cada etiqueta de mapeo.csv (472x142)
- logos/<slug>.png: logo de cada marca, recortado de su etiqueta con número más alto
- perfuteca.png   : franja x 386-472 de la etiqueta 197
- marcas.json     : marcas con "marca arriba" por defecto
"""
import csv
import json
import re
import sys
import unicodedata
from pathlib import Path

import numpy as np
from PIL import Image

AQUI = Path(__file__).parent
DESTINO = AQUI.parent.parent / "perfuteca_flutter" / "assets" / "etiquetas"
MARCA_ARRIBA = {"prada", "burberry", "gucci"}
ETIQUETA_FRANJA = "197"
# x final del logo cuando fin_del_logo() falla: logos de texto con espacios
# entre palabras (se cortaba en el primer hueco) o pegados al nombre del perfume.
CORTE_MANUAL = {
    "ariana_grande": 148,
    "burberry": 124,
    "chanel": 136,
    "giorgio_armani": 156,
    "mugler": 142,
    "paris_corner": 142,
    "sabrina_carpenter": 102,
    "versace": 133,
}


def slug_marca(marca: str) -> str:
    """Igual que slugMarca() en Dart: minúsculas, sin tildes, no alfanumérico → _."""
    s = unicodedata.normalize("NFD", marca.lower())
    s = "".join(c for c in s if unicodedata.category(c) != "Mn")
    s = re.sub(r"[^a-z0-9]+", "_", s)
    return s.strip("_")


def recortar_tinta(im: Image.Image, umbral: int = 200) -> Image.Image:
    a = np.array(im.convert("L")) < umbral
    filas = np.where(a.any(1))[0]
    cols = np.where(a.any(0))[0]
    if len(filas) == 0:
        return im
    return im.crop((cols[0], filas[0], cols[-1] + 1, filas[-1] + 1))


def fin_del_logo(im: Image.Image) -> int:
    """x donde termina el logo: primer hueco de >=5 columnas blancas después de x=40
    que esté antes de x=200. Si no hay, 137 (borde de la zona del logo)."""
    a = (np.array(im.convert("L")) < 200).any(0)
    blanco = 0
    for x in range(40, 200):
        blanco = blanco + 1 if not a[x] else 0
        if blanco >= 5:
            return x - 4
    return 137


def main(canva_dir: str, catalogo_json: str) -> None:
    catalogo = json.load(open(catalogo_json, encoding="utf-8"))["items"]
    por_id = {str(int(float(p["id_perfume"]))): p for p in catalogo}
    filas = list(csv.DictReader(open(AQUI / "mapeo.csv", encoding="utf-8")))
    (DESTINO / "canva").mkdir(parents=True, exist_ok=True)
    (DESTINO / "logos").mkdir(parents=True, exist_ok=True)

    mejor_por_marca: dict[str, int] = {}
    for f in filas:
        src = Image.open(Path(canva_dir) / f"{f['canva']}.png").convert("RGB")
        assert src.size == (472, 142), (f["canva"], src.size)
        src.save(DESTINO / "canva" / f"{f['id_perfume']}.png", optimize=True)
        slug = slug_marca(por_id[f["id_perfume"]]["marca"])
        mejor_por_marca[slug] = max(mejor_por_marca.get(slug, 0), int(f["canva"]))

    for slug, num in sorted(mejor_por_marca.items()):
        src = Image.open(Path(canva_dir) / f"{num}.png").convert("RGB")
        fin = CORTE_MANUAL.get(slug) or fin_del_logo(src)
        logo = recortar_tinta(src.crop((0, 0, fin, 142)))
        logo.save(DESTINO / "logos" / f"{slug}.png", optimize=True)

    franja = Image.open(Path(canva_dir) / f"{ETIQUETA_FRANJA}.png").convert("RGB").crop((386, 0, 472, 142))
    franja.save(DESTINO / "perfuteca.png", optimize=True)

    marcas = {s: {"marcaArriba": True} for s in sorted(MARCA_ARRIBA) if s in mejor_por_marca}
    (DESTINO / "marcas.json").write_text(json.dumps(marcas, indent=2), encoding="utf-8")
    print(f"canva: {len(filas)}  logos: {len(mejor_por_marca)}  marca arriba: {sorted(marcas)}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
