# spotlight-light — especificación

Lanzador personal que reemplaza el buscador de Alfred: **⌘Space** abre un panel flotante, escribes, aparecen apps y archivos, **↩** abre. Nada más. Prioridades, en orden: que encuentre todo, que sea instantáneo, que consuma poco, que el código sea simple.

## 1. Decisiones fijas

| Tema | Decisión |
|---|---|
| Lenguaje / UI | Swift 6 + AppKit, sin dependencias externas |
| Compilación | SwiftPM con Command Line Tools (no hay Xcode) |
| Pruebas | Ejecutable `CoreChecks` (XCTest/Testing no existen sin Xcode) |
| Archivos | Índice de Spotlight vía la API C `MDQuery` (CoreServices). Sin indexador propio |
| Apps | Catálogo en memoria escaneando las carpetas de apps (no Spotlight) |
| Atajo | ⌘Space con Carbon `RegisterEventHotKey` (no pide permisos de Accesibilidad), registrado **sin** `kEventHotKeyExclusive`. En esta Mac el sistema tiene ⌘Space reservado aunque no haga nada: con el registro exclusivo da `-9878` y con el normal da `0`. Lo comprobamos con Alfred cerrado. |
| App | `Spotlight Light.app`, bundle id `local.spotlight-light`, `LSUIElement = true` (sin Dock ni barra de menú) |
| Destino | macOS 14+, arm64 |

## 2. Estructura

```
Package.swift                      paquete "spotlight-light", 3 targets
Resources/Info.plist
scripts/build.sh                   compila en release y arma build/Spotlight Light.app (firma ad-hoc)
Sources/SpotlightLightCore/        lógica sin AppKit (librería)
  TextNormalizer.swift             minúsculas + sin diacríticos + tokens
  Ranker.swift                     puntuación pura (sección 6)
  AppCatalog.swift                 escaneo de apps (sección 5.1)
  SpotlightQuery.swift             construcción de consultas MDQuery + ejecución (sección 5.2)
  UsageStore.swift                 (fase 3) aprendizaje de selecciones
Sources/SpotlightLight/            app AppKit (ejecutable)
  main.swift, AppDelegate.swift
  HotKey.swift                     Carbon
  SearchPanel.swift                NSPanel
  SearchViewController.swift       campo + lista
  ResultRowView.swift              fila y selección
  Theme.swift                      colores, tamaños y fuentes (sección 4)
  SearchController.swift           orquesta catálogo + Spotlight + ranking, debounce y generaciones
Sources/CoreChecks/main.swift      pruebas de SpotlightLightCore
```

Los nombres de archivo son orientativos; lo importante es la separación Core / app.

## 3. Ciclo de vida

- `NSApplication` con `activationPolicy = .accessory`.
- **Una sola instancia:** si ya hay otra corriendo con el mismo bundle id, la nueva termina de inmediato.
- `applicationShouldHandleReopen` (p. ej. `open "Spotlight Light.app"` con la app ya abierta) → muestra el panel.
- **Argumentos de lanzamiento:**
  - `--show`: muestra el panel al arrancar. En este modo, si el atajo no se puede registrar, solo se registra en el log (sin alerta), para poder probar la interfaz aunque Alfred tenga ⌘Space.
  - `--debug`: registra en el log los tiempos de cada etapa de búsqueda.
- **Fallo al registrar ⌘Space** (sin `--show`): log de error + `NSAlert` en español ("⌘Space está ocupado por otra app, probablemente Alfred. Quítaselo en Alfred → Preferencias → General → Alfred Hotkey y vuelve a abrir Spotlight Light") y luego termina.
- Logs con `os.Logger`, subsystem `local.spotlight-light`.
- **⌘Q** con el panel abierto cierra la app (no hay menú; hay que manejarlo a mano).

## 4. Panel

### Comportamiento
- `NSPanel` con `styleMask [.borderless, .nonactivatingPanel]`, `canBecomeKey` = true, `isFloatingPanel` = true, `hidesOnDeactivate` = false, `collectionBehavior [.canJoinAllSpaces, .fullScreenAuxiliary]`, nivel suficiente para verse sobre apps a pantalla completa.
- La idea es que el panel reciba el teclado **sin activar la app**, para que el foco vuelva solo a la app anterior al cerrarlo. Si en la práctica el campo no recibe teclado, el plan B es `NSApp.activate()` al mostrar y `NSApp.hide(nil)` al ocultar. Documenta cuál quedó.
- ⌘Space alterna: si está visible, lo oculta.
- Al mostrarse: aparece en la pantalla donde está el mouse, centrado en horizontal, con el borde superior al 22 % del alto de `visibleFrame`. Crece hacia abajo; el borde superior no se mueve. El campo queda vacío y con foco.
- Se oculta con Esc, al hacer clic fuera (`windowDidResignKey` y además un monitor global de clics como respaldo) y justo antes de ejecutar cualquier acción.
- Sin animaciones.

