# Etiquetas Niimbot — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Desde un pedido en Pendientes (o la ficha de un perfume), imprimir una etiqueta por frasco directo en la Niimbot D11_H por Bluetooth. Se usan las 99 etiquetas Canva de la usuaria y, para el resto, una plantilla generada en la app.

**Architecture:** Feature nueva `lib/features/etiquetas/`, con unidades separadas:
- **Datos:** assets y ajustes locales en SharedPreferences.
- **Lógica pura:** slug, layout de líneas y resolución de la fuente de la etiqueta.
- **Dibujo:** `dart:ui` → imagen 472×136.
- **Impresión:** interfaz `ImpresoraEtiquetas` + `NiimbotImpresora` sobre `niim_blue_flutter`, y un controller con progreso y reintento.
- **UI:** `EtiquetasScreen`, editor, botones en `OrdenAgrupadaCard`, `DetallePerfumeScreen` y Marcas.

Los assets se preparan con un script Python en `herramientas/etiquetas/`.

**Tech Stack:** Flutter 3.41, Riverpod 2.6 (providers clásicos, sin codegen), `niim_blue_flutter` 1.0.1 (+ `flutter_blue_plus`), `permission_handler`, `gal`, `image_picker` (ya está), `shared_preferences` (ya está), Python 3.12 + Pillow para preparar los assets.

**Spec:** [docs/superpowers/specs/2027-01-01-etiquetas-niimbot-design.md](../specs/2027-01-01-etiquetas-niimbot-design.md)

**Cambio respecto al spec:** en vez de goldens, el renderer se prueba con un test de píxeles (hay tinta en cada zona). Los goldens dependen de la plataforma y de la fuente. El layout de líneas es una función pura con medidor inyectado y se prueba con números exactos.

---

## Estructura de archivos

```
herramientas/etiquetas/
├── preparar_assets.py         # recorta logos + franja, copia Canva → assets
├── hoja_mapeo.py              # hoja de contacto etiqueta ↔ perfume para revisar el mapeo
└── mapeo.csv                  # canva,id_perfume  (99 filas, confirmadas por la usuaria)

perfuteca_flutter/
├── assets/etiquetas/
│   ├── canva/<id>.png         # 99
│   ├── logos/<slug>.png       # uno por marca del catálogo que tenga etiqueta Canva
│   ├── perfuteca.png          # franja 86×142
│   └── marcas.json            # {"prada":{"marcaArriba":true},"burberry":{...},"gucci":{...}}
├── assets/fonts/Montserrat-ExtraBold.ttf
├── lib/models/etiqueta_ajuste.dart           # LineaEtiqueta, EtiquetaAjuste, MarcaAjuste
├── lib/features/etiquetas/
│   ├── etiqueta_ids.dart                     # slugMarca()
│   ├── etiqueta_layout.dart                  # calcularLayout(), lineasAutomaticas() — puro
│   ├── etiqueta_fuente.dart                  # FuenteEtiqueta + resolverFuente() — puro
│   ├── etiqueta_renderer.dart                # dart:ui → ui.Image 472×136, PNG, monocromo
│   ├── etiquetas_orden.dart                  # perfumesParaEtiquetas(orden, mapa)
│   ├── impresion/
│   │   ├── impresora_etiquetas.dart          # interfaz + EtiquetaBits + ImpresoraException
│   │   ├── codificar_d11h.dart               # rotarParaD11H() — puro
│   │   ├── niimbot_impresora.dart            # implementación BLE
│   │   └── impresion_controller.dart         # StateNotifier: progreso, error, reintento
│   ├── providers/
│   │   ├── ajustes_etiquetas_store.dart      # SharedPreferences + carpeta de imágenes
│   │   └── etiquetas_provider.dart           # recursos, fuente, imagen, impresora
│   └── screens/
│       ├── etiquetas_screen.dart
│       └── editor_etiqueta_screen.dart
└── test/
    ├── etiqueta_ids_test.dart
    ├── etiqueta_ajuste_test.dart
    ├── ajustes_etiquetas_store_test.dart
    ├── etiqueta_layout_test.dart
    ├── etiqueta_fuente_test.dart
    ├── etiqueta_renderer_test.dart
    ├── codificar_d11h_test.dart
    ├── impresion_controller_test.dart
    ├── etiquetas_orden_test.dart
    └── etiquetas_screen_test.dart
```

Archivos existentes que se modifican:
- `perfuteca_flutter/pubspec.yaml`: dependencias, assets y fuente.
- `perfuteca_flutter/android/app/src/main/AndroidManifest.xml`: permisos BLE.
- `perfuteca_flutter/lib/features/ventas/screens/pendientes/orden_card.dart`: botón Etiquetas.
- `perfuteca_flutter/lib/features/catalogo/screens/detalle_perfume_screen.dart`: botón Etiqueta.
- `perfuteca_flutter/lib/features/marcas/screens/marcas_screen.dart`: tarjeta de logo y marca arriba.
- `perfuteca_flutter/CLAUDE.md`: fila en la tabla de helpers.

Comandos de test: desde `perfuteca_flutter/`, `flutter test test/<archivo>`.

---

### Task 0: Rama y spec

**Files:** ninguno nuevo (spec y plan ya escritos en `docs/superpowers/`).

- [ ] **Step 1: Verificar master al día y crear la rama**

```powershell
cd C:\Users\Jerson\Desktop\PERFUMERIA_PYTHON
git status -sb          # debe decir "## master...origin/master" (los 3 registrants generados modificados se ignoran: no agregarlos)
git pull --ff-only
git checkout -b feature/etiquetas-niimbot
```

- [ ] **Step 2: Commit del spec y el plan**

```powershell
git add docs/superpowers/specs/2027-01-01-etiquetas-niimbot-design.md docs/superpowers/plans/2027-01-01-etiquetas-niimbot.md
git commit -m "docs(flutter): spec y plan de etiquetas Niimbot`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 1: Mapeo etiqueta Canva → perfume

Las etiquetas están en `C:\Users\Jerson\Desktop\canva etiquetas\1.png … 203.png`. Las vigentes son las que tienen "Perfuteca" a la derecha: 94 detectadas automáticamente más 23, 24, 50, 71 y 74, revisadas a ojo. No se usan las que tienen dos nombres lado a lado (187, 192, 198…; son las de regalo de diciembre).

**Files:**
- Create: `herramientas/etiquetas/hoja_mapeo.py`
- Create: `herramientas/etiquetas/mapeo.csv`

- [ ] **Step 1: Bajar el catálogo (endpoint público, sin API key)**

```powershell
$dst = "$env:TEMP\perfuteca_catalogo.json"
curl.exe -s -m 90 "https://app-perfuteca.onrender.com/api/v1/catalogo/?limit=500&offset=0" -o $dst
python -c "import json,sys;d=json.load(open(sys.argv[1],encoding='utf-8'));print(d['total'])" $dst
```
Expected: `104` (o más si ella agregó perfumes).

- [ ] **Step 2: Escribir `mapeo.csv` a mano**

Revisar las hojas de contacto de las etiquetas vigentes, número por número, y escribir una fila por etiqueta con el `id_perfume` del catálogo (`id | marca | nombre`). Si un perfume tiene varias etiquetas vigentes, quedarse con el número más alto (la más reciente). Formato:

```csv
canva,id_perfume
197,<id de Habik>
202,<id de Nebras>
203,<id de Pear Gelato>
```

Las etiquetas sin perfume en el catálogo no van al CSV; anotarlas aparte para preguntarle a la usuaria.

- [ ] **Step 3: Crear `hoja_mapeo.py` (verificación visual)**

```python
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
```

- [ ] **Step 4: Generar las hojas y revisarlas**

```powershell
python herramientas/etiquetas/hoja_mapeo.py "C:\Users\Jerson\Desktop\canva etiquetas" "$env:TEMP\perfuteca_catalogo.json" "$env:TEMP\mapeo_hojas"
```
Expected: "N filas; ids repetidos: ninguno". Abrir cada `mapeo_*.png` y confirmar que cada etiqueta coincide con su marca y nombre; corregir el CSV hasta que todo coincida.

- [ ] **Step 5: Confirmación de la usuaria**

Mostrarle los casos dudosos: versiones del mismo perfume (Miss Dior Parfum/EDP/Essence/Blooming Bouquet, Burberry Her/Intense/Elixir, Chanel Chance Eau Tendre/Splendide), etiquetas sin perfume en el catálogo y perfumes sin etiqueta. Aplicar sus respuestas al CSV.

- [ ] **Step 6: Commit**

```powershell
git add herramientas/etiquetas/hoja_mapeo.py herramientas/etiquetas/mapeo.csv
git commit -m "feat(flutter): mapeo de etiquetas Canva a perfumes del catálogo`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Script de assets (Canva, logos, franja Perfuteca)

**Files:**
- Create: `herramientas/etiquetas/preparar_assets.py`
- Create (generados): `perfuteca_flutter/assets/etiquetas/canva/*.png`, `logos/*.png`, `perfuteca.png`, `marcas.json`

- [ ] **Step 1: Crear `preparar_assets.py`**

```python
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
        logo = recortar_tinta(src.crop((0, 0, fin_del_logo(src), 142)))
        logo.save(DESTINO / "logos" / f"{slug}.png", optimize=True)

    franja = Image.open(Path(canva_dir) / f"{ETIQUETA_FRANJA}.png").convert("RGB").crop((386, 0, 472, 142))
    franja.save(DESTINO / "perfuteca.png", optimize=True)

    marcas = {s: {"marcaArriba": True} for s in sorted(MARCA_ARRIBA) if s in mejor_por_marca}
    (DESTINO / "marcas.json").write_text(json.dumps(marcas, indent=2), encoding="utf-8")
    print(f"canva: {len(filas)}  logos: {len(mejor_por_marca)}  marca arriba: {sorted(marcas)}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
```

- [ ] **Step 2: Ejecutar**

```powershell
python herramientas/etiquetas/preparar_assets.py "C:\Users\Jerson\Desktop\canva etiquetas" "$env:TEMP\perfuteca_catalogo.json"
```
Expected: `canva: 99  logos: <~37>  marca arriba: ['burberry', 'gucci', 'prada']`.

- [ ] **Step 3: Revisar los logos a ojo**

```powershell
python -c "import sys;from pathlib import Path;from PIL import Image;fs=sorted(Path(sys.argv[1]).glob('*.png'));W=200;H=150;s=Image.new('RGB',(W*6,H*((len(fs)+5)//6)),'#ccc');[s.paste(Image.open(f).convert('RGB').resize((min(W-10,int(Image.open(f).width*min((W-10)/Image.open(f).width,(H-10)/Image.open(f).height))),min(H-10,int(Image.open(f).height*min((W-10)/Image.open(f).width,(H-10)/Image.open(f).height))))),((i%6)*W+5,(i//6)*H+5)) for i,f in enumerate(fs)];s.save(sys.argv[2])" perfuteca_flutter/assets/etiquetas/logos "$env:TEMP\logos_hoja.png"
```
Abrir `logos_hoja.png`. Cada logo debe estar completo y sin letras del nombre del perfume. Si alguno quedó cortado o trae letras, ajustar `fin_del_logo` para esa marca (un diccionario `CORTE_MANUAL = {"slug": x}` consultado antes del cálculo automático) y repetir desde el Step 2.

- [ ] **Step 4: Commit**

```powershell
git add herramientas/etiquetas/preparar_assets.py perfuteca_flutter/assets/etiquetas
git commit -m "feat(flutter): assets de etiquetas (Canva, logos, franja Perfuteca)`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Dependencias, fuente, assets y permisos

