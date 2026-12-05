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

> **Desde la fase 8 la estructura cambia: ver la sección 14 (arquitectura por herramientas).** Lo que sigue describe la organización original de la búsqueda; los archivos ahora viven en `Sources/Tools/Search/`.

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
- `applicationShouldHandleReopen` (abrir la app desde Finder, desde nuestro buscador o con `open "Spotlight Light.app"` cuando ya está abierta) → abre los **Ajustes** (sección 15). Hasta la fase 9 mostraba el panel de búsqueda. Es lo que hacen las apps de barra sin ícono, como Rectangle: abrirla otra vez es la forma de llegar a sus ajustes.
- **Argumentos de lanzamiento:**
  - `--show`: muestra el panel al arrancar. En este modo, si el atajo no se puede registrar, solo se registra en el log (sin alerta), para poder probar la interfaz aunque Alfred tenga ⌘Space.
  - `--debug`: registra en el log los tiempos de cada etapa de búsqueda.
  - `--query <texto>`: junto con `--show`, rellena el campo y lanza la búsqueda al mostrar el panel (para probar y sacar capturas).
  - `--unregister-login-item`: quita la app del inicio de sesión y termina (ver 10.4).
  - `--settings`: abre los Ajustes al arrancar (sección 15).
  - `--show-clipboard` y `--clipboard-dir <ruta>`: del historial del portapapeles (`docs/CLIPBOARD.md`, sección 10.1).
- **Fallo al registrar ⌘Space** (sin `--show`): log de error + `NSAlert` en español ("⌘Space está ocupado por otra app, probablemente Alfred. Quítaselo en Alfred → Preferencias → General → Alfred Hotkey y vuelve a abrir Spotlight Light") y luego termina.
- Logs con `os.Logger`, subsystem `local.spotlight-light`.
- **⌘Q** con el panel abierto **solo oculta el panel**, igual que Esc (cambio de la fase 8). Antes cerraba la app entera, y el usuario se quedó sin ⌘Space ni fn+F4 por un ⌘Q accidental; ahora la app aloja varias herramientas (búsqueda y ventanas) y cerrarla por error deja todo sin funcionar. Para cerrarla de verdad: `osascript -e 'quit app id "local.spotlight-light"'` (el evento de salir de Apple llega a `NSApplication` aunque la app no tenga menú) o `./scripts/uninstall.sh`.
- **Fallo al registrar el atajo de una herramienta:** nunca cierra la app. Si ⌘Space no se puede registrar, se muestra la alerta y la app sigue corriendo con las demás herramientas.

## 4. Panel

### Comportamiento
- `NSPanel` con `styleMask [.borderless, .nonactivatingPanel]`, `canBecomeKey` = true, `isFloatingPanel` = true, `hidesOnDeactivate` = false, `collectionBehavior [.canJoinAllSpaces, .fullScreenAuxiliary]`, nivel suficiente para verse sobre apps a pantalla completa.
- La idea es que el panel reciba el teclado **sin activar la app**, para que el foco vuelva solo a la app anterior al cerrarlo. Si en la práctica el campo no recibe teclado, el plan B es `NSApp.activate()` al mostrar y `NSApp.hide(nil)` al ocultar. Documenta cuál quedó.
- ⌘Space alterna: si está visible, lo oculta.
- Al mostrarse: aparece en la pantalla donde está el mouse, centrado en horizontal, con el borde superior al 22 % del alto de `visibleFrame`. Crece hacia abajo; el borde superior no se mueve. El campo queda vacío y con foco, y debajo aparece la **cuadrícula de apps** (sección 13).
- Se oculta con Esc, al hacer clic fuera (`windowDidResignKey` y además un monitor global de clics como respaldo) y justo antes de ejecutar cualquier acción.

### Diseño: estilo del Spotlight de macOS 26
El usuario quiere el **aspecto y las animaciones del Spotlight de macOS 26**, con la velocidad y los aciertos de Alfred. Esto reemplaza el tema calcado de Alfred de la fase 2. Las medidas salen de una captura del Spotlight del usuario (pantalla de 1470×956 pt). Todas las constantes van juntas en `Theme.swift`.

| Elemento | Valor |
|---|---|
| Fondo | **Sólido** `#F2F2F4` (opacidad 1), esquinas de 26 pt con curva continua, apariencia `.aqua` fija. Se elimina el vidrio (`NSGlassEffectView`, tinte y capa blanca): con vidrio, el panel cambiaba según el fondo de detrás, y la *vibrancy* dejaba el texto pálido (blanco sobre blanco). Valores medidos sobre la captura que al usuario le gusta (el panel sobre una ventana blanca). Fuera del rectángulo redondeado todo debe ser **100 % transparente**: el usuario vio un contorno cuadrado fino detrás de las esquinas. Sombra del sistema ajustada a la forma redondeada (`invalidateShadow()` tras cada cambio de tamaño y al mostrar); si aun así queda un rectángulo, usar `hasShadow = false` y una sombra de capa con `shadowPath` redondeado |
| Colores de texto (**fijos, nunca colores semánticos ni vibrantes**) | Texto escrito `#1D1D1F`. Placeholder y " — Abrir" `#A1A1A6`. Lupa `#67696A`. Título `#1D1D1F`. Subtítulo `#616465`. Atajo ⌘N `#A7A7A9`. Separador `#DCDCDE`. Fila seleccionada `#DADADC` |
| Panel | Ancho 640 pt |
| Barra de búsqueda | Alto 56 pt, sin caja de fondo. SF Symbol `magnifyingglass` de 22 pt en `secondaryLabelColor` a 20 pt del borde izquierdo. Texto a 61 pt del borde izquierdo, fuente del sistema de 26 pt regular, `labelColor`. Placeholder "Buscar apps y archivos" en `placeholderTextColor`. A la derecha, a 18 pt del borde, el **ícono del primer resultado** (26×26 pt), o nada si no hay resultados |
| Separador | Línea de 1 pt en `separatorColor` bajo la barra, solo cuando hay resultados |
| Lista | 11 pt de espacio tras el separador y 10 pt de margen inferior |
| Fila | Alto 56 pt. Fondo de selección inset 10 pt a cada lado, esquinas de 12 pt |
| Ícono de fila | 32×32 pt a 21 pt del borde izquierdo del panel |
| Título | A 71 pt del borde izquierdo del panel, 17 pt regular, `labelColor` |
| Subtítulo | 13 pt, `secondaryLabelColor`. **Apps: sin subtítulo** (título centrado en vertical). Archivos y carpetas: ruta completa con `~`, truncada por el medio |
| Atajo a la derecha | `⌘1`…`⌘9` discreto: 13 pt, `tertiaryLabelColor`, a 20 pt del borde derecho. ⌘1–9 siguen funcionando |
| Fila seleccionada | Fondo `#DADADC` (gris suave). El texto no cambia de color |
| Altura del panel | Sin resultados: 56 pt. Con N filas visibles (máximo 8): 56 + 1 + 11 + N × 56 + 10. Hasta 50 resultados con scroll |

