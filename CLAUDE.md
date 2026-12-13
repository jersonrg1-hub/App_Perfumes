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

Compilar el APK siempre desde `master` al día con `origin` (`git status -sb` antes): una rama desactualizada produce un APK sin los últimos cambios.

## Repositorio git

- Remote: `https://github.com/jersonrg1-hub/App_Perfumes.git` — **un solo remote para dos repos git**:
  - **Raíz** (Flutter + docs): branch principal `master`. PRs de Flutter apuntan a `master`.
  - **`pythonProject/`** (backend): repo git propio, branch principal `main` en el mismo remote. En la raíz está como gitlink, sin `.gitmodules`: clonar la raíz no trae el backend.
- `git add pythonProject/<archivo>` desde la raíz falla ("Pathspec is in submodule"). Cambios de backend: rama y commit **dentro** de `pythonProject/`; después, en la raíz, `git add pythonProject` solo para mover el puntero.
- Ramas de backend en el remoto llevan sufijo `-backend` para no chocar con ramas homónimas de la raíz: `git -C pythonProject push -u origin <rama>:<rama>-backend`.
- Orden de push: primero el backend, después la raíz (el puntero debe existir en el remoto).
- Prefijos de commit: `feat(flutter)`/`fix(flutter)` en la raíz, `feat(backend)`/`fix(backend)` en el backend.

## Deploy

Backend en Render, con auto-deploy al hacer push a `main` del backend. Pasos y troubleshooting completos en [pythonProject/DEPLOY_RENDER.md](pythonProject/DEPLOY_RENDER.md). Start command: `uvicorn backend.api.main:app --host 0.0.0.0 --port $PORT --workers 1`.