**Files:**
- Modify: `perfuteca_flutter/pubspec.yaml`
- Create: `perfuteca_flutter/assets/fonts/Montserrat-ExtraBold.ttf`
- Modify: `perfuteca_flutter/android/app/src/main/AndroidManifest.xml`

- [ ] **Step 1: Bajar Montserrat ExtraBold (OFL)**

```powershell
curl.exe -sL -o perfuteca_flutter/assets/fonts/Montserrat-ExtraBold.ttf "https://github.com/JulietaUla/Montserrat/raw/master/fonts/ttf/Montserrat-ExtraBold.ttf"
python -c "from PIL import ImageFont;f=ImageFont.truetype('perfuteca_flutter/assets/fonts/Montserrat-ExtraBold.ttf',20);print(f.getname())"
```
Expected: `('Montserrat', 'ExtraBold')`.

- [ ] **Step 2: Agregar dependencias**

```powershell
cd perfuteca_flutter
flutter pub add niim_blue_flutter:1.0.1 flutter_blue_plus:^1.36.8 permission_handler:^12.0.0 gal:^2.3.0
```
Expected: "Changed N dependencies!". Si `permission_handler` o `gal` no resuelven con esa versión, usar la última compatible que proponga `flutter pub add <pkg>`.

- [ ] **Step 3: Registrar assets y fuente en `pubspec.yaml`**

Dentro de `flutter:`, la lista `assets:` queda así:

```yaml
  assets:
    - assets/images/
    - assets/icons/
    - assets/fonts/
    - assets/etiquetas/
    - assets/etiquetas/canva/
    - assets/etiquetas/logos/
```

Y se agrega, al mismo nivel que `assets:` (dentro de `flutter:`):

```yaml
  fonts:
    - family: MontserratEtiqueta
      fonts:
        - asset: assets/fonts/Montserrat-ExtraBold.ttf
          weight: 800
```

- [ ] **Step 4: Permisos BLE en `AndroidManifest.xml`**

Debajo de `<uses-permission android:name="android.permission.INTERNET"/>` (línea 7):

```xml
    <!-- Impresora de etiquetas Niimbot (BLE). Solo Android 12+: la app vive en un solo celular (S25). -->
    <uses-permission android:name="android.permission.BLUETOOTH_SCAN"
        android:usesPermissionFlags="neverForLocation"/>
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/>
```

- [ ] **Step 5: Verificar que compila y los tests siguen pasando**

```powershell
flutter pub get
flutter analyze
flutter test
```
Expected: analyze sin errores nuevos y todos los tests en PASS.

- [ ] **Step 6: Commit**

```powershell
cd ..
git add perfuteca_flutter/pubspec.yaml perfuteca_flutter/pubspec.lock perfuteca_flutter/assets/fonts/Montserrat-ExtraBold.ttf perfuteca_flutter/android/app/src/main/AndroidManifest.xml
git commit -m "feat(flutter): dependencias BLE, fuente y assets de etiquetas`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: `slugMarca`

**Files:**
- Create: `perfuteca_flutter/lib/features/etiquetas/etiqueta_ids.dart`
- Test: `perfuteca_flutter/test/etiqueta_ids_test.dart`

- [ ] **Step 1: Test que falla**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';

void main() {
  test('slugMarca igual que preparar_assets.py', () {
    expect(slugMarca('Prada'), 'prada');
    expect(slugMarca('Dolce & Gabanna'), 'dolce_gabanna');
    expect(slugMarca('Lancôme'), 'lancome');
    expect(slugMarca('  Oscar De La Renta '), 'oscar_de_la_renta');
    expect(slugMarca('Zadig & Voltaire'), 'zadig_voltaire');
  });
}
```

- [ ] **Step 2: Correr y ver que falla**

Run: `flutter test test/etiqueta_ids_test.dart`
Expected: FAIL (no existe `etiqueta_ids.dart`).

- [ ] **Step 3: Implementar**

```dart
/// Nombre de archivo del logo de una marca: minúsculas, sin tildes y todo lo
/// que no sea letra o número → `_`. Debe coincidir con `slug_marca()` de
/// `herramientas/etiquetas/preparar_assets.py`.
String slugMarca(String marca) {
  const conTilde = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const sinTilde = 'aaaaaeeeeiiiiooooouuuunc';
  final b = StringBuffer();
  for (final r in marca.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = conTilde.indexOf(c);
    b.write(i >= 0 ? sinTilde[i] : c);
  }
  return b
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
}
```

- [ ] **Step 4: Correr y ver que pasa**

Run: `flutter test test/etiqueta_ids_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/features/etiquetas/etiqueta_ids.dart perfuteca_flutter/test/etiqueta_ids_test.dart
git commit -m "feat(flutter): slugMarca para logos de etiquetas`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: Modelos de ajustes

**Files:**
- Create: `perfuteca_flutter/lib/models/etiqueta_ajuste.dart`
- Test: `perfuteca_flutter/test/etiqueta_ajuste_test.dart`

- [ ] **Step 1: Test que falla**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';

void main() {
  test('EtiquetaAjuste ida y vuelta JSON', () {
    const a = EtiquetaAjuste(
      lineas: [
        LineaEtiqueta('MISS DIOR'),
        LineaEtiqueta('BLOOMING BOUQUET', chica: true),
      ],
      imagenPropiaPath: '/x/y.png',
    );
    final b = EtiquetaAjuste.fromJson(a.toJson());
    expect(b.lineas.length, 2);
    expect(b.lineas[1].texto, 'BLOOMING BOUQUET');
    expect(b.lineas[1].chica, isTrue);
    expect(b.imagenPropiaPath, '/x/y.png');
  });

  test('MarcaAjuste ida y vuelta JSON, campos opcionales', () {
    final m = MarcaAjuste.fromJson(const MarcaAjuste(marcaArriba: false).toJson());
    expect(m.marcaArriba, isFalse);
    expect(m.logoPropioPath, isNull);
  });
}
```

- [ ] **Step 2: Correr y ver que falla**

Run: `flutter test test/etiqueta_ajuste_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implementar**

```dart
/// Una línea del nombre en una etiqueta generada.
class LineaEtiqueta {
  const LineaEtiqueta(this.texto, {this.chica = false});
  final String texto;

  /// Línea secundaria ("EDP", "BLOOMING BOUQUET"): 0,6× el tamaño base.
  final bool chica;

  Map<String, dynamic> toJson() => {'texto': texto, 'chica': chica};
  factory LineaEtiqueta.fromJson(Map<String, dynamic> j) =>
      LineaEtiqueta(j['texto'] as String, chica: j['chica'] as bool? ?? false);
}

/// Ajuste hecho en el celular para la etiqueta de un perfume.
class EtiquetaAjuste {
  const EtiquetaAjuste({this.lineas = const [], this.imagenPropiaPath});

  /// Vacío = cortes automáticos.
  final List<LineaEtiqueta> lineas;

  /// PNG cargado por la usuaria; gana sobre la Canva y la generada.
  final String? imagenPropiaPath;

  Map<String, dynamic> toJson() => {
        'lineas': [for (final l in lineas) l.toJson()],
        if (imagenPropiaPath != null) 'imagenPropiaPath': imagenPropiaPath,
      };
  factory EtiquetaAjuste.fromJson(Map<String, dynamic> j) => EtiquetaAjuste(
        lineas: [
          for (final l in (j['lineas'] as List? ?? const []))
            LineaEtiqueta.fromJson(l as Map<String, dynamic>),
        ],
        imagenPropiaPath: j['imagenPropiaPath'] as String?,
      );
}

/// Ajuste hecho en el celular para una marca.
class MarcaAjuste {
  const MarcaAjuste({this.marcaArriba, this.logoPropioPath});

  /// null = usar el valor de assets/etiquetas/marcas.json.
  final bool? marcaArriba;
  final String? logoPropioPath;

  Map<String, dynamic> toJson() => {
        if (marcaArriba != null) 'marcaArriba': marcaArriba,
        if (logoPropioPath != null) 'logoPropioPath': logoPropioPath,
      };
  factory MarcaAjuste.fromJson(Map<String, dynamic> j) => MarcaAjuste(
        marcaArriba: j['marcaArriba'] as bool?,
        logoPropioPath: j['logoPropioPath'] as String?,
      );
}
```

- [ ] **Step 4: Correr y ver que pasa**

Run: `flutter test test/etiqueta_ajuste_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/models/etiqueta_ajuste.dart perfuteca_flutter/test/etiqueta_ajuste_test.dart
git commit -m "feat(flutter): modelos de ajustes de etiqueta`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: Store de ajustes (SharedPreferences)

**Files:**
- Create: `perfuteca_flutter/lib/features/etiquetas/providers/ajustes_etiquetas_store.dart`
- Test: `perfuteca_flutter/test/ajustes_etiquetas_store_test.dart`

- [ ] **Step 1: Test que falla**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/providers/ajustes_etiquetas_store.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('guarda, lee y borra el ajuste de un perfume', () async {
    final s = AjustesEtiquetasStore();
    expect(await s.perfume('12'), isNull);
    await s.guardarPerfume('12', const EtiquetaAjuste(lineas: [LineaEtiqueta('YARA')]));
    expect((await s.perfume('12'))!.lineas.single.texto, 'YARA');
    await s.borrarPerfume('12');
    expect(await s.perfume('12'), isNull);
  });

  test('guarda y lee el ajuste de una marca por slug', () async {
    final s = AjustesEtiquetasStore();
    await s.guardarMarca('prada', const MarcaAjuste(marcaArriba: false));
    expect((await s.marca('prada'))!.marcaArriba, isFalse);
    expect(await s.marca('dior'), isNull);
  });
}
```

- [ ] **Step 2: Correr y ver que falla**

Run: `flutter test test/ajustes_etiquetas_store_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implementar**

```dart
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ajustes de etiquetas hechos en el celular (un solo dispositivo: sin sync).
class AjustesEtiquetasStore {
  static const _kPerfume = 'etiqueta_perfume_';
  static const _kMarca = 'etiqueta_marca_';

  Future<EtiquetaAjuste?> perfume(String idNorm) async {
    final raw = (await SharedPreferences.getInstance()).getString('$_kPerfume$idNorm');
    return raw == null
        ? null
        : EtiquetaAjuste.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> guardarPerfume(String idNorm, EtiquetaAjuste a) async =>
      (await SharedPreferences.getInstance())
          .setString('$_kPerfume$idNorm', jsonEncode(a.toJson()));

  Future<void> borrarPerfume(String idNorm) async =>
      (await SharedPreferences.getInstance()).remove('$_kPerfume$idNorm');

  Future<MarcaAjuste?> marca(String slug) async {
    final raw = (await SharedPreferences.getInstance()).getString('$_kMarca$slug');
    return raw == null
        ? null
        : MarcaAjuste.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> guardarMarca(String slug, MarcaAjuste a) async =>
      (await SharedPreferences.getInstance())
          .setString('$_kMarca$slug', jsonEncode(a.toJson()));

  /// Copia [origen] a la carpeta de la app como `<nombre>.png` y devuelve la
  /// ruta nueva (la foto original de la galería puede borrarse después).
  Future<String> copiarImagen(String origen, String nombre) async {
    final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/etiquetas');
    await dir.create(recursive: true);
    final destino = '${dir.path}/$nombre.png';
    await File(origen).copy(destino);
    return destino;
  }
}
```

- [ ] **Step 4: Correr y ver que pasa**

Run: `flutter test test/ajustes_etiquetas_store_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/features/etiquetas/providers/ajustes_etiquetas_store.dart perfuteca_flutter/test/ajustes_etiquetas_store_test.dart
git commit -m "feat(flutter): store local de ajustes de etiquetas`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: Layout de líneas (puro)

