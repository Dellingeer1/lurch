# spotlight-light — reglas para agentes

Lanzador personal para macOS (reemplazo del buscador de Alfred). La especificación completa está en `docs/SPEC.md`: léela antes de tocar nada y síguela; si algo de la spec no se puede cumplir, dilo en tu respuesta en vez de improvisar otra cosa.

## Stack
- Swift 6 (modo de lenguaje 6, concurrencia estricta) + AppKit. Solo frameworks de Apple: **cero dependencias externas**.
- SwiftPM + Command Line Tools. **No hay Xcode**: `XCTest` y `swift-testing` no están disponibles. Las pruebas son el ejecutable `CoreChecks`.
- Destino macOS 14+. La máquina de desarrollo es macOS 26, arm64.

## Comandos
- Compilar: `swift build` (debe quedar con **0 warnings**).
- Pruebas: `swift run CoreChecks` (sale con código ≠ 0 si algo falla).
- App: `./scripts/build.sh` arma `build/Spotlight Light.app`; `./scripts/build.sh --run` además cierra la instancia anterior y la abre.
- Instalar para uso diario: `./scripts/install.sh` (en `~/Applications`, con firma estable y apertura al iniciar sesión). Desinstalar: `./scripts/uninstall.sh [--purge]`.
- Publicar una versión: `./scripts/release.sh` (solo el dueño del repositorio; ver `docs/SPEC.md`, sección 17.8).
- Mostrar el panel sin atajo (útil para probar): `open "build/Spotlight Light.app" --args --show`.
- Logs: `/usr/bin/log stream --info --predicate 'subsystem == "local.spotlight-light"'`. Usa la ruta completa: en zsh, `log` es un comando interno y no hace nada. Los mensajes `info` no se guardan en disco, así que `log show` no los encuentra; usa `log stream` mientras lanzas la app.

## Convenciones
- Identificadores en inglés; comentarios y documentación en español.
- La lógica pura vive en el target `*Core` de cada herramienta (`SearchCore`, `WindowsCore`), sin AppKit ni `SharedKit`, para poder probarla en `CoreChecks`. La interfaz e integración con la plataforma van en `*Tool` (`SearchTool`, `WindowsTool`), lo compartido en `SharedKit` (`Sources/Shared/`) y la coordinación de ciclo de vida en `SpotlightLight` (`Sources/App/`).
- Una herramienta nunca importa otra herramienta (`App` → `*Tool` → `*Core` y `SharedKit`; `CoreChecks` → `*Core`).
- Cada herramienta tiene su propia especificación en `docs/` (por ejemplo `docs/WINDOWS.md`; `docs/SPEC.md` cubre la arquitectura general y la búsqueda).
- Código simple y directo; nada de capas o abstracciones que la spec no pida.
- Todo lo que toque AppKit es `@MainActor`.

## Gemini en modo headless (agy)
- **Nunca leas con la herramienta de lectura de archivos (`read_file`) rutas fuera de este repositorio.** En modo headless esa lectura pide confirmación, se rechaza y aborta toda la ejecución sin guardar nada. Para mirar algo de fuera (`~/Library/...`, la base de Alfred, logs) usa comandos de shell: `head`, `cat`, `sqlite3 -readonly`, `plutil`, `/usr/bin/log`.
- No trabajes en worktrees dentro de `.claude/`; trabaja en la carpeta del repositorio.

## Prohibido
- Hacer commits, push o tags, y ejecutar `scripts/release.sh` o `gh release`.
- Instalar herramientas o paquetes (brew, Xcode, etc.).
- Modificar Alfred, los ajustes del sistema o archivos fuera de este repositorio.
- Leer o mostrar credenciales, tokens o el Llavero.
- En pruebas o trabajo automático: mover o redimensionar ventanas reales, simular teclas o clics, o pedir permisos del sistema (como Accesibilidad).