### Autocompletado en línea (como Spotlight)
- Si el **nombre del primer resultado** empieza por lo escrito (comparación normalizada) y la última edición fue una inserción (no un borrado), el campo muestra el nombre completo. La parte autocompletada queda **seleccionada**, así que la siguiente tecla la reemplaza. Detrás va una etiqueta gris " — Abrir" en `tertiaryLabelColor`.
- **La consulta que se busca es solo lo escrito**, nunca el texto autocompletado. `onQueryChange` recibe solo la parte escrita.
- Tab o → aceptan el autocompletado: el texto pasa a ser la consulta. Borrar quita el autocompletado sin volver a ponerlo hasta la siguiente inserción.

### Animaciones
Deben verse suaves, pero **nunca retrasar la entrada ni la aparición de resultados**: los datos se pintan al instante y solo se anima la transición. Hay una constante `Theme.animationsEnabled` para apagarlas.
- **Duraciones cortas** (suave pero rápido, como Alfred): aparecer 120 ms, altura 90 ms, selección 80 ms, fade-in 60 ms.
- **Aparecer:** opacidad 0→1 y escala 0,97→1 con curva ease-out. El panel es usable desde el primer frame.
- **Ocultar:** instantáneo. El foco vuelve de inmediato a la app anterior.
- **Altura del panel:** se anima con curva ease-out. Usar `NSAnimationContext` + `animator().setFrame`, nunca `setFrame(animate: true)`, que bloquea.
- **Selección:** un único fondo de selección que se desliza entre filas con curva ease-out (no un fondo por fila que aparece y desaparece).
- **Filas nuevas:** fade-in. Las filas que siguen en la lista no parpadean. Al cambiar resultados se actualizan **todas las filas que ya tienen vista** (`enumerateAvailableRowViews`), no solo las del rectángulo visible, para que no queden filas desactualizadas al hacer scroll.

### Altura estable (sin "colapso" al escribir)
Al escribir "p" y luego "r", la fase instantánea trae pocas filas (solo apps y conocidos), y 150 ms después Spotlight trae más: el panel se encogía y volvía a crecer.
- **Crecer:** al instante.
- **Encoger:** solo cuando el resultado es **final** para la consulta, es decir, cuando no queda ninguna etapa de Spotlight pendiente (1 o 2 caracteres: final enseguida; 3 o más: tras la etapa B). También si pasan 300 ms **desde la última actualización** sin resultado final; el temporizador se reinicia con cada actualización no final, así no se encoge a mitad de la escritura.
- Mientras no es final y hay menos filas que la altura actual, las filas sobrantes quedan vacías (sin contenido viejo).
- `onResults` pasa a informar si el resultado es final: `([RankedResult], preserveSelection: Bool, isFinal: Bool)`.

## 5. Búsqueda

Todo el texto se compara normalizado: minúsculas, sin diacríticos (`folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)`), separado en tokens por espacios. Consulta vacía → no se busca nada: el panel muestra la cuadrícula de apps (sección 13).

### 5.1 Apps (instantáneo, en memoria)
- Carpetas: `/Applications`, `/Applications/Utilities`, `/System/Applications`, `/System/Applications/Utilities`, `~/Applications`, y además `/System/Library/CoreServices/Finder.app`. Bajar un nivel en subcarpetas que no sean `.app` (por ejemplo `/Applications/Setapp/`). No entrar dentro de los `.app`.
- Nombre visible con `FileManager.default.displayName(atPath:)` (localizado, p. ej. "Configuración del Sistema"), sin `.app`.
- **Idioma:** los nombres deben salir en el idioma del usuario (`AppleLanguages` = `es-CL`), igual que en Spotlight y Alfred (`kMDItemDisplayName` = "Configuración del Sistema"). Con `CFBundleDevelopmentRegion` = `es`, la app resolvía el español de España ("Ajustes del Sistema") y "conf" no la encontraba. Arreglo: `CFBundleAllowMixedLocalizations` = true en el Info.plist (y si no alcanza, usar `kMDItemDisplayName` de Spotlight para las apps). Verificarlo con un log de `--debug` del nombre de `/System/Applications/System Settings.app`.
- Se compara contra el nombre localizado **y** contra el nombre en disco (inglés, p. ej. "System Settings").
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
- **Con 1 o 2 caracteres no se consulta Spotlight**: solo apps y elementos conocidos, y el resultado es final al instante. Con 2 letras, Spotlight tarda unos 210 ms aunque se le pidan pocos resultados (el costo es recorrer el índice) y lo que devuelve es ruido. Así la búsqueda se siente instantánea, como Alfred.
- **Etapa A** (desde 3 caracteres): por cada token, `kMDItemDisplayName == "TOKEN*"cdw`, unidos con `&&`. Es rápida y relevante; se muestra en cuanto llega.
- **Etapa B** (desde 3 caracteres, después de A): por cada token, `kMDItemFSName == "*TOKEN*"cd`, unidos con `&&`. Encuentra lo que A no ve (p. ej. `informemensual.pdf` al buscar "mensual"). Se mezcla con A sin duplicados.
- En los tokens hay que escapar `\`, `"`, `*` y `?` con barra invertida.
- **Máximo de resultados adaptativo** según el largo de la consulta: 3 caracteres → 250, 4 o más → 400. Con consultas cortas, Spotlight tarda en juntar 400 resultados arbitrarios; las apps y los conocidos ya cubren lo importante.
- `MDQueryCreate` + `MDQuerySetMaxCount(n)` en cada etapa + `MDQueryExecute(..., kMDQuerySynchronous)` en una cola en segundo plano. Atributos: `kMDItemPath`, `kMDItemDisplayName`, `kMDItemFSName`, `kMDItemLastUsedDate`, `kMDItemContentType`.
- Se descartan los resultados cuya ruta ya esté en el catálogo de apps.
- **Debounce de 30 ms** tras la última tecla antes de lanzar A.
- **Contador de generación:** cada tecla incrementa la generación; un resultado que llega de una generación vieja se descarta.

