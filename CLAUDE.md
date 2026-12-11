# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Qué es este repo

Monorepo de **Perfuteca**, app de gestión de una perfumería (venta al detalle por ml, cotizaciones, stock, estadísticas). Uso interno de una sola usuaria — contexto de producto completo en [PRODUCT.md](PRODUCT.md).

Dos proyectos independientes, cada uno con su propio `CLAUDE.md` — léelo antes de tocar código en esa carpeta:

```
.
├── pythonProject/        # Backend FastAPI — ver pythonProject/CLAUDE.md
│   └── backend/           # Python puro, sin streamlit/st.*
├── perfuteca_flutter/    # App Flutter (Android) — ver perfuteca_flutter/CLAUDE.md
├── ARCHITECTURE.md        # Detalle estructura de carpetas + caché/escala del backend
└── PRODUCT.md             # Producto, marca, tono, principios de diseño
```

El backend consume Google Sheets (`gspread`, spreadsheet **"PERFUMES PYTHON"**) y expone una API REST con auth `X-API-Key`; el Flutter es el único cliente de esa API. No dupliques aquí el detalle de endpoints, caché o widgets — vive en los CLAUDE.md de cada subcarpeta.

## Comandos comunes

**Backend** (desde `pythonProject/`):

```powershell
# activar venv (Windows)
.venv_n\Scripts\activate

# correr API en local (reload)
uvicorn backend.api.main:app --reload --port 8000

# tests
pytest
pytest tests/test_cotizacion_descuento.py         # un archivo
pytest tests/test_cotizacion_descuento.py -k nombre_test   # un test
```

Tareas equivalentes ya definidas en `.vscode/tasks.json` ("Run FastAPI server", "Run tests (pytest)").

**Flutter** (desde `perfuteca_flutter/`):

```powershell
flutter pub get
flutter run                                        # dispositivo conectado
flutter test                                        # todos los tests
flutter test test/nueva_cotizacion_descuento_test.dart   # un archivo
dart run build_runner build --delete-conflicting-outputs # regenerar *.freezed.dart / *.g.dart tras tocar models/providers anotados
flutter build apk --release                         # APK en build/app/outputs/flutter-apk/
```

## Repositorio git

- Remote: `https://github.com/jersonrg1-hub/App_Perfumes.git`
- Branch principal: `main`
- Un solo repo git en la raíz — abarca `pythonProject/` y `perfuteca_flutter/` (commits mezclan ambos, prefijo `feat(flutter)`/`fix(flutter)` etc. quando aplica solo al frontend).

## Deploy

Backend en Render — pasos y troubleshooting completos en [pythonProject/DEPLOY_RENDER.md](pythonProject/DEPLOY_RENDER.md). Start command: `uvicorn backend.api.main:app --host 0.0.0.0 --port $PORT --workers 1`.
