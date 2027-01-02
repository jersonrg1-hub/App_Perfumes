"""Hoja de contacto para revisar mapeo.csv: etiqueta Canva + marca/nombre del catálogo.

Uso: python herramientas/etiquetas/hoja_mapeo.py <carpeta_canva> <catalogo.json> <salida_dir>
"""
import csv
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

AQUI = Path(__file__).parent


def main(canva_dir: str, catalogo_json: str, salida: str) -> None:
    catalogo = json.load(open(catalogo_json, encoding="utf-8"))["items"]
    por_id = {str(int(float(p["id_perfume"]))): p for p in catalogo}
    filas = list(csv.DictReader(open(AQUI / "mapeo.csv", encoding="utf-8")))
    out = Path(salida)
    out.mkdir(parents=True, exist_ok=True)
    fnt = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 20)
    por_hoja = 10
    for h in range(0, len(filas), por_hoja):
        lote = filas[h:h + por_hoja]
        hoja = Image.new("RGB", (472 + 420, 152 * len(lote)), "#ddd")
        d = ImageDraw.Draw(hoja)
        for i, f in enumerate(lote):
            y = i * 152
            hoja.paste(Image.open(Path(canva_dir) / f"{f['canva']}.png").convert("RGB"), (0, y))
            p = por_id.get(f["id_perfume"])
            texto = f"#{f['canva']} → {f['id_perfume']}\n" + (
                f"{p['marca']}\n{p['nombre']}" if p else "¡ID NO EXISTE!")
            d.multiline_text((490, y + 30), texto, font=fnt, fill="black" if p else "red")
        hoja.save(out / f"mapeo_{h // por_hoja + 1}.png")
    ids = [f["id_perfume"] for f in filas]
    repetidos = {i for i in ids if ids.count(i) > 1}
    print(f"{len(filas)} filas; ids repetidos: {sorted(repetidos) or 'ninguno'}")
    print("perfumes sin etiqueta:", sorted(
        (p["marca"], p["nombre"]) for k, p in por_id.items() if k not in ids))


if __name__ == "__main__":
    main(*sys.argv[1:4])