El medidor devuelve el ancho del texto **a tamaño 1**, porque el ancho escala lineal con el tamaño. Cap height de Montserrat ≈ 0,70 del tamaño.

**Files:**
- Create: `perfuteca_flutter/lib/features/etiquetas/etiqueta_layout.dart`
- Test: `perfuteca_flutter/test/etiqueta_layout_test.dart`

- [ ] **Step 1: Test que falla**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_layout.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';

/// Medidor falso: cada carácter mide 0,7 a tamaño 1.
double medir(String t) => t.length * 0.7;

void main() {
  test('una línea corta queda limitada por el alto', () {
    final l = calcularLayout(const [LineaEtiqueta('YARA')], medir: medir);
    // alto 120 / 0,70 = 171 > tamMax 80 → 80; ancho 4*0,7*80 = 224 <= 240
    expect(l.single.tamano, 80);
  });

  test('línea larga queda limitada por el ancho', () {
    final l = calcularLayout(const [LineaEtiqueta('IRRESISTIBLE')], medir: medir);
    // 240 / (12*0,7) = 28,57 → bajando de a 0,5 desde 80: 28,5
    expect(l.single.tamano, 28.5);
  });

  test('línea chica mide 0,6 del tamaño base', () {
    final l = calcularLayout(
        const [LineaEtiqueta('SOLO ELLA'), LineaEtiqueta('EDP', chica: true)],
        medir: medir);
    expect(l[1].tamano, closeTo(l[0].tamano * 0.6, 0.001));
  });

  test('las líneas quedan centradas en el alto y en orden', () {
    final l = calcularLayout(
        const [LineaEtiqueta('MISS DIOR'), LineaEtiqueta('ESSENCE')],
        medir: medir);
    expect(l[0].baseline, lessThan(l[1].baseline));
    final arriba = l[0].baseline - l[0].tamano * 0.70;
    final abajo = kAltoNombre + kTopNombre - l[1].baseline;
    expect((arriba - kTopNombre - abajo).abs(), lessThan(0.01));
  });

  test('marca arriba: la primera línea llega a 1,25× si cabe a lo ancho', () {
    final l = calcularLayout(
        const [LineaEtiqueta('PRADA'), LineaEtiqueta('PARADOXE INTENSE')],
        medir: medir,
        marcaArriba: true);
    expect(l[0].tamano, closeTo(l[1].tamano * 1.25, 0.001));
  });

  test('lineasAutomaticas corta en 2 cuando da letra más grande', () {
    final ls = lineasAutomaticas(
        nombre: 'Eclaire Banoffi', marca: 'Lattafa', marcaArriba: false, medir: medir);
    expect(ls.map((e) => e.texto), ['ECLAIRE', 'BANOFFI']);
  });

  test('lineasAutomaticas con marca arriba pone la marca primero', () {
    final ls = lineasAutomaticas(
        nombre: 'Paradoxe Intense', marca: 'Prada', marcaArriba: true, medir: medir);
    expect(ls.first.texto, 'PRADA');
    expect(ls.length, inInclusiveRange(2, 3));
  });
}
```

- [ ] **Step 2: Correr y ver que falla**

Run: `flutter test test/etiqueta_layout_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implementar**

```dart
import 'package:perfuteca/models/etiqueta_ajuste.dart';

// Zona del nombre dentro de la etiqueta 472×136 (ver spec).
const double kXNombre = 142;
const double kAnchoNombre = 240; // 142 → 382
const double kTopNombre = 8;
const double kAltoNombre = 120; // 8 → 128
const double kCap = 0.70; // cap height / tamaño (Montserrat, mayúsculas)
const double kInterlineado = 0.18;
const double kFactorChica = 0.6;
const double kFactorMarcaMax = 1.25;
const double kTamMax = 80;

typedef MedirTexto = double Function(String texto); // ancho a tamaño 1

class LineaDibujada {
  const LineaDibujada(this.texto, this.tamano, this.baseline);
  final String texto;
  final double tamano;
  final double baseline; // y absoluta en la etiqueta
}

/// Tamaño base más grande (de a 0,5, desde [kTamMax]) en que todas las líneas
/// entran en la zona del nombre. Las `chica` usan 0,6× la base. Con
/// [marcaArriba], la línea 0 usa hasta 1,25× la base si cabe a lo ancho.
List<LineaDibujada> calcularLayout(
  List<LineaEtiqueta> lineas, {
  required MedirTexto medir,
  bool marcaArriba = false,
}) {
  if (lineas.isEmpty) return const [];
  final anchos = [for (final l in lineas) medir(l.texto)];

  List<double>? tamanos(double base) {
    final t = <double>[];
    for (var i = 0; i < lineas.length; i++) {
      double s;
      if (marcaArriba && i == 0) {
        final maxAncho = anchos[i] == 0 ? double.infinity : kAnchoNombre / anchos[i];
        s = (base * kFactorMarcaMax).clamp(0, maxAncho).toDouble();
        if (s < base && anchos[i] * base > kAnchoNombre) return null;
      } else {
        s = lineas[i].chica ? base * kFactorChica : base;
        if (anchos[i] * s > kAnchoNombre) return null;
      }
      t.add(s);
    }
    final alto = t.fold<double>(0, (a, s) => a + s * kCap) +
        base * kInterlineado * (t.length - 1);
    return alto <= kAltoNombre ? t : null;
  }

  var base = kTamMax;
  List<double>? t;
  while (base > 4 && (t = tamanos(base)) == null) {
    base -= 0.5;
  }
  t ??= List.filled(lineas.length, 4);

  final alto = t.fold<double>(0, (a, s) => a + s * kCap) +
      base * kInterlineado * (t.length - 1);
  var y = kTopNombre + (kAltoNombre - alto) / 2;
  final out = <LineaDibujada>[];
  for (var i = 0; i < lineas.length; i++) {
    y += t[i] * kCap;
    out.add(LineaDibujada(lineas[i].texto, t[i], y));
    y += base * kInterlineado;
  }
  return out;
}

/// Cortes automáticos del nombre en MAYÚSCULAS: 1 línea o el corte en 2 que
/// dé la letra más grande. Con [marcaArriba], la marca va como línea 0.
List<LineaEtiqueta> lineasAutomaticas({
  required String nombre,
  required String marca,
  required bool marcaArriba,
  required MedirTexto medir,
}) {
  final palabras = nombre.toUpperCase().trim().split(RegExp(r'\s+'));
  final opciones = <List<String>>[
    [palabras.join(' ')],
    for (var i = 1; i < palabras.length; i++)
      [palabras.sublist(0, i).join(' '), palabras.sublist(i).join(' ')],
  ];
  List<LineaEtiqueta> conMarca(List<String> ls) => [
        if (marcaArriba) LineaEtiqueta(marca.toUpperCase()),
        for (final l in ls) LineaEtiqueta(l),
      ];
  double tamanoNombre(List<LineaEtiqueta> ls) {
    final d = calcularLayout(ls, medir: medir, marcaArriba: marcaArriba);
    return d[marcaArriba ? 1 : 0].tamano;
  }

  var mejor = conMarca(opciones.first);
  var mejorTam = tamanoNombre(mejor);
  for (final o in opciones.skip(1)) {
    final c = conMarca(o);
    final t = tamanoNombre(c);
    if (t > mejorTam) {
      mejor = c;
      mejorTam = t;
    }
  }
  return mejor;
}
```

- [ ] **Step 4: Correr y ver que pasa**

Run: `flutter test test/etiqueta_layout_test.dart`
Expected: PASS. Si "ECLAIRE BANOFFI" queda en 1 línea, revisar la cuenta: 1 línea = 240/(15·0,7) = 22,8; 2 líneas → el ancho limita a 240/(7·0,7) = 48,9 y el alto a (120 − 0,18·s)/(2·0,7) ≈ 80, así que gana 48,5 → 2 líneas.

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/features/etiquetas/etiqueta_layout.dart perfuteca_flutter/test/etiqueta_layout_test.dart
git commit -m "feat(flutter): layout de líneas de etiqueta (puro)`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 8: Resolución de la fuente de la etiqueta (puro)

**Files:**
- Create: `perfuteca_flutter/lib/features/etiquetas/etiqueta_fuente.dart`
- Test: `perfuteca_flutter/test/etiqueta_fuente_test.dart`

- [ ] **Step 1: Test que falla**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:perfuteca/models/perfume.dart';

const yara = Perfume(idPerfume: '12.0', marca: 'Lattafa', nombre: 'Yara');

FuenteEtiqueta resolver({
  EtiquetaAjuste? ajuste,
  MarcaAjuste? marca,
  Set<String> canva = const {},
  Set<String> logos = const {},
  Map<String, bool> arribaPorDefecto = const {},
}) =>
    resolverFuente(
      perfume: yara,
      ajuste: ajuste,
      marcaAjuste: marca,
      canvaDisponibles: canva,
      logosDisponibles: logos,
      marcaArribaPorDefecto: arribaPorDefecto,
    );

void main() {
  test('imagen propia gana sobre Canva', () {
    final f = resolver(
        ajuste: const EtiquetaAjuste(imagenPropiaPath: '/p.png'), canva: {'12'});
    expect(f, isA<FuenteArchivo>());
    expect((f as FuenteArchivo).path, '/p.png');
  });

  test('Canva por id normalizado', () {
    final f = resolver(canva: {'12'});
    expect((f as FuenteAsset).asset, 'assets/etiquetas/canva/12.png');
  });

  test('sin Canva: generada con logo del asset y líneas del ajuste', () {
    final f = resolver(
      logos: {'lattafa'},
      ajuste: const EtiquetaAjuste(lineas: [LineaEtiqueta('YARA')]),
    ) as FuenteGenerada;
    expect(f.logo, const LogoAsset('assets/etiquetas/logos/lattafa.png'));
    expect(f.lineas!.single.texto, 'YARA');
    expect(f.marcaArriba, isFalse);
  });

  test('logo propio gana sobre el asset; sin ninguno, logo en texto', () {
    final propio = resolver(
      logos: {'lattafa'},
      marca: const MarcaAjuste(logoPropioPath: '/l.png'),
    ) as FuenteGenerada;
    expect(propio.logo, const LogoArchivo('/l.png'));
    final texto = resolver() as FuenteGenerada;
    expect(texto.logo, const LogoTexto('LATTAFA'));
    expect(texto.lineas, isNull); // automáticas
  });

  test('marca arriba: ajuste local > marcas.json > false', () {
    expect((resolver(arribaPorDefecto: {'lattafa': true}) as FuenteGenerada).marcaArriba, isTrue);
    expect(
        (resolver(
          arribaPorDefecto: {'lattafa': true},
          marca: const MarcaAjuste(marcaArriba: false),
        ) as FuenteGenerada)
            .marcaArriba,
        isFalse);
  });
}
```

- [ ] **Step 2: Correr y ver que falla**

Run: `flutter test test/etiqueta_fuente_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implementar**

