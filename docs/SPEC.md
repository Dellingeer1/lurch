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
  - `--query <texto>`: junto con `--show`, rellena el campo y lanza la búsqueda al mostrar el panel (para probar y sacar capturas).
  - `--unregister-login-item`: quita la app del inicio de sesión y termina (ver 10.4).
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

Todo el texto se compara normalizado: minúsculas, sin diacríticos (`folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)`), separado en tokens por espacios. Consulta vacía → sin resultados.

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
| Esc | Ocultar |
| ⌘Q | Cerrar la app |

Con el mouse: clic selecciona, doble clic abre.

## 8. Fases

1. ✅ **Esqueleto:** Package, Info.plist, build.sh, ciclo de vida (sección 3), atajo y panel. En Core, `TextNormalizer` con sus checks.
2. ✅ **Búsqueda completa:** `AppCatalog`, `SpotlightQuery`, `Ranker`, lista de resultados, teclado (sección 7), debounce y generaciones.
3. (detalle histórico) **Aciertos y velocidad** (motor). Archivos: `SpotlightLightCore/*`, `CoreChecks`, `SearchController.swift` y `AppDelegate.swift`. Incluye las secciones 5.4 (menos la caché de íconos), 5.5, 6 y 6.1.
4. (detalle histórico) **Aspecto y animaciones de Spotlight** (interfaz). Archivos: `SearchPanel.swift`, `SearchViewController.swift`, `ResultRowView.swift`, `Theme.swift` y los nuevos de interfaz (p. ej. `IconCache.swift`). Incluye la sección 4 (diseño, autocompletado, animaciones), la caché de íconos de 5.4 y la tecla Tab/→ de la sección 7.
3. ✅ **Aciertos y velocidad** (incluye 3.1).
4. ✅ **Aspecto y animaciones de Spotlight** (incluye 4.1 y 4.2).
5. **Instalación y uso diario:** sección 10.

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

## 10. Instalación y uso diario (fase 5)

### 10.1 Abrir apps sin "modificarlas"
Al abrir una app con `NSWorkspace.shared.open(url)`, macOS (LaunchServices, dentro de **nuestro** proceso) intenta anotar la fecha de último uso dentro del `.app`. La protección "Gestión de apps" (`kTCCServiceSystemPolicyAppBundles`, desde macOS 13) lo cuenta como modificar otra app: lo bloquea y avisa con "se impidió que Spotlight Light modificara apps". Lo confirmamos en el log del sistema: el cliente era `local.spotlight-light`.
- Las **apps** (`.app`) se abren con `NSWorkspace.shared.openApplication(at:configuration:)` y `NSWorkspace.OpenConfiguration` con `addsToRecentItems = false`. Los archivos y carpetas siguen con `open` normal, porque no están protegidos.
- **No hacer experimentos que copien o lancen apps** (el 2026-11-28, uno así dejó la Calculadora del usuario sin abrir durante un rato). Si `addsToRecentItems = false` alcanza, lo comprueba el usuario usando la app. Si el aviso sigue apareciendo, lo resuelve el permiso de "Gestión de apps" con la firma estable de 10.2.

### 10.2 Firma estable
Con la firma ad-hoc (`codesign --sign -`) cada compilación cambia la firma, y macOS ata los permisos (p. ej. "Gestión de apps") a la firma, así que se pierden en cada compilación.
- `scripts/install.sh` firma con la identidad **`Spotlight Light Local`** (certificado autofirmado de firma de código, que el usuario crea una vez en Acceso a Llaveros). Si `codesign --sign "Spotlight Light Local"` falla porque la identidad no existe, usa ad-hoc y avisa cómo crear el certificado. **No usar el comando `security`**: basta con intentar `codesign` y mirar el código de salida.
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
Cierra la app, ejecuta la instalada con `--unregister-login-item` y borra `~/Applications/Spotlight Light.app`. **Conserva** `~/Library/Application Support/spotlight-light/` salvo que se pase `--purge`.