### 5.3 Mezcla y presentación
- Apps y archivos se rankean juntos (sección 6). Se muestran los 50 mejores.
- Una consulta nueva deja seleccionada la primera fila. Cuando una etapa (A o B) se suma a la misma consulta, se conserva la fila que estaba seleccionada si sigue en la lista.

### 5.4 Respuesta instantánea (que se sienta rápido)
- **Fase instantánea, en cada tecla y en el mismo frame:** se rankea en el hilo principal un conjunto en memoria formado por las apps, los **elementos conocidos** (5.5) y los **archivos de la consulta anterior** (los de A y B). No se vacían los archivos al teclear: el ranking descarta los que ya no coinciden. Así nunca hay parpadeo, y lo que el usuario busca seguido aparece sin esperar a Spotlight.
- Las etapas A y B **reemplazan** el conjunto de archivos cuando llegan. B no borra los resultados de A.
- **Análisis precalculado:** el análisis de cada nombre (normalización, fronteras de palabra, iniciales) se calcula una vez por ruta y se guarda en caché, no en cada tecla. Meta: ranking de 1 000 candidatos en menos de 3 ms.
- **Caché de íconos** (`NSCache` por ruta). Los íconos de las apps se precargan después de escanear el catálogo.
- Con `--debug`: el log registra los ms entre la tecla y el pintado de la fase instantánea, y entre la tecla y el pintado de cada etapa.

### 5.5 Elementos conocidos
Son las rutas que el usuario ya eligió alguna vez (sección 6.1). Viven en memoria y entran como candidatos en **todas** las búsquedas, aunque Spotlight no los devuelva. Con `MDQuerySetMaxCount(400)` y consultas cortas como "pr", Spotlight devuelve una muestra arbitraria, y lo importante podría quedar fuera. Para ellos se leen también `kMDItemUseCount` y `kMDItemLastUsedDate`, en segundo plano. Las rutas que ya no existen se descartan.
- **Cuándo se cargan:** al arrancar, todos; después de cada elección, **solo la ruta elegida**. **No** se recargan al mostrar el panel: algunas rutas (`~/Library/CloudStorage/...`) tardan hasta 8 s en `MDItemCreate`, y recargarlas en cada apertura acumula hilos bloqueados. Como máximo hay una consulta en curso por ruta.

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
- **Uso según macOS** (`kMDItemUseCount`, que Spotlight ya registra; p. ej. `~/Proyectos` tiene 54): **+min(25, 6·log2(1 + useCount))**. `SpotlightQuery` lee este atributo, y el candidato lo lleva como `useCount: Int?`.
- **Aprendizaje por consulta (latching, como Alfred):** si el usuario eligió esta ruta antes con una consulta guardada `k`, y la consulta actual `q` cumple que `k` empieza por `q` o que `q` empieza por `k` (normalizadas): **+min(80, 40 + 20·log2(veces))**. Se toma el mejor `k` que coincida.
- **Aprendizaje general:** **+min(30, 10·log2(1 + veces elegida en total))**
- Ruta con un componente de dependencias, cachés o archivos generados: **−40**. Lista en Core: `Library`, `node_modules`, componente que empieza por `.`, `.app/Contents`, `go/pkg/mod`, `.build`, `target`, `vendor`, `Pods`, `DerivedData`, `__pycache__`, `site-packages`, `venv`, `.venv`, `dist`, `build`. Se compara por componente de ruta, no por subcadena. **Excepciones** (contenido del usuario o apps del sistema, no se penalizan por `Library`): rutas bajo `~/Library/CloudStorage/` (Google Drive, Dropbox…), bajo `~/Library/Mobile Documents/` (iCloud Drive) y los `.app` directamente dentro de `/System/Library/CoreServices/` (p. ej. Finder).
- Profundidad: **−1 por componente de ruta después del 4.º**, con un máximo de −10

El aprendizaje entra al `Ranker` como una instantánea inmutable y `Sendable` (`UsageSnapshot`), así el `Ranker` sigue siendo una función pura.

### 6.1 `UsageStore`: aprendizaje e importación de Alfred
- Cada vez que se **abre, se muestra en Finder o se copia** un resultado, se registra `(consulta normalizada escrita, ruta, fecha)`. Se guarda en `~/Library/Application Support/spotlight-light/usage.json`: por consulta → ruta → `{veces, última}`, y por ruta → `{veces, última}`. La escritura es atómica y en segundo plano.
- **Importación de Alfred (una sola vez, al primer arranque):** se lee `~/Library/Application Support/Alfred/Databases/knowledge.alfdb` en **solo lectura** (`SQLite3` del sistema, URI `file:...?mode=ro&immutable=1`).
  - Tabla `knowledge(item, keyword, ts, hidden)`: 159 filas en esta Mac. Cada fila es una elección.
  - Tabla `latching(item, keyword, strong, ts)`: 58 filas.
  - `item` tiene la forma `features.defaultresults./ruta/absoluta` (carpetas y archivos, 30 filas) o `features.filecache./ruta/absoluta` (sobre todo apps, 94 filas; p. ej. "heav" → Heavyweight, "fin" → Finder). **Se importan los dos prefijos.** Las rutas que empiezan por `/System/Volumes/Data/` se normalizan quitando ese prefijo (es un firmlink: `/System/Volumes/Data/Applications/X.app` → `/Applications/X.app`). Solo se importan rutas que existen. `keyword` es la consulta. `ts` está en segundos desde el 1-1-2001 (`Date(timeIntervalSinceReferenceDate:)`), verificado.
  - Se guarda una marca de versión de importación en `usage.json` (`alfredImportVersion`). La v1 importó solo `defaultresults`. Si la versión guardada es menor que 2, la v2 importa **solo las filas `filecache`**, para no contar dos veces las anteriores. Si el archivo de Alfred no existe, no pasa nada. Nunca se escribe en la base de Alfred.