```dart
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart'
    show normalizeId;
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:perfuteca/models/perfume.dart';

sealed class LogoFuente {
  const LogoFuente();
}

class LogoAsset extends LogoFuente {
  const LogoAsset(this.asset);
  final String asset;
  @override
  bool operator ==(Object o) => o is LogoAsset && o.asset == asset;
  @override
  int get hashCode => asset.hashCode;
}

class LogoArchivo extends LogoFuente {
  const LogoArchivo(this.path);
  final String path;
  @override
  bool operator ==(Object o) => o is LogoArchivo && o.path == path;
  @override
  int get hashCode => path.hashCode;
}

class LogoTexto extends LogoFuente {
  const LogoTexto(this.texto);
  final String texto;
  @override
  bool operator ==(Object o) => o is LogoTexto && o.texto == texto;
  @override
  int get hashCode => texto.hashCode;
}

/// De dónde sale la etiqueta de un perfume.
sealed class FuenteEtiqueta {
  const FuenteEtiqueta();
}

/// PNG cargado por la usuaria en el celular.
class FuenteArchivo extends FuenteEtiqueta {
  const FuenteArchivo(this.path);
  final String path;
}

/// Etiqueta Canva incluida en la app.
class FuenteAsset extends FuenteEtiqueta {
  const FuenteAsset(this.asset);
  final String asset;
}

/// Plantilla: logo + nombre + "Perfuteca".
class FuenteGenerada extends FuenteEtiqueta {
  const FuenteGenerada({
    required this.logo,
    required this.nombre,
    required this.marca,
    required this.marcaArriba,
    this.lineas,
  });
  final LogoFuente logo;
  final String nombre;
  final String marca;
  final bool marcaArriba;

  /// null = cortes automáticos (se calculan al dibujar, con el medidor real).
  final List<LineaEtiqueta>? lineas;
}

String assetCanva(String idNorm) => 'assets/etiquetas/canva/$idNorm.png';
String assetLogo(String slug) => 'assets/etiquetas/logos/$slug.png';

/// Orden: imagen propia > Canva > generada (ver spec §3).
FuenteEtiqueta resolverFuente({
  required Perfume perfume,
  required EtiquetaAjuste? ajuste,
  required MarcaAjuste? marcaAjuste,
  required Set<String> canvaDisponibles,
  required Set<String> logosDisponibles,
  required Map<String, bool> marcaArribaPorDefecto,
}) {
  final id = normalizeId(perfume.idPerfume);
  if (ajuste?.imagenPropiaPath != null) {
    return FuenteArchivo(ajuste!.imagenPropiaPath!);
  }
  final tieneLineas = ajuste != null && ajuste.lineas.isNotEmpty;
  if (canvaDisponibles.contains(id) && !tieneLineas) {
    return FuenteAsset(assetCanva(id));
  }
  final slug = slugMarca(perfume.marca);
  final LogoFuente logo = marcaAjuste?.logoPropioPath != null
      ? LogoArchivo(marcaAjuste!.logoPropioPath!)
      : logosDisponibles.contains(slug)
          ? LogoAsset(assetLogo(slug))
          : LogoTexto(perfume.marca.toUpperCase());
  return FuenteGenerada(
    logo: logo,
    nombre: perfume.nombre,
    marca: perfume.marca,
    marcaArriba:
        marcaAjuste?.marcaArriba ?? marcaArribaPorDefecto[slug] ?? false,
    lineas: tieneLineas ? ajuste!.lineas : null,
  );
}
```

Nota: si un perfume con Canva tiene líneas guardadas, gana la generada. Así funciona "Reemplazar por etiqueta generada" del editor (Task 14).

- [ ] **Step 4: Agregar test de ese caso y correr**

Agregar al final de `main()`:

```dart
  test('Canva + líneas guardadas → generada (reemplazo desde el editor)', () {
    final f = resolver(
        canva: {'12'}, ajuste: const EtiquetaAjuste(lineas: [LineaEtiqueta('YARA')]));
    expect(f, isA<FuenteGenerada>());
  });
```

Run: `flutter test test/etiqueta_fuente_test.dart`
Expected: PASS (6 tests).

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/features/etiquetas/etiqueta_fuente.dart perfuteca_flutter/test/etiqueta_fuente_test.dart
git commit -m "feat(flutter): resolución de la fuente de cada etiqueta`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 9: Renderer (dart:ui)

**Files:**
- Create: `perfuteca_flutter/lib/features/etiquetas/etiqueta_renderer.dart`
- Test: `perfuteca_flutter/test/etiqueta_renderer_test.dart`

- [ ] **Step 1: Test que falla**

```dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';

Future<ui.Image> imagenLisa(int w, int h, ui.Color c) async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = c);
  return rec.endRecording().toImage(w, h);
}

/// Cuenta píxeles negros (monocromo) dentro de [x0, x1).
int tinta(List<int> bits, int x0, int x1) {
  var n = 0;
  for (var y = 0; y < kAltoEtiqueta; y++) {
    for (var x = x0; x < x1; x++) {
      n += bits[y * kAnchoEtiqueta + x];
    }
  }
  return n;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = File('assets/fonts/Montserrat-ExtraBold.ttf').readAsBytesSync();
    await (FontLoader(kFuenteEtiqueta)
          ..addFont(Future.value(ByteData.view(font.buffer))))
        .load();
  });

  testWidgets('generada: 472×136 con tinta en logo, nombre y franja', (t) async {
    await t.runAsync(() async {
      final recursos = RecursosEtiqueta(
        franjaPerfuteca: await imagenLisa(86, 142, const ui.Color(0xFF000000)),
        cargarImagen: (_) async => imagenLisa(100, 100, const ui.Color(0xFF000000)),
      );
      final img = await renderEtiqueta(
        const FuenteGenerada(
          logo: LogoAsset('x'),
          nombre: 'Habik',
          marca: 'Lattafa',
          marcaArriba: false,
        ),
        recursos,
      );
      expect(img.width, kAnchoEtiqueta);
      expect(img.height, kAltoEtiqueta);
      final bits = await aMonocromo(img);
      expect(tinta(bits, 4, 137), greaterThan(1000)); // logo
      expect(tinta(bits, 142, 382), greaterThan(500)); // nombre
      expect(tinta(bits, 386, 472), greaterThan(1000)); // franja
    });
  });

  testWidgets('Canva: se escala a 472×136 llenando todo', (t) async {
    await t.runAsync(() async {
      final recursos = RecursosEtiqueta(
        franjaPerfuteca: await imagenLisa(86, 142, const ui.Color(0xFFFFFFFF)),
        cargarImagen: (_) async => imagenLisa(472, 142, const ui.Color(0xFF000000)),
      );
      final bits = await aMonocromo(
          await renderEtiqueta(const FuenteAsset('a.png'), recursos));
      expect(bits.every((b) => b == 1), isTrue);
    });
  });
}
```

- [ ] **Step 2: Correr y ver que falla**

Run: `flutter test test/etiqueta_renderer_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implementar**

```dart
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_layout.dart';

const int kAnchoEtiqueta = 472; // 40 mm a 300 dpi
const int kAltoEtiqueta = 136; // área imprimible D11_H (12 mm)
const String kFuenteEtiqueta = 'MontserratEtiqueta';
const int kUmbralNegro = 140; // probado en la D11_H con niim.blue

/// Imágenes que el renderer necesita. [cargarImagen] recibe un asset o una
/// ruta de archivo (según la fuente) y devuelve la imagen decodificada.
class RecursosEtiqueta {
  const RecursosEtiqueta({required this.franjaPerfuteca, required this.cargarImagen});
  final ui.Image franjaPerfuteca;
  final Future<ui.Image> Function(String assetORuta) cargarImagen;
}

/// Ancho del texto a tamaño 1 con la fuente real (se mide a 100 y se divide).
double medirTextoEtiqueta(String texto) {
  final tp = TextPainter(
    text: TextSpan(
        text: texto,
        style: const TextStyle(
            fontFamily: kFuenteEtiqueta, fontSize: 100, fontWeight: FontWeight.w800)),
    textDirection: TextDirection.ltr,
  )..layout();
  return tp.width / 100;
}

Future<ui.Image> renderEtiqueta(FuenteEtiqueta fuente, RecursosEtiqueta r) async {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  const todo = ui.Rect.fromLTWH(0, 0, kAnchoEtiqueta * 1.0, kAltoEtiqueta * 1.0);
  c.drawRect(todo, ui.Paint()..color = const ui.Color(0xFFFFFFFF));

  switch (fuente) {
    case FuenteArchivo(:final path):
      _dibujarLlenando(c, await r.cargarImagen(path), todo);
    case FuenteAsset(:final asset):
      _dibujarLlenando(c, await r.cargarImagen(asset), todo);
    case FuenteGenerada():
      await _dibujarGenerada(c, fuente, r);
  }
  return rec.endRecording().toImage(kAnchoEtiqueta, kAltoEtiqueta);
}

void _dibujarLlenando(ui.Canvas c, ui.Image img, ui.Rect destino) => c.drawImageRect(
      img,
      ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      destino,
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );

/// Encaja [img] en [caja] manteniendo proporción, centrada.
void _dibujarEncajando(ui.Canvas c, ui.Image img, ui.Rect caja) {
  final esc = [caja.width / img.width, caja.height / img.height].reduce((a, b) => a < b ? a : b);
  final w = img.width * esc, h = img.height * esc;
  _dibujarLlenando(
      c, img, ui.Rect.fromLTWH(caja.left + (caja.width - w) / 2, caja.top + (caja.height - h) / 2, w, h));
}

TextPainter _texto(String t, double tamano) => TextPainter(
      text: TextSpan(
          text: t,
          style: TextStyle(
              fontFamily: kFuenteEtiqueta,
              fontSize: tamano,
              fontWeight: FontWeight.w800,
              color: const ui.Color(0xFF000000),
              height: 1)),
      textDirection: TextDirection.ltr,
    )..layout();

Future<void> _dibujarGenerada(ui.Canvas c, FuenteGenerada f, RecursosEtiqueta r) async {
  // Logo (x 4–137, margen vertical 6)
  const cajaLogo = ui.Rect.fromLTRB(4, 6, 137, kAltoEtiqueta - 6.0);
  switch (f.logo) {
    case LogoAsset(:final asset):
      _dibujarEncajando(c, await r.cargarImagen(asset), cajaLogo);
    case LogoArchivo(:final path):
      _dibujarEncajando(c, await r.cargarImagen(path), cajaLogo);
    case LogoTexto(:final texto):
      final ancho = medirTextoEtiqueta(texto);
      final tam = (cajaLogo.width / (ancho == 0 ? 1 : ancho)).clamp(6.0, 22.0);
      final tp = _texto(texto, tam);
      tp.paint(c, ui.Offset(cajaLogo.center.dx - tp.width / 2, cajaLogo.center.dy - tp.height / 2));
  }

  // Franja "Perfuteca" (x 386–472, toda la altura)
  _dibujarLlenando(c, r.franjaPerfuteca,
      const ui.Rect.fromLTWH(386, 0, kAnchoEtiqueta - 386.0, kAltoEtiqueta * 1.0));

  // Nombre
  final lineas = f.lineas ??
      lineasAutomaticas(
          nombre: f.nombre, marca: f.marca, marcaArriba: f.marcaArriba, medir: medirTextoEtiqueta);
  final layout = calcularLayout(lineas, medir: medirTextoEtiqueta, marcaArriba: f.marcaArriba);
  const centroX = kXNombre + kAnchoNombre / 2;
  for (final l in layout) {
    final tp = _texto(l.texto, l.tamano);
    final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(c, ui.Offset(centroX - tp.width / 2, l.baseline - base));
  }
}

/// Bits fila por fila (1 = negro), 472×136, con el umbral probado en la D11_H.
Future<List<int>> aMonocromo(ui.Image img) async {
  final data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final px = data.buffer.asUint8List();
  final out = List<int>.filled(img.width * img.height, 0);
  for (var i = 0; i < out.length; i++) {
    final r = px[i * 4], g = px[i * 4 + 1], b = px[i * 4 + 2], a = px[i * 4 + 3];
    if (a < 128) continue; // transparente = blanco
    out[i] = (r * 299 + g * 587 + b * 114) ~/ 1000 < kUmbralNegro ? 1 : 0;
  }
  return out;
}