### Diseño: tema claro fijo, calcado del Alfred del usuario
Medido sobre una captura del Alfred del usuario (pantalla de 1470×956 pt). El usuario lo prefiere al diseño de la fase 1. **El tema es fijo: no sigue el modo claro/oscuro del sistema.** Todas las constantes (colores, tamaños, márgenes y fuentes) van juntas en `Theme.swift`, para poder retocarlas en un solo lugar.

| Elemento | Valor |
|---|---|
| Panel | Ancho 720 pt; esquinas de 14 pt; fondo de color sólido `#C4C5C8` (sin desenfoque, opacidad 1); sombra del sistema (`invalidateShadow()` después de cada cambio de tamaño) |
| Margen interior del panel | 10 pt en los cuatro lados |
| Caja de búsqueda | Rectángulo redondeado de 8 pt, color `#B3B4B7`, alto 53 pt. Ocupa todo el ancho útil menos 44 pt a la derecha, donde va el ícono |
| Texto de búsqueda | Fuente del sistema de 36 pt, peso `.light`, color `#000000`, a 9 pt del borde izquierdo de la caja y centrado en vertical. Placeholder "Buscar apps y archivos" en `#6E6E70` |
| Ícono a la derecha de la caja | SF Symbol `magnifyingglass` de 24 pt en `#6E6E70`, centrado en esos 44 pt. **No copiar el sombrero ni ningún logo de Alfred** |
| Espacio entre la caja y la primera fila | 9 pt (sin separador) |
| Fila | Alto 46 pt, mismo margen lateral que la caja |
| Ícono de fila | 36×36 pt a 6 pt del borde izquierdo de la fila (`NSWorkspace.shared.icon(forFile:)`, solo en filas visibles) |
| Título | A 55 pt del borde izquierdo de la fila; fuente del sistema de 18 pt regular, `#000000` |
| Subtítulo | Debajo del título; 12 pt regular, `#3D3D3E`. **Ruta completa del archivo** con `~` en lugar del home (p. ej. `~/Proyectos/heavyweight/docs/TEST_PLAN.md`), truncada por el medio |
| Atajo a la derecha | `⌘2`…`⌘9` en 16 pt, `#460067`, a 18 pt del borde derecho. En la fila seleccionada se muestra `↩` en lugar del número |
| Fila seleccionada | Fondo `#561673` con esquinas de 6 pt; título, subtítulo y atajo en `#FFFFFF` |
| Altura del panel | Sin resultados, solo la caja: 10 + 53 + 10 = 73 pt. Con N filas visibles (máximo 9): 10 + 53 + 9 + N × 46 + 10. Hasta 50 resultados con scroll |

## 5. Búsqueda

Todo el texto se compara normalizado: minúsculas, sin diacríticos (`folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)`), separado en tokens por espacios. Consulta vacía → sin resultados.

### 5.1 Apps (instantáneo, en memoria)
- Carpetas: `/Applications`, `/Applications/Utilities`, `/System/Applications`, `/System/Applications/Utilities`, `~/Applications`, y además `/System/Library/CoreServices/Finder.app`. Bajar un nivel en subcarpetas que no sean `.app` (por ejemplo `/Applications/Setapp/`). No entrar dentro de los `.app`.
- Nombre visible con `FileManager.default.displayName(atPath:)` (localizado, p. ej. "Configuración del Sistema"), sin `.app`.
- Se re-escanea en segundo plano cada vez que se muestra el panel (son milisegundos).
- Se filtra y puntúa en cada tecla, desde 1 carácter.

### 5.2 Archivos (Spotlight vía `MDQuery`)
Mediciones en este Mac con `mdfind -count`, que incluye el arranque del proceso:

| Consulta | Tiempo | Resultados |
|---|---|---|
| `kMDItemFSName == "*re*"cd` (contiene, 2 letras) | ~750–830 ms | 47 962 |
| `kMDItemDisplayName == "re*"cdw` (inicio de palabra) | ~290 ms | 20 341 |
| `kMDItemFSName == "*inform*"cd` | 114 ms | 160 |
| `kMDItemDisplayName == "inform*"cdw` | 41 ms | 157 |