- Casos que `CoreChecks` debe cubrir:
  - Con una elección guardada "pro" → `~/Proyectos`, la consulta "pr" deja `~/Proyectos` por encima de "Vista Previa" y de "Centro de Impresión".
  - El parseo de `features.defaultresults.` funciona.
  - Una ruta dentro de `go/pkg/mod` queda por debajo del mismo nombre en `~/Documents`.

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
| Tab o → (con autocompletado visible) | Aceptar el autocompletado |
| ⌘, | Abrir los Ajustes (sección 15); oculta el panel |
| Esc | Ocultar |
| ⌘Q | Ocultar, igual que Esc (sección 3) |

Con el mouse: clic selecciona, doble clic abre.

## 8. Fases

1. ✅ **Esqueleto:** Package, Info.plist, build.sh, ciclo de vida (sección 3), atajo y panel. En Core, `TextNormalizer` con sus checks.
2. ✅ **Búsqueda completa:** `AppCatalog`, `SpotlightQuery`, `Ranker`, lista de resultados, teclado (sección 7), debounce y generaciones.
3. (detalle histórico) **Aciertos y velocidad** (motor). Archivos: `SpotlightLightCore/*`, `CoreChecks`, `SearchController.swift` y `AppDelegate.swift`. Incluye las secciones 5.4 (menos la caché de íconos), 5.5, 6 y 6.1.
4. (detalle histórico) **Aspecto y animaciones de Spotlight** (interfaz). Archivos: `SearchPanel.swift`, `SearchViewController.swift`, `ResultRowView.swift`, `Theme.swift` y los nuevos de interfaz (p. ej. `IconCache.swift`). Incluye la sección 4 (diseño, autocompletado, animaciones), la caché de íconos de 5.4 y la tecla Tab/→ de la sección 7.
3. ✅ **Aciertos y velocidad** (incluye 3.1).
4. ✅ **Aspecto y animaciones de Spotlight** (incluye 4.1 y 4.2).
5. ✅ **Instalación y uso diario:** sección 10.
6. **Ícono y tecla fn+F4:** secciones 11 y 12.
7. ✅ **Cuadrícula de apps:** sección 13.
8. **Arquitectura por herramientas:** sección 14 (reorganización sin cambios de comportamiento, salvo ⌘Q).
9. **Herramienta de ventanas:** `docs/WINDOWS.md`.
10. **Historial del portapapeles y Ajustes:** `docs/CLIPBOARD.md` y sección 15. Incluye mover a `SharedKit` lo común de los paneles (`docs/CLIPBOARD.md`, sección 8) y ⌘, en la búsqueda.

Estado: la fase 3 está hecha. Faltan tres correcciones del motor (fase 3.1): importar `filecache` de Alfred (6.1), las excepciones de la penalización por `Library` (6) y la política de carga de elementos conocidos (5.5).

Las fases 3 y 4 pueden hacerse en paralelo **solo si cada una toca únicamente sus archivos** y respeta el contrato entre ambas:
- `SearchCandidate` y `RankedResult` conservan sus campos actuales. Solo se agregan campos nuevos con valor por defecto en el `init`.
- `SearchController.onResults: ([RankedResult], Bool)` no cambia.
- La API de `SearchViewController` que usa `AppDelegate` no cambia: `resetForPresentation(initialQuery:)`, `focusSearchField()`, `updateResults(_:preserveSelection:)`, `handleKeyDown(_:)` y los callbacks `onQueryChange`, `onHeightChange`, `onEscape`, `onQuit`, `onOpen`, `onRevealInFinder` y `onCopyPath`.
- La API de `SearchPanel` que usa `AppDelegate` no cambia: `positionOnActiveScreen(height:)`, `updateHeight(_:)` y `onKeyDown`. La animación de aparición se dispara desde el panel o desde el view controller, no desde `AppDelegate`.
- `Theme.maxResults` y `Theme.panelHeight(forResultCount:)` siguen existiendo.

## 9. Metas de rendimiento

- Fase instantánea (de la tecla al pintado): menos de 8 ms.
- Apps: menos de 5 ms por tecla.
- Primeros resultados de archivos (etapa A): menos de 100 ms después del debounce, para consultas de 3 caracteres o más.
- Aparición del panel (del atajo al primer frame visible): menos de 50 ms.
- Memoria en reposo: menos de 40 MB.
- CPU en reposo: 0 %. Sin timers ni sondeos.
  - **Única excepción:** el historial del portapapeles consulta `NSPasteboard.changeCount` cada 0,5 s, porque macOS no avisa cuando cambia el portapapeles. El usuario lo aceptó si es eficiente: metas y medición en `docs/CLIPBOARD.md`, sección 9. Con el historial apagado en Ajustes, no hay timer.

## 10. Instalación y uso diario (fase 5)

