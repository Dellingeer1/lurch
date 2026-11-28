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
- Mostrar el panel sin atajo (útil para probar): `open "build/Spotlight Light.app" --args --show`.
- Logs: `/usr/bin/log stream --info --predicate 'subsystem == "local.spotlight-light"'`. Usa la ruta completa: en zsh, `log` es un comando interno y no hace nada. Los mensajes `info` no se guardan en disco, así que `log show` no los encuentra; usa `log stream` mientras lanzas la app.

## Convenciones
- Identificadores en inglés; comentarios y documentación en español.
- Lógica pura (normalización, ranking, construcción de consultas, catálogo de apps, búsqueda Spotlight) en `SpotlightLightCore`, sin AppKit, para poder probarla en `CoreChecks`. La interfaz va en `SpotlightLight`.
- Código simple y directo; nada de capas o abstracciones que la spec no pida.
- Todo lo que toque AppKit es `@MainActor`.

## Prohibido
- Hacer commits, push o tags.
- Instalar herramientas o paquetes (brew, Xcode, etc.).
- Modificar Alfred, los ajustes del sistema o archivos fuera de este repositorio.
- Leer o mostrar credenciales, tokens o el Llavero.