Future<Uint8List> aPng(ui.Image img) async =>
    (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
```

- [ ] **Step 4: Correr y ver que pasa**

Run: `flutter test test/etiqueta_renderer_test.dart`
Expected: PASS. Si falla solo la tinta del nombre, revisar que el `FontLoader` del test cargó el `.ttf`: sin la fuente, Flutter usa Ahem y los bloques igual dan tinta, así que un fallo ahí indica que el layout dejó el nombre fuera de la zona.

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/features/etiquetas/etiqueta_renderer.dart perfuteca_flutter/test/etiqueta_renderer_test.dart
git commit -m "feat(flutter): renderer de etiquetas 472x136 + monocromo`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 10: Codificación para la D11_H (rotación, puro)

La D11_H imprime con dirección "izquierda": el cabezal (142 px) corre a lo largo de los 136 px de alto de la etiqueta. Se sigue a niimbluelib (`ImageEncoder.isPixelNonWhite` con `printDirection === "left"`): `cols = alto`, `rows = ancho` y el píxel de salida `(row, col)` sale de la fuente en `(x = row, y = alto - 1 - col)`.

**Files:**
- Create: `perfuteca_flutter/lib/features/etiquetas/impresion/codificar_d11h.dart`
- Test: `perfuteca_flutter/test/codificar_d11h_test.dart`

- [ ] **Step 1: Test que falla**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/impresion/codificar_d11h.dart';

void main() {
  test('rotación "left": fila = x de la etiqueta, col = alto-1-y', () {
    // Etiqueta 3×2:  a b c / d e f  (marcamos solo "c": x=2, y=0)
    final bits = [0, 0, 1, 0, 0, 0];
    final r = rotarParaD11H(bits, ancho: 3, alto: 2);
    expect(r.length, 3); // rows = ancho
    expect(r.first.length, 2); // cols = alto
    // c (x=2,y=0) → row 2, col alto-1-0 = 1
    expect(r[2][1], 1);
    expect(r.expand((f) => f).where((b) => b == 1).length, 1);
  });
}
```

- [ ] **Step 2: Correr y ver que falla**

Run: `flutter test test/codificar_d11h_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implementar**

```dart
/// Pasa la etiqueta (bits fila por fila, [ancho]×[alto]) a la orientación del
/// cabezal de la D11_H (dirección "left", como niimbluelib): una fila por cada
/// x de la etiqueta y una columna por cada y, invertida.
///
/// Si en la prueba real la etiqueta sale espejada o al revés, cambiar SOLO
/// esta función (p. ej. `y = col` en vez de `alto - 1 - col`).
List<List<int>> rotarParaD11H(List<int> bits, {required int ancho, required int alto}) => [
      for (var row = 0; row < ancho; row++)
        [
          for (var col = 0; col < alto; col++) bits[(alto - 1 - col) * ancho + row],
        ],
    ];
```

- [ ] **Step 4: Correr y ver que pasa**

Run: `flutter test test/codificar_d11h_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```powershell
git add perfuteca_flutter/lib/features/etiquetas/impresion/codificar_d11h.dart perfuteca_flutter/test/codificar_d11h_test.dart
git commit -m "feat(flutter): rotación de etiqueta para el cabezal de la D11_H`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 11: Interfaz de impresora + controller con progreso y reintento

**Files:**
- Create: `perfuteca_flutter/lib/features/etiquetas/impresion/impresora_etiquetas.dart`
- Create: `perfuteca_flutter/lib/features/etiquetas/impresion/impresion_controller.dart`
- Test: `perfuteca_flutter/test/impresion_controller_test.dart`

- [ ] **Step 1: Test que falla**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';

class ImpresoraFalsa implements ImpresoraEtiquetas {
  ImpresoraFalsa({this.fallaEn});
  int? fallaEn; // índice global que falla una vez
  final impresas = <int>[];
  int conexiones = 0;

  @override
  Future<void> conectar() async => conexiones++;
  @override
  Future<void> imprimirUna(EtiquetaBits e) async {
    if (e.indice == fallaEn) {
      fallaEn = null;
      throw const ImpresoraException('Sin etiquetas');
    }
    impresas.add(e.indice);
  }

  @override
  Future<void> desconectar() async {}
}

List<EtiquetaBits> lote(int n) =>
    [for (var i = 0; i < n; i++) EtiquetaBits(indice: i, bits: const [], ancho: 0, alto: 0)];

void main() {
  test('imprime todas y termina', () async {
    final imp = ImpresoraFalsa();
    final c = ImpresionController(imp);
    await c.imprimir(lote(3));
    expect(imp.impresas, [0, 1, 2]);
    expect(c.state.fase, FaseImpresion.terminada);
    expect(c.state.hechas, 3);
  });

  test('si falla la 3, se detiene y reintentar sigue desde la 3', () async {
    final imp = ImpresoraFalsa(fallaEn: 2);
    final c = ImpresionController(imp);
    await c.imprimir(lote(5));
    expect(c.state.fase, FaseImpresion.error);
    expect(c.state.fallaEn, 2);
    expect(c.state.mensaje, 'Sin etiquetas');
    expect(imp.impresas, [0, 1]);

    await c.reintentar();
    expect(imp.impresas, [0, 1, 2, 3, 4]);
    expect(c.state.fase, FaseImpresion.terminada);
  });

  test('error al conectar → fase error sin imprimir nada', () async {
    final c = ImpresionController(_NoConecta());
    await c.imprimir(lote(2));
    expect(c.state.fase, FaseImpresion.error);
    expect(c.state.fallaEn, 0);
  });
}

class _NoConecta extends ImpresoraFalsa {
  @override
  Future<void> conectar() async =>
      throw const ImpresoraException('No encontré la impresora');
}
```

- [ ] **Step 2: Correr y ver que falla**

Run: `flutter test test/impresion_controller_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implementar la interfaz**

`impresora_etiquetas.dart`:

```dart
/// Una etiqueta lista para imprimir: bits fila por fila (1 = negro).
class EtiquetaBits {
  const EtiquetaBits({
    required this.indice,
    required this.bits,
    required this.ancho,
    required this.alto,
  });

  /// Posición en el lote (0-based): para reintentar desde la que falló.
  final int indice;
  final List<int> bits;
  final int ancho;
  final int alto;
}

/// Error con mensaje para mostrar tal cual a la usuaria.
class ImpresoraException implements Exception {
  const ImpresoraException(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}

/// La app no depende de la librería Niimbot: solo de esto.
abstract class ImpresoraEtiquetas {
  Future<void> conectar();
  Future<void> imprimirUna(EtiquetaBits etiqueta);
  Future<void> desconectar();
}
```

- [ ] **Step 4: Implementar el controller**

`impresion_controller.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';

enum FaseImpresion { inactiva, conectando, imprimiendo, terminada, error }

class EstadoImpresion {
  const EstadoImpresion({
    this.fase = FaseImpresion.inactiva,
    this.hechas = 0,
    this.total = 0,
    this.mensaje,
    this.fallaEn,
  });
  final FaseImpresion fase;
  final int hechas;
  final int total;
  final String? mensaje;

  /// Índice (0-based) de la etiqueta que falló; "Reintentar desde la N+1".
  final int? fallaEn;

  EstadoImpresion copyWith({
    FaseImpresion? fase,
    int? hechas,
    int? total,
    String? mensaje,
    int? fallaEn,
  }) =>
      EstadoImpresion(
        fase: fase ?? this.fase,
        hechas: hechas ?? this.hechas,
        total: total ?? this.total,
        mensaje: mensaje,
        fallaEn: fallaEn,
      );
}

class ImpresionController extends StateNotifier<EstadoImpresion> {
  ImpresionController(this._impresora) : super(const EstadoImpresion());
  final ImpresoraEtiquetas _impresora;
  List<EtiquetaBits> _lote = const [];

  Future<void> imprimir(List<EtiquetaBits> lote) async {
    _lote = lote;
    await _desde(0);
  }

  Future<void> reintentar() async => _desde(state.fallaEn ?? 0);

  Future<void> _desde(int inicio) async {
    state = EstadoImpresion(
        fase: FaseImpresion.conectando, hechas: inicio, total: _lote.length);
    try {
      await _impresora.conectar();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(fase: FaseImpresion.error, mensaje: _msg(e), fallaEn: inicio);
      return;
    }
    for (var i = inicio; i < _lote.length; i++) {
      if (!mounted) return;
      state = state.copyWith(fase: FaseImpresion.imprimiendo, hechas: i);
      try {
        await _impresora.imprimirUna(_lote[i]);
      } catch (e) {
        if (!mounted) return;
        state = state.copyWith(fase: FaseImpresion.error, hechas: i, mensaje: _msg(e), fallaEn: i);
        return;
      }
    }
    if (!mounted) return;
    state = state.copyWith(fase: FaseImpresion.terminada, hechas: _lote.length);
  }

  String _msg(Object e) =>
      e is ImpresoraException ? e.mensaje : 'No se pudo imprimir: $e';
}
```

- [ ] **Step 5: Correr y ver que pasa**

Run: `flutter test test/impresion_controller_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 6: Commit**

```powershell
git add perfuteca_flutter/lib/features/etiquetas/impresion/impresora_etiquetas.dart perfuteca_flutter/lib/features/etiquetas/impresion/impresion_controller.dart perfuteca_flutter/test/impresion_controller_test.dart
git commit -m "feat(flutter): interfaz de impresora y controller con reintento`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 12: `NiimbotImpresora` (BLE real)

No tiene test automático: depende del hardware. Se verifica en el Task 18 con la impresora.

**Files:**
- Create: `perfuteca_flutter/lib/features/etiquetas/impresion/niimbot_impresora.dart`

- [ ] **Step 1: Implementar**

```dart
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:niim_blue_flutter/niim_blue_flutter.dart';
import 'package:perfuteca/features/etiquetas/impresion/codificar_d11h.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D11_H por BLE con niim_blue_flutter. Config probada con niim.blue el
/// 2027-01-01: tarea D110M_V4, densidad 3, etiqueta con espacios.
class NiimbotImpresora implements ImpresoraEtiquetas {
  static const _kDispositivo = 'niimbot_dispositivo';
  static const _opciones = PrintOptions(
    totalPages: 1,
    density: 3,
    labelType: LabelType.withGaps,
    statusPollIntervalMs: 100,
    statusTimeoutMs: 15000,
  );

  NiimbotBluetoothClient? _cliente;

  @override
  Future<void> conectar() async {
    if (_cliente?.isConnected() ?? false) return;

    final permisos = await [Permission.bluetoothScan, Permission.bluetoothConnect].request();
    if (permisos.values.any((s) => !s.isGranted)) {
      throw const ImpresoraException(
          'Falta el permiso de Bluetooth. Actívalo en Ajustes → Apps → Perfuteca.');
    }
    if (await FlutterBluePlus.adapterState.first != BluetoothAdapterState.on) {
      throw const ImpresoraException('El Bluetooth está apagado. Enciéndelo y reintenta.');
    }

    final prefs = await SharedPreferences.getInstance();
    final guardado = prefs.getString(_kDispositivo);
    if (guardado != null && await _intentar(BluetoothDevice.fromId(guardado))) return;

    final encontrados = await NiimbotBluetoothClient.listDevices(timeout: const Duration(seconds: 4));
    final d11 = encontrados.where((d) => d.platformName.toUpperCase().startsWith('D11'));
    for (final d in d11) {
      if (await _intentar(d)) {
        await prefs.setString(_kDispositivo, d.remoteId.str);
        return;
      }
    }
    throw const ImpresoraException(
        'No encontré la impresora. Revisa que esté encendida y cierra la app de Niimbot '
        '(la impresora acepta una sola conexión).');
  }

  Future<bool> _intentar(BluetoothDevice d) async {
    try {
      final c = NiimbotBluetoothClient()..setDevice(d);
      await c.connect();
      _cliente = c;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> imprimirUna(EtiquetaBits e) async {
    final c = _cliente;
    if (c == null || !c.isConnected()) {
      throw const ImpresoraException('Se perdió la conexión con la impresora.');
    }
    final filas = rotarParaD11H(e.bits, ancho: e.ancho, alto: e.alto);
    final pagina = PrintPage(e.alto, e.ancho)..pixels = filas;

    c.stopHeartbeat();
    c.packetIntervalMs = 0;
    try {
      final tarea = c.createPrintTask(_opciones) ??
          c.abstraction.newPrintTask(PrintTaskName.d110mV4, _opciones);
      await tarea.printInit();
      await tarea.printPage(pagina.toEncodedImage(), 1);
      await tarea.waitForFinished();
      await tarea.printEnd();
    } catch (err) {
      throw ImpresoraException(_traducir(err));
    } finally {
      c.startHeartbeat();
    }
  }

  String _traducir(Object err) {
    final s = err.toString().toLowerCase();
    if (s.contains('timeout')) return 'La impresora no respondió a tiempo. Revisa que tenga etiquetas y la tapa cerrada.';
    if (s.contains('disconnect')) return 'Se perdió la conexión con la impresora.';
    return 'Error de la impresora: $err';
  }

  @override
  Future<void> desconectar() async {
    final c = _cliente;
    _cliente = null;
    if (c == null) return;
    try {
      await c.disconnect();
    } catch (_) {}
  }
}
```

- [ ] **Step 2: Verificar que compila**

Run: `flutter analyze lib/features/etiquetas`
Expected: sin errores. Si `PrintPage.pixels` no acepta la asignación (es `late List<List<int>>`, debería), usar `for (var r...) pagina.pixels[r] = filas[r];`.

- [ ] **Step 3: Commit**

```powershell
git add perfuteca_flutter/lib/features/etiquetas/impresion/niimbot_impresora.dart
git commit -m "feat(flutter): impresora Niimbot D11_H por BLE`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 13: Providers + perfumes por pedido

**Files:**
- Create: `perfuteca_flutter/lib/features/etiquetas/etiquetas_orden.dart`
- Create: `perfuteca_flutter/lib/features/etiquetas/providers/etiquetas_provider.dart`
- Test: `perfuteca_flutter/test/etiquetas_orden_test.dart`

- [ ] **Step 1: Test que falla (perfumes de un pedido)**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/models/venta.dart';

void main() {
  test('una etiqueta por frasco; los que no están en el catálogo se cuentan aparte', () {
    const yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');
    final orden = OrdenAgrupada(idCompra: 'C1', items: const [
      VentaResponse(idCompra: 'C1', idPerfume: '12.0', mlVendido: 5),
      VentaResponse(idCompra: 'C1', idPerfume: '12', mlVendido: 10),
      VentaResponse(idCompra: 'C1', idPerfume: '999', mlVendido: 5),
    ]);
    final r = perfumesParaEtiquetas(orden, {'12': yara});
    expect(r.perfumes, [yara, yara]);
    expect(r.sinCatalogo, 1);
  });
}
```

- [ ] **Step 2: Correr y ver que falla**

Run: `flutter test test/etiquetas_orden_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implementar `etiquetas_orden.dart`**

```dart
import 'package:perfuteca/models/orden_agrupada.dart';
import 'package:perfuteca/models/perfume.dart';

/// Un perfume por frasco (cada fila de venta es un frasco). Los ítems cuyo
/// perfume no está en el catálogo no tienen etiqueta: se cuentan para avisar.
({List<Perfume> perfumes, int sinCatalogo}) perfumesParaEtiquetas(
  OrdenAgrupada orden,
  Map<String, Perfume> perfumesMap,
) {
  final perfumes = <Perfume>[];
  var sin = 0;
  for (final e in orden.itemsConNormId) {
    final p = perfumeDeItem(e, perfumesMap);
    if (p == null) {
      sin++;
    } else {
      perfumes.add(p);
    }
  }
  return (perfumes: perfumes, sinCatalogo: sin);
}
```

- [ ] **Step 4: Correr y ver que pasa**

Run: `flutter test test/etiquetas_orden_test.dart`
Expected: PASS.

- [ ] **Step 5: Implementar `etiquetas_provider.dart`**

```dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart'
    show normalizeId;
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/impresion/niimbot_impresora.dart';
import 'package:perfuteca/features/etiquetas/providers/ajustes_etiquetas_store.dart';
import 'package:perfuteca/models/perfume.dart';

final ajustesEtiquetasStoreProvider =
    Provider<AjustesEtiquetasStore>((ref) => AjustesEtiquetasStore());

/// Sube cada vez que se guarda un ajuste: invalida fuentes e imágenes.
final ajustesEtiquetasVersionProvider = StateProvider<int>((ref) => 0);

/// Lo que viene en el APK: ids con Canva, slugs con logo, marcas.json.
class CatalogoAssetsEtiquetas {
  const CatalogoAssetsEtiquetas(this.canva, this.logos, this.marcaArriba);
  final Set<String> canva;
  final Set<String> logos;
  final Map<String, bool> marcaArriba;
}

final catalogoAssetsEtiquetasProvider = FutureProvider<CatalogoAssetsEtiquetas>((ref) async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final assets = manifest.listAssets();
  Set<String> nombres(String carpeta) => {
        for (final a in assets)
          if (a.startsWith(carpeta) && a.endsWith('.png'))
            a.substring(carpeta.length, a.length - 4),
      };
  final json = jsonDecode(await rootBundle.loadString('assets/etiquetas/marcas.json'))
      as Map<String, dynamic>;
  return CatalogoAssetsEtiquetas(
    nombres('assets/etiquetas/canva/'),
    nombres('assets/etiquetas/logos/'),
    {for (final e in json.entries) e.key: (e.value as Map)['marcaArriba'] == true},
  );
});

Future<ui.Image> _decodificar(Uint8List bytes) async =>
    (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;

Future<ui.Image> cargarImagenEtiqueta(String assetORuta) async =>
    _decodificar(assetORuta.startsWith('assets/')
        ? (await rootBundle.load(assetORuta)).buffer.asUint8List()
        : await File(assetORuta).readAsBytes());

final recursosEtiquetaProvider = FutureProvider<RecursosEtiqueta>((ref) async =>
    RecursosEtiqueta(
      franjaPerfuteca: await cargarImagenEtiqueta('assets/etiquetas/perfuteca.png'),
      cargarImagen: cargarImagenEtiqueta,
    ));

final fuenteEtiquetaProvider =
    FutureProvider.family<FuenteEtiqueta, Perfume>((ref, perfume) async {
  ref.watch(ajustesEtiquetasVersionProvider);
  final assets = await ref.watch(catalogoAssetsEtiquetasProvider.future);
  final store = ref.read(ajustesEtiquetasStoreProvider);
  return resolverFuente(
    perfume: perfume,
    ajuste: await store.perfume(normalizeId(perfume.idPerfume)),
    marcaAjuste: await store.marca(slugMarca(perfume.marca)),
    canvaDisponibles: assets.canva,
    logosDisponibles: assets.logos,
    marcaArribaPorDefecto: assets.marcaArriba,
  );
});

final etiquetaImagenProvider =
    FutureProvider.family<ui.Image, Perfume>((ref, perfume) async {
  final fuente = await ref.watch(fuenteEtiquetaProvider(perfume).future);
  final recursos = await ref.watch(recursosEtiquetaProvider.future);
  return renderEtiqueta(fuente, recursos);
});

/// Una sola instancia: la conexión BLE se reusa entre lotes.
final impresoraEtiquetasProvider = Provider<ImpresoraEtiquetas>((ref) {
  final imp = NiimbotImpresora();
  ref.onDispose(imp.desconectar);
  return imp;
});

final impresionControllerProvider =
    StateNotifierProvider.autoDispose<ImpresionController, EstadoImpresion>(
        (ref) => ImpresionController(ref.watch(impresoraEtiquetasProvider)));
```

- [ ] **Step 6: Verificar y commit**

Run: `flutter analyze lib/features/etiquetas && flutter test test/etiquetas_orden_test.dart`
Expected: sin errores; PASS.

```powershell
git add perfuteca_flutter/lib/features/etiquetas/etiquetas_orden.dart perfuteca_flutter/lib/features/etiquetas/providers/etiquetas_provider.dart perfuteca_flutter/test/etiquetas_orden_test.dart
git commit -m "feat(flutter): providers de etiquetas y perfumes por pedido`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 14: `EtiquetasScreen` y `EditorEtiquetaScreen`

**Files:**
- Create: `perfuteca_flutter/lib/features/etiquetas/screens/etiquetas_screen.dart`
- Create: `perfuteca_flutter/lib/features/etiquetas/screens/editor_etiqueta_screen.dart`
- Test: `perfuteca_flutter/test/etiquetas_screen_test.dart`

- [ ] **Step 1: Test que falla**

```dart
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/screens/etiquetas_screen.dart';
import 'package:perfuteca/models/perfume.dart';

class _Imp implements ImpresoraEtiquetas {
  final impresas = <int>[];
  @override
  Future<void> conectar() async {}
  @override
  Future<void> imprimirUna(EtiquetaBits e) async => impresas.add(e.indice);
  @override
  Future<void> desconectar() async {}
}

Future<ui.Image> _blanca() async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(const ui.Rect.fromLTWH(0, 0, 472, 136),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  return rec.endRecording().toImage(472, 136);
}

void main() {
  const yara = Perfume(idPerfume: '12', marca: 'Lattafa', nombre: 'Yara');
  const habik = Perfume(idPerfume: '13', marca: 'Lattafa', nombre: 'Habik');

  testWidgets('desmarcar una etiqueta baja el conteo e imprime solo las marcadas', (t) async {
    final imp = _Imp();
    final img = await t.runAsync(_blanca);
    await t.pumpWidget(ProviderScope(
      overrides: [
        etiquetaImagenProvider.overrideWith((ref, p) async => img!),
        impresionControllerProvider.overrideWith((ref) => ImpresionController(imp)),
      ],
      child: const MaterialApp(home: EtiquetasScreen(perfumes: [yara, habik, yara])),
    ));
    await t.pumpAndSettle();
    expect(find.text('Imprimir (3)'), findsOneWidget);

    await t.tap(find.byType(Checkbox).at(1)); // quita Habik
    await t.pump();
    expect(find.text('Imprimir (2)'), findsOneWidget);

    await t.runAsync(() async {
      await t.tap(find.text('Imprimir (2)'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pump();
    expect(imp.impresas.length, 2);
  });
}
```

- [ ] **Step 2: Correr y ver que falla**

Run: `flutter test test/etiquetas_screen_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implementar `EtiquetasScreen`**

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresion_controller.dart';
import 'package:perfuteca/features/etiquetas/impresion/impresora_etiquetas.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/features/etiquetas/screens/editor_etiqueta_screen.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Vista previa e impresión de un lote: una etiqueta por frasco.
class EtiquetasScreen extends ConsumerStatefulWidget {
  const EtiquetasScreen({super.key, required this.perfumes, this.sinCatalogo = 0});
  final List<Perfume> perfumes;
  final int sinCatalogo;

  @override
  ConsumerState<EtiquetasScreen> createState() => _EtiquetasScreenState();
}

class _EtiquetasScreenState extends ConsumerState<EtiquetasScreen> {
  late final Set<int> _incluidas = {for (var i = 0; i < widget.perfumes.length; i++) i};
  int _copias = 1;

  bool get _unaSola => widget.perfumes.length == 1;

  List<Perfume> get _aImprimir => [
        for (var i = 0; i < widget.perfumes.length; i++)
          if (_incluidas.contains(i))
            for (var c = 0; c < (_unaSola ? _copias : 1); c++) widget.perfumes[i],
      ];

  Future<List<EtiquetaBits>> _bits() async {
    final lista = _aImprimir;
    return [
      for (var i = 0; i < lista.length; i++)
        EtiquetaBits(
          indice: i,
          bits: await aMonocromo(await ref.read(etiquetaImagenProvider(lista[i]).future)),
          ancho: kAnchoEtiqueta,
          alto: kAltoEtiqueta,
        ),
    ];
  }

  Future<void> _imprimir() async {
    final bits = await _bits();
    if (!mounted) return;
    await ref.read(impresionControllerProvider.notifier).imprimir(bits);
  }

  Future<void> _guardarImagenes() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final lista = _aImprimir;
      for (var i = 0; i < lista.length; i++) {
        final png = await aPng(await ref.read(etiquetaImagenProvider(lista[i]).future));
        await Gal.putImageBytes(png,
            album: 'Etiquetas Perfuteca', name: 'etiqueta_${lista[i].nombre}_$i');
      }
      messenger.showSnackBar(
          SnackBar(content: Text('${lista.length} imágenes en "Etiquetas Perfuteca"')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudieron guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(impresionControllerProvider);
    final ocupado = estado.fase == FaseImpresion.conectando ||
        estado.fase == FaseImpresion.imprimiendo;
    final n = _aImprimir.length;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: const Text('Etiquetas'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (_) => _guardarImagenes(),
            itemBuilder: (_) =>
                const [PopupMenuItem(value: 'g', child: Text('Guardar imágenes'))],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          if (widget.sinCatalogo > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Text(
                '${widget.sinCatalogo} frasco(s) sin perfume en el catálogo: sin etiqueta.',
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.warning),
              ),
            ),
          for (var i = 0; i < widget.perfumes.length; i++)
            _FilaEtiqueta(
              perfume: widget.perfumes[i],
              incluida: _incluidas.contains(i),
              onIncluir: ocupado
                  ? null
                  : (v) => setState(() => v ? _incluidas.add(i) : _incluidas.remove(i)),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _EstadoImpresion(estado: estado),
              if (_unaSola)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                        onPressed: _copias > 1 ? () => setState(() => _copias--) : null,
                        icon: const Icon(Icons.remove_circle_outline)),
                    Text('$_copias copia${_copias == 1 ? '' : 's'}',
                        style: AppTextStyles.body),
                    IconButton(
                        onPressed: () => setState(() => _copias++),
                        icon: const Icon(Icons.add_circle_outline)),
                  ],
                ),
              SizedBox(
                width: double.infinity,
                child: estado.fase == FaseImpresion.error
                    ? FilledButton.icon(
                        onPressed: () =>
                            ref.read(impresionControllerProvider.notifier).reintentar(),
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text('Reintentar desde la ${(estado.fallaEn ?? 0) + 1}'),
                      )
                    : FilledButton.icon(
                        onPressed: ocupado || n == 0 ? null : _imprimir,
                        icon: const Icon(Icons.print_rounded),
                        label: Text('Imprimir ($n)'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilaEtiqueta extends ConsumerWidget {
  const _FilaEtiqueta({required this.perfume, required this.incluida, required this.onIncluir});
  final Perfume perfume;
  final bool incluida;
  final ValueChanged<bool>? onIncluir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final img = ref.watch(etiquetaImagenProvider(perfume));
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        children: [
          Checkbox(value: incluida, onChanged: onIncluir == null ? null : (v) => onIncluir!(v ?? false)),
          Expanded(
            child: AspectRatio(
              aspectRatio: kAnchoEtiqueta / kAltoEtiqueta,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: AppColors.primaryLight),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                ),
                child: img.when(
                  data: (i) => RawImage(image: i, fit: BoxFit.contain),
                  loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  error: (e, _) => Center(child: Text('Error: $e', style: AppTextStyles.bodySmall)),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Editar',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => EditorEtiquetaScreen(perfume: perfume))),
          ),
        ],
      ),
    );
  }
}

class _EstadoImpresion extends StatelessWidget {
  const _EstadoImpresion({required this.estado});
  final EstadoImpresion estado;

  @override
  Widget build(BuildContext context) {
    final (texto, color) = switch (estado.fase) {
      FaseImpresion.inactiva => (null, null),
      FaseImpresion.conectando => ('Conectando con la impresora…', AppColors.textSecondary),
      FaseImpresion.imprimiendo =>
        ('Imprimiendo ${estado.hechas + 1} de ${estado.total}…', AppColors.textSecondary),
      FaseImpresion.terminada => ('Listo: ${estado.total} impresas', AppColors.success),
      FaseImpresion.error => (estado.mensaje, AppColors.error),
    };
    if (texto == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text(texto, style: AppTextStyles.body.copyWith(color: color), textAlign: TextAlign.center),
    );
  }
}
```

Nota: si `AppColors.warning`, `AppColors.success` o `AppTextStyles.bodySmall`/`body` no existen con ese nombre, usar los equivalentes de `lib/theme/app_colors.dart` y `app_text_styles.dart` (revisar con `grep -n "static const" lib/theme/app_colors.dart`). Nunca hardcodear colores.

- [ ] **Step 4: Implementar `EditorEtiquetaScreen`**

```dart
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:perfuteca/features/catalogo/providers/catalogo_provider.dart'
    show normalizeId;
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_renderer.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
import 'package:perfuteca/models/perfume.dart';
import 'package:perfuteca/theme/app_colors.dart';
import 'package:perfuteca/theme/app_spacing.dart';
import 'package:perfuteca/theme/app_text_styles.dart';

/// Editar las líneas de una etiqueta generada, usar una imagen propia o volver
/// a la original (Canva o automática).
class EditorEtiquetaScreen extends ConsumerStatefulWidget {
  const EditorEtiquetaScreen({super.key, required this.perfume});
  final Perfume perfume;

  @override
  ConsumerState<EditorEtiquetaScreen> createState() => _EditorState();
}

class _EditorState extends ConsumerState<EditorEtiquetaScreen> {
  List<TextEditingController> _textos = [];
  List<bool> _chicas = [];
  FuenteEtiqueta? _original;
  ui.Image? _vista;

  String get _id => normalizeId(widget.perfume.idPerfume);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final fuente = await ref.read(fuenteEtiquetaProvider(widget.perfume).future);
    List<LineaEtiqueta> lineas;
    if (fuente is FuenteGenerada) {
      lineas = fuente.lineas ??
          lineasAutomaticasDe(fuente);
    } else {
      lineas = [LineaEtiqueta(widget.perfume.nombre.toUpperCase())];
    }
    if (!mounted) return;
    setState(() {
      _original = fuente;
      _textos = [for (final l in lineas) TextEditingController(text: l.texto)];
      _chicas = [for (final l in lineas) l.chica];
    });
    await _refrescar(usarOriginal: fuente is! FuenteGenerada);
  }

  List<LineaEtiqueta> get _lineas => [
        for (var i = 0; i < _textos.length; i++)
          if (_textos[i].text.trim().isNotEmpty)
            LineaEtiqueta(_textos[i].text.trim().toUpperCase(), chica: _chicas[i]),
      ];

  Future<FuenteGenerada> _generada() async {
    final base = await ref.read(fuenteEtiquetaProvider(widget.perfume).future);
    final assets = await ref.read(catalogoAssetsEtiquetasProvider.future);
    final gen = base is FuenteGenerada
        ? base
        : resolverFuente(
            perfume: widget.perfume,
            ajuste: EtiquetaAjuste(lineas: _lineas),
            marcaAjuste: null,
            canvaDisponibles: const {},
            logosDisponibles: assets.logos,
            marcaArribaPorDefecto: assets.marcaArriba,
          ) as FuenteGenerada;
    return FuenteGenerada(
        logo: gen.logo,
        nombre: gen.nombre,
        marca: gen.marca,
        marcaArriba: gen.marcaArriba,
        lineas: _lineas);
  }

  Future<void> _refrescar({bool usarOriginal = false}) async {
    final recursos = await ref.read(recursosEtiquetaProvider.future);
    final fuente = usarOriginal && _original != null ? _original! : await _generada();
    final img = await renderEtiqueta(fuente, recursos);
    if (!mounted) return;
    setState(() => _vista = img);
  }

  Future<void> _guardarYSalir(Future<void> Function() accion) async {
    await accion();
    ref.read(ajustesEtiquetasVersionProvider.notifier).state++;
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _usarImagenPropia() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null) return;
    final store = ref.read(ajustesEtiquetasStoreProvider);
    await _guardarYSalir(() async {
      final ruta = await store.copiarImagen(x.path, 'perfume_$_id');
      await store.guardarPerfume(_id, EtiquetaAjuste(imagenPropiaPath: ruta));
    });
  }

  @override
  void dispose() {
    for (final c in _textos) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.read(ajustesEtiquetasStoreProvider);
    final esCanva = _original is FuenteAsset || _original is FuenteArchivo;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(backgroundColor: AppColors.surface, title: Text(widget.perfume.nombre)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          AspectRatio(
            aspectRatio: kAnchoEtiqueta / kAltoEtiqueta,
            child: DecoratedBox(
              decoration: BoxDecoration(
                  color: Colors.white, border: Border.all(color: AppColors.primaryLight)),
              child: _vista == null
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                  : RawImage(image: _vista, fit: BoxFit.contain),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (esCanva)
            Text('Esta etiqueta es tu diseño de Canva (o una imagen propia). '
                'Si editas las líneas, se reemplaza por una generada.',
                style: AppTextStyles.bodySmall),
          for (var i = 0; i < _textos.length; i++)
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _textos[i],
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(labelText: 'Línea ${i + 1}'),
                  onChanged: (_) => _refrescar(),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text('Chica', style: AppTextStyles.bodySmall),
              Switch(
                value: _chicas[i],
                onChanged: (v) {
                  setState(() => _chicas[i] = v);
                  _refrescar();
                },
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: _textos.length == 1
                    ? null
                    : () {
                        setState(() {
                          _textos.removeAt(i).dispose();
                          _chicas.removeAt(i);
                        });
                        _refrescar();
                      },
              ),
            ]),
          if (_textos.length < 3)
            TextButton.icon(
              onPressed: () => setState(() {
                _textos.add(TextEditingController());
                _chicas.add(false);
              }),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Agregar línea'),
            ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            onPressed: () => _guardarYSalir(
                () => store.guardarPerfume(_id, EtiquetaAjuste(lineas: _lineas))),
            child: Text(esCanva ? 'Reemplazar por etiqueta generada' : 'Guardar'),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: _usarImagenPropia,
            icon: const Icon(Icons.image_outlined),
            label: const Text('Usar imagen propia'),
          ),
          TextButton(
            onPressed: () => _guardarYSalir(() => store.borrarPerfume(_id)),
            child: const Text('Volver a la original'),
          ),
        ],
      ),
    );
  }
}
```

Agregar en `etiqueta_renderer.dart` (usa el medidor real, así el editor arranca con los mismos cortes que se verían impresos):

```dart
List<LineaEtiqueta> lineasAutomaticasDe(FuenteGenerada f) => lineasAutomaticas(
    nombre: f.nombre, marca: f.marca, marcaArriba: f.marcaArriba, medir: medirTextoEtiqueta);
```

(Con el import `package:perfuteca/models/etiqueta_ajuste.dart` en `etiqueta_renderer.dart`.) `_dibujarGenerada` pasa a usar `f.lineas ?? lineasAutomaticasDe(f)`.

- [ ] **Step 5: Correr y ver que pasa**

Run: `flutter test test/etiquetas_screen_test.dart && flutter analyze lib/features/etiquetas`
Expected: PASS; analyze sin errores.

- [ ] **Step 6: Commit**

```powershell
git add perfuteca_flutter/lib/features/etiquetas/screens perfuteca_flutter/lib/features/etiquetas/etiqueta_renderer.dart perfuteca_flutter/test/etiquetas_screen_test.dart
git commit -m "feat(flutter): pantalla de etiquetas del lote y editor`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 15: Botón "Etiquetas (n)" en la tarjeta del pedido

**Files:**
- Modify: `perfuteca_flutter/lib/features/ventas/screens/pendientes/orden_card.dart` (antes del botón "Enviar pedido a comunidad", ~línea 398)
- Modify: `perfuteca_flutter/lib/features/ventas/screens/pendientes_screen.dart` (imports: el `part` comparte los imports del archivo padre)

- [ ] **Step 1: Imports en `pendientes_screen.dart`**

```dart
import 'package:perfuteca/features/etiquetas/etiquetas_orden.dart';
import 'package:perfuteca/features/etiquetas/screens/etiquetas_screen.dart';
```

- [ ] **Step 2: Botón en `orden_card.dart`**

Justo antes del `SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _enviarComunidad, …`:

```dart
                Builder(builder: (context) {
                  final e = perfumesParaEtiquetas(orden, widget.perfumesMap);
                  if (e.perfumes.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => EtiquetasScreen(
                                perfumes: e.perfumes, sinCatalogo: e.sinCatalogo),
                          ),
                        ),
                        icon: const Icon(Icons.label_outline_rounded, size: 16),
                        label: Text('Etiquetas (${e.perfumes.length})'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primaryDark,
                          side: const BorderSide(color: AppColors.primaryLight),
                          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                        ),
                      ),
                    ),
                  );
                }),
```

(`orden` ya es una variable local en ese `build`: es la que usa el botón Shalom de arriba. Si se llama distinto, usar `widget.orden`.)

- [ ] **Step 3: Verificar**

Run: `flutter analyze lib/features/ventas && flutter test`
Expected: sin errores; todos PASS.

- [ ] **Step 4: Commit**

```powershell
git add perfuteca_flutter/lib/features/ventas/screens/pendientes/orden_card.dart perfuteca_flutter/lib/features/ventas/screens/pendientes_screen.dart
git commit -m "feat(flutter): botón Etiquetas en cada pedido de Pendientes`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 16: Botón "Etiqueta" en la ficha del perfume

**Files:**
- Modify: `perfuteca_flutter/lib/features/catalogo/screens/detalle_perfume_screen.dart` (debajo del bloque marca + nombre, ~línea 113)

- [ ] **Step 1: Import**

```dart
import 'package:perfuteca/features/etiquetas/screens/etiquetas_screen.dart';
```

- [ ] **Step 2: Botón**

Después del `Text(perfume.nombre, style: AppTextStyles.heading1),` y dentro de esa misma `Column`:

```dart
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => EtiquetasScreen(perfumes: [perfume]),
                        ),
                      ),
                      icon: const Icon(Icons.label_outline_rounded, size: 16),
                      label: const Text('Etiqueta'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primaryDark,
                        side: const BorderSide(color: AppColors.primaryLight),
                      ),
                    ),
```

- [ ] **Step 3: Verificar y commit**

Run: `flutter analyze lib/features/catalogo && flutter test`
Expected: sin errores; PASS.

```powershell
git add perfuteca_flutter/lib/features/catalogo/screens/detalle_perfume_screen.dart
git commit -m "feat(flutter): botón Etiqueta en la ficha del perfume`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 17: Logo y "marca arriba" en Marcas

**Files:**
- Modify: `perfuteca_flutter/lib/features/marcas/screens/marcas_screen.dart` (`_PerfumesPorMarca`, ~línea 109: arriba de la grilla de perfumes)

- [ ] **Step 1: Imports**

```dart
import 'package:image_picker/image_picker.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_fuente.dart';
import 'package:perfuteca/features/etiquetas/etiqueta_ids.dart';
import 'package:perfuteca/features/etiquetas/providers/etiquetas_provider.dart';
import 'package:perfuteca/models/etiqueta_ajuste.dart';
```

- [ ] **Step 2: Widget `_EtiquetaMarcaCard`**

Al final del archivo:

```dart
/// Logo y estilo "marca arriba" que usan las etiquetas generadas de la marca.
class _EtiquetaMarcaCard extends ConsumerStatefulWidget {
  const _EtiquetaMarcaCard({required this.marca});
  final String marca;

  @override
  ConsumerState<_EtiquetaMarcaCard> createState() => _EtiquetaMarcaCardState();
}

class _EtiquetaMarcaCardState extends ConsumerState<_EtiquetaMarcaCard> {
  MarcaAjuste? _ajuste;
  String get _slug => slugMarca(widget.marca);

  @override
  void initState() {
    super.initState();
    ref.read(ajustesEtiquetasStoreProvider).marca(_slug).then((a) {
      if (mounted) setState(() => _ajuste = a);
    });
  }

  Future<void> _guardar(MarcaAjuste a) async {
    await ref.read(ajustesEtiquetasStoreProvider).guardarMarca(_slug, a);
    ref.read(ajustesEtiquetasVersionProvider.notifier).state++;
    if (mounted) setState(() => _ajuste = a);
  }

  Future<void> _cambiarLogo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null) return;
    final ruta = await ref.read(ajustesEtiquetasStoreProvider).copiarImagen(x.path, 'logo_$_slug');
    await _guardar(MarcaAjuste(marcaArriba: _ajuste?.marcaArriba, logoPropioPath: ruta));
  }

  @override
  Widget build(BuildContext context) {
    final assets = ref.watch(catalogoAssetsEtiquetasProvider).valueOrNull;
    final arriba = _ajuste?.marcaArriba ?? assets?.marcaArriba[_slug] ?? false;
    final logo = _ajuste?.logoPropioPath != null
        ? Image.file(File(_ajuste!.logoPropioPath!), height: 48)
        : (assets?.logos.contains(_slug) ?? false)
            ? Image.asset(assetLogo(_slug), height: 48)
            : Text(widget.marca.toUpperCase(), style: AppTextStyles.marca);
    return Card(
      margin: const EdgeInsets.all(AppSpacing.lg),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Etiqueta', style: AppTextStyles.heading3),
            const SizedBox(height: AppSpacing.sm),
            Row(children: [
              Expanded(child: Align(alignment: Alignment.centerLeft, child: logo)),
              TextButton(onPressed: _cambiarLogo, child: const Text('Cambiar logo')),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Marca arriba'),
              subtitle: const Text('La marca va como primera línea (ej. PRADA / PARADOXE INTENSE)'),
              value: arriba,
              onChanged: (v) =>
                  _guardar(MarcaAjuste(marcaArriba: v, logoPropioPath: _ajuste?.logoPropioPath)),
            ),
          ],
        ),
      ),
    );
  }
}
```

Requiere también `import 'dart:io';` arriba. Si `AppTextStyles.heading3` no existe, usar el estilo de título de sección que use el archivo.

- [ ] **Step 3: Ubicarlo en la vista de la marca**

En `_PerfumesPorMarca.build`, dentro del `data:` y antes del grid o lista de `PerfumeCard`, envolver para que la tarjeta vaya arriba. Si el `data:` devuelve un `GridView`/`ListView` directo, cambiarlo por:

```dart
Column(
  children: [
    _EtiquetaMarcaCard(marca: marca),
    Expanded(child: /* el GridView/ListView que ya estaba */),
  ],
)
```

- [ ] **Step 4: Verificar y commit**

Run: `flutter analyze lib/features/marcas && flutter test`
Expected: sin errores; PASS.

```powershell
git add perfuteca_flutter/lib/features/marcas/screens/marcas_screen.dart
git commit -m "feat(flutter): logo y marca arriba de etiquetas en Marcas`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 18: Prueba real, docs y APK

- [ ] **Step 1: Suite completa**

```powershell
cd perfuteca_flutter
flutter analyze
flutter test
```
Expected: sin errores; todos PASS.

- [ ] **Step 2: Instalar en el celular (debug) y probar con la impresora**

```powershell
flutter run --dart-define=API_KEY=<la de build_apk.ps1>
```
La usuaria cierra la app de Niimbot (la impresora acepta una sola conexión). Después:
1. Ficha de **Habik** → Etiqueta → Imprimir (1). Debe salir **derecha, no espejada ni al revés**. Si sale espejada o al revés, corregir solo `rotarParaD11H` (ver el comentario de la función), actualizar su test y repetir.
2. Ficha de un perfume **sin Canva** → Etiqueta → Editar → cortar líneas, marcar una "chica" → Guardar → Imprimir.
3. Pendientes → un pedido de 2–3 frascos → **Etiquetas (n)** → desmarcar una → Imprimir. Deben salir n−1 etiquetas, una tras otra.
4. Apagar la impresora a mitad de un lote → aparece el mensaje y "Reintentar desde la N". Encenderla → Reintentar → salen solo las que faltaban.

- [ ] **Step 3: Documentar en `perfuteca_flutter/CLAUDE.md`**

En la tabla "Helpers compartidos", agregar:

```markdown
| `resolverFuente()` / `renderEtiqueta()` / `ImpresionController` / `NiimbotImpresora` | `lib/features/etiquetas/` | Etiquetas 40×12 mm para la Niimbot D11_H (BLE, `niim_blue_flutter`, tarea D110M_V4, densidad 3, umbral 140, 472×136 px). Fuente: imagen propia (celular) > Canva (`assets/etiquetas/canva/<id>.png`, mapeo en `herramientas/etiquetas/mapeo.csv`) > generada (logo de `assets/etiquetas/logos/<slugMarca>.png` + Montserrat ExtraBold + franja `perfuteca.png`). Ajustes por perfume/marca en `AjustesEtiquetasStore` (SharedPreferences). Botón en `OrdenAgrupadaCard` (una por frasco) y en la ficha del perfume. Para nuevas etiquetas Canva: exportarlas, sumar filas a `mapeo.csv` y correr `herramientas/etiquetas/preparar_assets.py` |
```

Y en la tabla de features, la fila `| etiquetas | etiquetas_screen, editor_etiqueta_screen | etiquetas_provider |`.

- [ ] **Step 4: Commit**

```powershell
cd ..
git add perfuteca_flutter/CLAUDE.md
git commit -m "docs(flutter): etiquetas Niimbot en CLAUDE.md`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

- [ ] **Step 5: Push y PR (solo con el OK de la usuaria)**

```powershell
git push -u origin feature/etiquetas-niimbot
gh pr create --base master --title "feat(flutter): imprimir etiquetas Niimbot desde Perfuteca" --body "..."
```

- [ ] **Step 6: APK (después del merge a master)**

```powershell
git checkout master; git pull --ff-only; git status -sb
cd perfuteca_flutter
.\build_apk.ps1
adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```
Decirle a la usuaria: **cambio de Flutter → hay que recompilar e instalar el APK**; el backend no cambia.