### 10.1 Abrir apps sin "modificarlas"
Al abrir una app con `NSWorkspace.shared.open(url)`, macOS (LaunchServices, dentro de **nuestro** proceso) intenta anotar la fecha de último uso dentro del `.app`. La protección "Gestión de apps" (`kTCCServiceSystemPolicyAppBundles`, desde macOS 13) lo cuenta como modificar otra app: lo bloquea y avisa con "se impidió que Spotlight Light modificara apps". Lo confirmamos en el log del sistema: el cliente era `local.spotlight-light`.
- Las **apps** (`.app`) se abren con `NSWorkspace.shared.openApplication(at:configuration:)` y `NSWorkspace.OpenConfiguration` con `addsToRecentItems = false`. Los archivos y carpetas siguen con `open` normal, porque no están protegidos.
- **No hacer experimentos que copien o lancen apps** (el 2026-11-28, uno así dejó la Calculadora del usuario sin abrir durante un rato). Si `addsToRecentItems = false` alcanza, lo comprueba el usuario usando la app. Si el aviso sigue apareciendo, lo resuelve el permiso de "Gestión de apps" con la firma estable de 10.2.

### 10.2 Firma estable
Con la firma ad-hoc (`codesign --sign -`) cada compilación cambia la firma, y macOS ata los permisos (p. ej. "Gestión de apps") a la firma, así que se pierden en cada compilación.
- `scripts/install.sh` firma con la identidad de la variable `SIGN_IDENTITY`, por defecto **`Dellingeer`**: un certificado autofirmado de firma de código, **genérico, para todas las apps personales del usuario** (certificado autofirmado de firma de código, que el usuario crea una vez en Acceso a Llaveros). Si `codesign --sign "$SIGN_IDENTITY"` falla porque la identidad no existe, usa ad-hoc y avisa cómo crear el certificado. **No usar el comando `security`**: basta con intentar `codesign` y mirar el código de salida.
- `scripts/build.sh` (desarrollo) sigue con ad-hoc.

### 10.3 `scripts/install.sh`
1. `swift build -c release` y arma el bundle, igual que `build.sh`; reutilizar su lógica sin duplicarla, por ejemplo con una función o un argumento.
2. Cierra cualquier instancia (`pkill -f "Spotlight Light.app/Contents/MacOS/SpotlightLight"`, de cualquier ruta).
3. Reemplaza `~/Applications/Spotlight Light.app` y lo firma (10.2).
4. Lo abre con `open "$HOME/Applications/Spotlight Light.app"`.
5. Imprime qué firma usó y si quedó registrado para abrir al iniciar sesión.

### 10.4 Abrir al iniciar sesión
- `SMAppService.mainApp.register()` al arrancar, **solo si la app corre desde `~/Applications` o `/Applications`**, nunca desde `build/`. Si ya está registrada, no hace nada. Registrar en el log el estado (`SMAppService.mainApp.status`).
- Argumento `--unregister-login-item`: llama a `unregister()`, registra el resultado y termina sin mostrar nada.

### 10.5 `scripts/uninstall.sh`
Cierra la app, ejecuta la instalada con `--unregister-login-item` y borra `~/Applications/Spotlight Light.app`. **Conserva** `~/Library/Application Support/spotlight-light/` (incluido el historial del portapapeles) y los Ajustes salvo que se pase `--purge`, que borra esa carpeta y también los Ajustes (`defaults delete local.spotlight-light`).

## 11. Ícono: el mayordomo

**Fuente del diseño: `Resources/AppIcon.svg`** (1024 × 1024, vectorial). Lo diseñó Claude a pedido del usuario, después de dos versiones dibujadas por código que no le gustaron. **Los cambios de diseño se hacen editando el SVG**, no el script.
- **Diseño actual (simple, "aire de mayordomo"):** inspirado en la sobriedad del ícono de Acceso a Llaveros. Lleva un cuerpo de ícono de macOS grafito (degradado `#6A6D74` → `#2A2C31`, con un bisel claro sutil) y **solo tres piezas metálicas** que juntas forman la cara de un caballero: **monóculo dorado** con lente de vidrio y brillo (el acento: buscar), **bigote de manubrio** plateado y **pajarita** plateada. Las sombras son copias desplazadas al 30 %, sin desenfoque. No hay caricatura ni personaje: el usuario descartó dos versiones de caricatura, una tipo Jenkins entre ellas. La variante "todo plateado" quedó como alternativa: se obtiene cambiando el trazo del anillo de `url(#gold)` a `url(#silverring)`.
- `scripts/make-icon.swift` dibuja el SVG con `NSImage` (sin dependencias) en todos los tamaños del iconset, arma **`Resources/AppIcon.icns`** con `iconutil` y deja la vista previa en `build/AppIcon-preview.png`. Uso: `swift scripts/make-icon.swift` desde la raíz.
- `Info.plist`: `CFBundleIconFile` = `AppIcon`. `build.sh` copia el `.icns` al bundle.
- Requisito de lectura: a 32 px tiene que distinguirse el monóculo dorado sobre el grafito, con el bigote y la pajarita debajo.

## 12. Tecla de Apps: fn+F4

El usuario tiene activado "Usar F1, F2… como teclas de función estándar" (`com.apple.keyboard.fnState = 1`). Por eso **fn+F4** activa la tecla especial de la lupa (uso HID de consumidor `0xC00000221`, "AC Search"), que abre el Spotlight de macOS. Quiere que **fn+F4 abra la cuadrícula de apps**: en macOS 26 es `/System/Applications/Apps.app`, porque Launchpad ya no existe.
- **Reasignación con `hidutil`:** la tecla de la lupa (`0xC00000221`) pasa a **F18** (`0x70000006D`), una tecla que no existe en el teclado y no choca con nada. F4 sin fn sigue siendo F4. Hoy no hay ninguna reasignación (`UserKeyMapping` = null) ni Karabiner.
  - Persistencia: LaunchAgent `~/Library/LaunchAgents/local.spotlight-light.keymap.plist` con `RunAtLoad`, que ejecuta `/usr/bin/hidutil property --set '{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0xC00000221,"HIDKeyboardModifierMappingDst":0x70000006D}]}'`.
  - `install.sh` lo instala y lo aplica en el momento, **solo** si instala en `~/Applications` o `/Applications` (igual que el login item). Con `INSTALL_DIR` de prueba no toca nada.
  - `uninstall.sh` borra el LaunchAgent y, si la reasignación vigente es exactamente la nuestra, la limpia (`UserKeyMapping` = `[]`).