Por eso la búsqueda va en dos etapas:
- **Etapa A** (desde 2 caracteres): por cada token, `kMDItemDisplayName == "TOKEN*"cdw`, unidos con `&&`. Es rápida y relevante; se muestra en cuanto llega.
- **Etapa B** (desde 3 caracteres, después de A): por cada token, `kMDItemFSName == "*TOKEN*"cd`, unidos con `&&`. Encuentra lo que A no ve (p. ej. `informemensual.pdf` al buscar "mensual"). Se mezcla con A sin duplicados.
- En los tokens hay que escapar `\`, `"`, `*` y `?` con barra invertida.
- `MDQueryCreate` + `MDQuerySetMaxCount(400)` en cada etapa + `MDQueryExecute(..., kMDQuerySynchronous)` en una cola en segundo plano. Atributos: `kMDItemPath`, `kMDItemDisplayName`, `kMDItemFSName`, `kMDItemLastUsedDate`, `kMDItemContentType`.
- Se descartan los resultados cuya ruta ya esté en el catálogo de apps.
- **Debounce de 30 ms** tras la última tecla antes de lanzar A.
- **Contador de generación:** cada tecla incrementa la generación; un resultado que llega de una generación vieja se descarta.

### 5.3 Mezcla y presentación
- Apps y archivos se rankean juntos (sección 6). Se muestran los 50 mejores.
- Una consulta nueva deja seleccionada la primera fila. Cuando la etapa B se suma a la misma consulta, se conserva la fila que estaba seleccionada si sigue en la lista.

## 6. Ranking (`Ranker`, función pura y probada)

Candidato: `name` (nombre visible; en archivos, con extensión), `fsName`, `path`, `isApp`, `lastUsed: Date?`. Para comparar se usa el mejor valor entre `name` y `fsName`.

Puntos por token:

| Coincidencia | Puntos |
|---|---|
| Exacta: el nombre completo, o el nombre sin extensión, es igual a la consulta completa | 100 |
| Prefijo del nombre | 80 |
| Prefijo de una palabra. Fronteras: inicio, después de espacio `-` `_` `.` `(` `[`, cambio de minúscula a mayúscula (camelCase) y cambio entre letra y dígito | 60 |
| Acrónimo: la consulta, de un solo token y de 2 caracteres o más, coincide en orden con las iniciales de las palabras ("vsc" → "Visual Studio Code") | 50 |
| Subcadena | 30 |
| Sin coincidencia | el candidato se descarta |

La base es el promedio de los puntos de los tokens. A eso se suman:
- App: **+40**
- `lastUsed` en los últimos 7 días: **+15**; en los últimos 30: **+8**
- (Fase 3) Aprendizaje: **+min(30, 10·log2(1 + veces elegido))**
- Ruta que contiene `/Library/`, `/node_modules/`, `/.` o `.app/Contents/`: **−40**
- Profundidad: **−1 por componente de ruta después del 4.º**, con un máximo de −10

Desempate: nombre más corto, después ruta más corta, después orden alfabético.

Casos que `CoreChecks` debe cubrir como mínimo:
- "saf" → Safari antes que `safety.pdf`
- "vsc" → Visual Studio Code
- "conf sist" y "configuracion" → Configuración del Sistema
- "mensual" → `informemensual.pdf` por subcadena
- Un archivo en `~/Library/...` queda debajo del mismo nombre en `~/Documents`
- Escape de `"` y `*` en las consultas de Spotlight

## 7. Teclado

| Tecla | Acción |
|---|---|
| ↑ / ↓ (también ⌃P / ⌃N) | Mover la selección |
| ↩ | Abrir (`NSWorkspace.shared.open`) |
| ⌘↩ | Mostrar en Finder (`activateFileViewerSelecting`) |
| ⌘C | Si no hay texto seleccionado en el campo, copiar la ruta del resultado seleccionado |
| ⌘1…⌘9 | Abrir el resultado N |
| Esc | Ocultar |
| ⌘Q | Cerrar la app |

Con el mouse: clic selecciona, doble clic abre.

## 8. Fases

1. **Esqueleto:** Package, Info.plist, build.sh, ciclo de vida (sección 3), atajo, panel con la barra de búsqueda y su diseño (sección 4, sin lista). En Core, `TextNormalizer` con sus checks.
2. **Búsqueda completa:** `AppCatalog`, `SpotlightQuery`, `Ranker` con todos los checks de la sección 6, lista de resultados, teclado (sección 7), debounce y generaciones.
3. **Pulido:** ajustes finos de diseño, `UsageStore` (JSON en `~/Library/Application Support/spotlight-light/usage.json`), abrir al iniciar sesión con `SMAppService.mainApp` y `scripts/install.sh`, que copia la app a `~/Applications`.

## 9. Metas de rendimiento

- Apps: menos de 5 ms por tecla.
- Primeros resultados de archivos (etapa A): menos de 100 ms después del debounce, para consultas de 3 caracteres o más.
- Memoria en reposo: menos de 40 MB.
- CPU en reposo: 0 %. Sin timers ni sondeos.