- **En la app:** un segundo atajo de Carbon, **F18 sin modificadores**, que abre `Apps.app` con `openApplication` y `addsToRecentItems = false`. Si `Apps.app` no existe, se registra en el log y no se hace nada. `HotKey` se generaliza (tecla, modificadores e id por instancia) sin duplicar código. Si no se puede registrar F18, solo se registra en el log; no hay alerta.
- **Prohibido en pruebas automáticas:** abrir `Apps.app`, simular teclas o aplicar `hidutil`. Eso lo prueba el usuario. Las pruebas solo comprueban en el log que F18 quedó registrado.

## 13. Cuadrícula de apps (fase 7)

Con el campo vacío, el panel muestra las apps en cuadrícula, como la vista Apps de macOS 26 (`Apps.app`), pero sin lo que sobra: **sin pestañas de categorías, sin menú "…" y sin otro campo de búsqueda**. El campo de arriba sigue siendo el de siempre. En cuanto se escribe la primera letra, la cuadrícula desaparece y se ven los resultados de apps y archivos como hasta ahora. Si se borra todo, vuelve la cuadrícula. Es lo que tiene Apps y le falta a nuestro buscador (ver apps sin escribir), sin perder lo que Apps no tiene (buscar archivos).

### 13.1 Contenido
- **Fila 1, "frecuentes":** las 6 apps que más se usan, en orden de uso (la más usada a la izquierda). Debajo va una línea separadora como la de la lista (`#DCDCDE`, 1 pt, con 20 pt de margen a cada lado).
- **Resto:** **todas** las apps del catálogo (5.1) en orden alfabético por nombre visible (`localizedStandardCompare`, así "Ajedrez" va antes de "App Store" y no importan mayúsculas ni tildes). Las frecuentes también aparecen en su lugar alfabético, igual que en Apps.
- **Se excluye** Spotlight Light (su propio bundle id). Lo demás del catálogo entra tal cual.
- **Uso de cada app:** se combinan dos fuentes, sin pedir permisos nuevos:
  - Spotlight: `kMDItemUseCount` y `kMDItemLastUsedDate`. macOS los actualiza cada vez que se abre una app, venga de donde venga (Dock, Finder o este panel). Ejemplo medido: WhatsApp 2657, Obsidian 965, Ghostty 768. Se obtienen con **una sola** consulta `MDQuery` sincrónica, `kMDItemContentType == "com.apple.application-bundle"` (unos 350 resultados en ~15 ms), en la cola del catálogo, justo después de cada escaneo de apps. Se cruza por ruta y se guarda en `SearchCandidate.useCount` y `lastUsed` de cada app (campos que ya existen). Si la consulta falla, se sigue sin esos datos.
  - `UsageStore.byPath` (elecciones en este panel más lo importado de Alfred).
- **Puntaje de frecuentes** (función pura en Core, probada en `CoreChecks`):
  - `usos = max(useCount de Spotlight, count de UsageStore)`
  - `último = el más reciente de los dos lastUsed`
  - `puntaje = log2(1 + usos) × peso(último)`, con peso 1,0 si la última apertura fue hace ≤ 1 día, 0,7 si fue hace ≤ 7 días, 0,4 si fue hace ≤ 30 días, 0,15 si fue antes y 0 si no hay datos.
  - Desempate por nombre. Una app con puntaje 0 no entra en frecuentes (puede haber menos de 6).
- Archivo nuevo en Core, `AppGrid.swift`: `AppGrid.content(apps:usage:now:excludingBundlePath:) -> AppGridContent`, donde `AppGridContent` es `Equatable` y tiene `frequent: [SearchCandidate]` y `all: [SearchCandidate]`. Se prueba en `CoreChecks`: orden alfabético con tildes y mayúsculas; mezcla de las dos fuentes; peso por antigüedad (una app muy usada hace un año queda bajo una usada hoy); máximo 6; exclusión de la propia app; sin datos → frecuentes vacío.

### 13.2 Diseño
Mismo panel, mismos colores y mismo ancho (**640 pt**). La vista Apps de macOS mide unos 840 pt de ancho; la nuestra no cambia de ancho al pasar de cuadrícula a resultados, solo de alto. Constantes en `Theme.swift`:

| Elemento | Valor |
|---|---|
| Columnas | 6. Celda de 100 × 96 pt, con 20 pt de margen lateral (20 + 6 × 100 + 20 = 640) |
| Ícono | 56 × 56 pt, centrado en horizontal, a 10 pt del borde superior de la celda |
| Nombre | 12 pt regular, `#1D1D1F`, una línea centrada, truncada al final ("Configuración d…"), 6 pt bajo el ícono, con 6 pt de margen a cada lado de la celda |
| Separador bajo la barra | El mismo de la lista, visible siempre que se vea la cuadrícula |
| Margen | 10 pt sobre la fila de frecuentes. Separador de frecuentes con 8 pt arriba y 8 pt abajo |
| Selección | El mismo fondo de la lista (`#DADADC`, esquinas de 12 pt) del tamaño de la celda, inset 2 pt. Se desliza con la misma animación de 80 ms |
| Alto del panel con cuadrícula | **526 pt**, igual que la lista con 8 filas. Así, al escribir, el panel no salta de golpe. Queda visible la fila de frecuentes y algo más de 3 filas del resto; se nota que hay scroll. La cuadrícula ocupa todo lo que hay bajo el separador de la barra |
| Scroll | Vertical, con scroller *overlay* y sin rebote horizontal. Vuelve arriba cada vez que se abre el panel |
| Barra de búsqueda | Sin cambios. Placeholder "Buscar apps y archivos". Sin ícono a la derecha mientras se ve la cuadrícula |

- Con frecuentes vacío (sin datos), no hay fila de frecuentes ni separador: la cuadrícula empieza directamente con todas las apps.

### 13.3 Comportamiento y teclado
- **Selección inicial: ninguna.** Así, ⌘Space seguido de ↩ por accidente no abre nada. La primera flecha (↓, →, ↑ o ←) selecciona la primera frecuente (o la primera app si no hay frecuentes).
- **Flechas:** mueven la selección en 2D. ↓ pasa a la misma columna de la fila siguiente (de la fila de frecuentes a la primera fila del resto). Si la fila siguiente es más corta, va a su última celda. → y ← avanzan y retroceden en orden de lectura (al llegar al borde, pasan a la fila siguiente o anterior). ⌃N y ⌃P equivalen a ↓ y ↑. La selección siempre queda visible (scroll automático).
- **↩** abre la app seleccionada. **⌘↩** la muestra en Finder. **⌘C** copia su ruta. Las tres hacen lo mismo que en la lista (incluido `recordSelection` y ocultar el panel).
- **⌘1…⌘6** abren la frecuente N. Sin indicadores visuales: los atajos no se muestran.
- **Tab** no hace nada. **Esc**, **⌘Q** y clic fuera funcionan como siempre.
- **Mouse:** un clic abre la app, como en Apps y Launchpad. El scroll con trackpad o rueda funciona.
- **Escribir:** cualquier carácter pasa a los resultados de búsqueda. El cambio es inmediato: la cuadrícula se oculta y la lista se pinta en el mismo frame, sin animación de cruce. El alto se ajusta con las reglas de la sección 4, "Altura estable". Al borrar hasta dejar el campo vacío, se ve de nuevo la cuadrícula (sin selección y con el scroll arriba), y el panel vuelve a 526 pt al instante.
- `--show` sin `--query` abre con la cuadrícula. `--show --query x` abre con resultados, como hoy.
- **Abrir desde la cuadrícula** registra la elección solo por ruta (cuenta y fecha en `byPath`), no como consulta. Revisar que `recordSelection` con consulta vacía no ensucie `byQuery`.

### 13.4 Rendimiento
- **Sin retraso al abrir:** la cuadrícula se pinta en el primer frame con el contenido de la última vez, que se guarda en memoria. Después, `refreshAppCatalog` (que ya corre en cada apertura) recalcula el contenido en segundo plano. Solo se recarga la cuadrícula si el `AppGridContent` nuevo es **distinto** del anterior, para que no parpadee. Si cambia mientras el usuario tiene una celda seleccionada, se conserva la selección por ruta (si la app sigue estando).
- La primera vez, mientras no hay catálogo, el panel abre con la cuadrícula vacía y la llena cuando llega el catálogo (milisegundos).
- **Celdas reutilizadas:** `NSCollectionView` con `NSCollectionViewFlowLayout` (2 secciones: frecuentes y todas). Solo se crean las vistas visibles. Íconos de `IconCache`, ya precargados tras el escaneo.
- Metas: panel visible con la cuadrícula en menos de 50 ms desde el atajo (igual que la sección 9). Scroll fluido. Sin timers nuevos y CPU en 0 % en reposo.
- **Archivos sugeridos:** `Sources/SpotlightLightCore/AppGrid.swift` (lógica pura), `Sources/SpotlightLight/AppGridView.swift` (scroll, colección, selección y teclado de la cuadrícula) y `Sources/SpotlightLight/AppGridItem.swift` (celda). `SearchViewController` alterna entre la cuadrícula y la lista según `typedQuery.isEmpty`. `SearchController` publica el contenido con un callback nuevo, `onAppGridChange: (AppGridContent) -> Void`, y `AppDelegate` lo conecta.
- **fn+F4 (sección 12) no cambia:** sigue abriendo `Apps.app`.

## 14. Arquitectura por herramientas (fase 8)

Spotlight Light deja de ser solo un buscador: es el **mayordomo** del usuario, una sola app de barra (sin Dock) que aloja varias **herramientas** de calidad de vida. Hoy son la búsqueda (con la cuadrícula de apps), la gestión de ventanas y el historial del portapapeles. Más adelante podría sumarse, por ejemplo, un limpiador de apps. Cada herramienta vive separada en el repositorio, con su lógica pura probada aparte.

### 14.1 Por qué una sola app
- Un solo proceso residente, un solo permiso por tipo (Accesibilidad, Acceso total al disco), un solo login item y una sola firma.
- Las herramientas comparten utilidades (atajos de Carbon, permisos y logs) sin duplicar código.
- El nombre de la app, su bundle id (`local.spotlight-light`) y el ejecutable (`SpotlightLight`) **no cambian**. Si cambiaran, macOS pediría todos los permisos de nuevo. Renombrar la app queda para más adelante, si el usuario lo pide.

### 14.2 Estructura del repositorio
```
Package.swift
Sources/
  App/                          target ejecutable "SpotlightLight": main.swift y AppDelegate.
                                Ciclo de vida, instancia única, argumentos, login item, tecla F18 → Apps.app.
                                Crea las herramientas y les llama start()/stop(). Nada de lógica de herramientas.
                                Ventana de Ajustes y sus valores guardados (sección 15).
  Shared/                       target "SharedKit" (AppKit/Carbon): HotKey, permiso de Accesibilidad, la
                                constante del subsystem de logs y, desde la fase 10, FloatingPanel, las
                                vistas de superficie y PanelStyle. Lo que usan dos o más herramientas.
  Tools/
    Search/
      SearchCore/               target "SearchCore" (sin AppKit): TextNormalizer, Ranker, AppCatalog,
                                SpotlightQuery, UsageStore, AppGrid (lo que antes era SpotlightLightCore)
      SearchTool/               target "SearchTool" (AppKit): SearchTool (panel, ⌘Space, abrir/mostrar/copiar,
                                monitor de clics), SearchController, SearchPanel, SearchViewController,
                                ResultRowView, AppGridView, AppGridItem, IconCache y Theme
    Windows/
      WindowsCore/              target "WindowsCore" (sin AppKit): geometría pura (ver docs/WINDOWS.md)
      WindowsTool/              target "WindowsTool" (AppKit + Accesibilidad): atajos, arrastre y vista previa
    Clipboard/
      ClipboardCore/            target "ClipboardCore" (sin AppKit): historial, política, formato y disco
                                (ver docs/CLIPBOARD.md)
      ClipboardTool/            target "ClipboardTool" (AppKit): vigilancia, ⌘⇧V, panel y pegar
  CoreChecks/                   ejecutable de pruebas: main.swift (runner y resumen), SearchChecks.swift,
                                WindowsChecks.swift y ClipboardChecks.swift. Depende solo de los targets *Core
```
- **Reglas de dependencia:** `App` → `*Tool` → `*Core` y `SharedKit`. Una herramienta **nunca** importa otra herramienta. Los `*Core` no importan AppKit ni `SharedKit`. `CoreChecks` solo depende de los `*Core`.
- **Contrato de una herramienta:** una clase `@MainActor` con `start()` (registra sus atajos y monitores) y `stop()` (los quita), creada por `AppDelegate`. Con tres herramientas sigue sin hacer falta un protocolo común: `AppDelegate` las llama una por una.
- **Ids de atajos de Carbon** (para que no choquen): App 1–9 (F18 = 2), Search 10–19 (⌘Space = 10), Windows 20–39, Clipboard 40–49 (⌘⇧V = 40).
- **Logs:** subsystem `local.spotlight-light` y una categoría por herramienta (`app`, `search`, `windows` y `clipboard`). Los Ajustes registran en `app`.
- **Documentación:** `docs/SPEC.md` sigue siendo la spec general y la de la búsqueda (secciones 1–14). Cada herramienta nueva tiene su propio documento: `docs/WINDOWS.md` y `docs/CLIPBOARD.md`.
- **Para agregar una herramienta** (por ejemplo, el limpiador): `Sources/Tools/Cleaner/CleanerCore` + `CleanerTool`, sus targets en `Package.swift`, su documento `docs/CLEANER.md`, sus checks en `CoreChecks/CleanerChecks.swift` y una línea en `AppDelegate` para crearla y arrancarla.

### 14.3 Reorganización (fase 8)
- Es una mudanza **sin cambios de comportamiento** (salvo ⌘Q, sección 3). Hay que usar `git mv` para conservar el historial. El ejecutable y el bundle no cambian, y `scripts/build.sh` sigue funcionando sin tocarlo (usa el producto `SpotlightLight`).
- `AppDelegate` pierde todo lo de búsqueda (panel, bindings, abrir, Finder, copiar y monitor de clics), que pasa a `SearchTool`. `--show` y `--query` se le pasan a `SearchTool`.
- Lo que hoy es `public` en `SpotlightLightCore` sigue siendo `public` en `SearchCore`. Los tipos de la interfaz que use `App` (`SearchTool`) pasan a ser `public`.

## 15. Ajustes (fase 10)

La app no tiene Dock ni barra de menú, pero necesita un lugar para sus opciones, como todas. Hoy solo hay opciones del historial del portapapeles; las de otras herramientas se agregan como secciones nuevas de la misma ventana cuando hagan falta, no antes.

### 15.1 Cómo se abre
- **⌘,** con el panel de búsqueda o el del portapapeles abierto (oculta el panel). `SearchTool` y `ClipboardTool` exponen `onOpenSettings`, y `AppDelegate` lo conecta.
- **Abriendo la app cuando ya está abierta** (Finder, nuestro buscador u `open`): ver sección 3.
- `--settings` al arrancar.

### 15.2 Ventana
- `NSWindow` normal (no el estilo de los paneles): con título "Ajustes de Spotlight Light", se puede cerrar pero no redimensionar, sigue la apariencia del sistema y mide **460 pt** de ancho. Se centra en la pantalla del mouse. Se crea una sola vez (`isReleasedWhenClosed = false`) y se reutiliza.
- Al abrirse: `NSApp.activate()` y `makeKeyAndOrderFront`. **Esc, ⌘W y ⌘Q la cierran** (la app no tiene menú, así que la ventana maneja esas teclas). Al cerrarse, `NSApp.hide(nil)` devuelve el foco a la app anterior.
- Los cambios se aplican **al instante**, sin botón de guardar, como en Configuración del Sistema.

### 15.3 Contenido
**Portapapeles** (título de sección, 13 pt semibold):
- Casilla **"Guardar el historial del portapapeles"**, activada por defecto. Debajo, en 11 pt `secondaryLabelColor`: "Ábrelo con ⌘⇧V. Mientras esté activo, ⌘⇧V no llega a las demás apps. No se guarda lo que las apps de contraseñas marcan como privado."
  - Activarla: `clipboardTool.start()`. Apagarla: `clipboardTool.stop()`. El historial guardado se conserva.
- **"Conservar durante:"** menú con 24 horas, 7 días, 1 mes (por defecto) y 3 meses. Desactivado (gris) mientras la casilla esté apagada. Al cambiarlo se recorta el historial al instante.
- Botón **"Borrar historial…"**, siempre activo (también con el historial apagado, porque lo guardado sigue en disco). Pide confirmación con una hoja: "¿Borrar todo el historial del portapapeles?", "Se borran todos los textos, imágenes y archivos guardados. No se puede deshacer.", con los botones "Borrar" (destructivo) y "Cancelar". Llama a `clipboardTool.clearHistory()`, que borra el JSON y las imágenes aunque la herramienta esté detenida.

### 15.4 Valores guardados
- En `UserDefaults.standard` (dominio `local.spotlight-light`), con las claves y valores por defecto juntos en `Sources/App/AppSettings.swift`:
  - `clipboard.enabled`: `Bool`, por defecto `true`;
  - `clipboard.retentionDays`: `Int`, uno de 1, 7, 30 y 90, por defecto 30. Cualquier otro valor cuenta como 30.
- Al arrancar, `AppDelegate` lee los valores y solo arranca el historial si está activado.
- Cada cambio se registra en el log (categoría `app`): activado o apagado, plazo nuevo e historial borrado.
- **Archivos:** `Sources/App/AppSettings.swift` y `Sources/App/SettingsWindowController.swift`.

