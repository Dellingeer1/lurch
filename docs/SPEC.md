# Lurch — especificación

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
| App | `Lurch.app`, bundle id `io.github.dellingeer1.lurch`, `LSUIElement = true` (sin Dock ni menú de app, salvo mientras los Ajustes están abiertos: sección 15.2). Desde la fase 11 tiene un ícono en la barra de menús (sección 16) |
| Destino | macOS 14+, arm64 |
| Distribución | Código abierto (MIT) en `github.com/Dellingeer1/lurch`. Cada versión es una release de GitHub con `Lurch-<versión>.zip`, firmado con el certificado estable (10.2). La app se actualiza sola desde ahí (sección 17) |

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
- `applicationShouldHandleReopen` (abrir la app desde Finder, desde nuestro buscador o con `open "Lurch.app"` cuando ya está abierta) → abre los **Ajustes** (sección 15). Hasta la fase 9 mostraba el panel de búsqueda. Es lo que hacen las apps de barra sin ícono, como Rectangle: abrirla otra vez es la forma de llegar a sus ajustes.
- **Abrirla cuando no está corriendo** (desde la fase 11) también abre los Ajustes, salvo que arranque al iniciar sesión o con `--show` o `--show-clipboard` (sección 16.2). Así el usuario nunca necesita comandos: abre la app, ve sus Ajustes, cierra la ventana y la app sigue corriendo.
- **Argumentos de lanzamiento:**
  - `--show`: muestra el panel al arrancar. En este modo, si el atajo no se puede registrar, solo se registra en el log (sin alerta), para poder probar la interfaz aunque Alfred tenga ⌘Space.
  - `--debug`: registra en el log los tiempos de cada etapa de búsqueda.
  - `--query <texto>`: junto con `--show`, rellena el campo y lanza la búsqueda al mostrar el panel (para probar y sacar capturas).
  - `--unregister-login-item`: quita la app del inicio de sesión y termina (ver 10.4).
  - `--settings`: abre los Ajustes al arrancar (sección 15).
  - `--show-clipboard` y `--clipboard-dir <ruta>`: del historial del portapapeles (`docs/CLIPBOARD.md`, sección 10.1).
  - `--update-feed <url>`, `--install-update` y `--test-update-toast <versión>`: del actualizador, solo para pruebas (sección 17.7).
- **Fallo al registrar ⌘Space** (sin `--show`): log de error + `NSAlert` en español ("⌘Space está ocupado por otra app, probablemente Alfred. Quítaselo en Alfred → Preferencias → General → Alfred Hotkey y vuelve a abrir Lurch") y luego termina.
- Logs con `os.Logger`, subsystem `io.github.dellingeer1.lurch`.
- **⌘Q** con el panel abierto **solo oculta el panel**, igual que Esc (cambio de la fase 8). Antes cerraba la app entera, y el usuario se quedó sin ⌘Space ni fn+F4 por un ⌘Q accidental; ahora la app aloja varias herramientas (búsqueda y ventanas) y cerrarla por error deja todo sin funcionar. Para cerrarla de verdad: **"Salir de Lurch"** en el menú del ícono de la barra de menús (sección 16.1), `osascript -e 'quit app id "io.github.dellingeer1.lurch"'` (el evento de salir de Apple llega a `NSApplication` aunque la app no tenga menú) o `./scripts/uninstall.sh`.
- **Fallo al registrar el atajo de una herramienta:** nunca cierra la app. Si ⌘Space no se puede registrar, se muestra la alerta y la app sigue corriendo con las demás herramientas.

## 4. Panel

### Comportamiento
- `NSPanel` con `styleMask [.borderless, .nonactivatingPanel]`, `canBecomeKey` = true, `isFloatingPanel` = true, `hidesOnDeactivate` = false, `collectionBehavior [.canJoinAllSpaces, .fullScreenAuxiliary]`, nivel suficiente para verse sobre apps a pantalla completa.
- La idea es que el panel reciba el teclado **sin activar la app**, para que el foco vuelva solo a la app anterior al cerrarlo. Si en la práctica el campo no recibe teclado, el plan B es `NSApp.activate()` al mostrar y `NSApp.hide(nil)` al ocultar. Documenta cuál quedó.
- ⌘Space alterna: si está visible, lo oculta.
- Al mostrarse: aparece en la pantalla donde está el mouse, centrado en horizontal, con el borde superior al 22 % del alto de `visibleFrame`. Crece hacia abajo; el borde superior no se mueve. El campo queda vacío y con foco, y debajo aparece la **cuadrícula de apps** (sección 13).
- Se oculta con Esc, al hacer clic fuera (`windowDidResignKey` y además un monitor global de clics como respaldo) y justo antes de ejecutar cualquier acción.

### Editor de campo literal (`FloatingPanel` / `LiteralFieldEditor`)
Lo pidió el usuario el 2026-12-12, porque `g wikipedia` quedaba `G wikipedia`. Se atribuyó a la opción de macOS "Usar mayúscula inicial automáticamente" (encendida en el Mac del usuario), pero la causa real era el autocompletado en línea, que reemplazaba lo escrito por el prefijo del nombre de la app; se corrigió después de la 1.2.9 (ver "Autocompletado en línea"). Este editor se mantiene como protección: sigue impidiendo que macOS cambie lo que se escribe. El intento anterior de configurar el editor en `SearchViewController.focusSearchField()` (publicado en la 1.2.7) se quitó.
- **Dónde aplica:** a los campos de texto de los paneles flotantes (`SearchTool` y filtro de `ClipboardTool`), a través de `FloatingPanel.fieldEditor(_:for:)`, que crea y reutiliza un `LiteralFieldEditor` (`Sources/Shared/LiteralFieldEditor.swift`, subclase `@MainActor` de `NSTextView` en `SharedKit`) cuando el objeto es un `NSTextField`. La ventana de Ajustes es una `NSWindow` normal y no cambia.
- **Opciones desactivadas al crear el editor (`isFieldEditor = true`):** `enabledTextCheckingTypes = 0`, corrección ortográfica y revisión continua/gramatical (`isAutomaticSpellingCorrectionEnabled`, `isContinuousSpellCheckingEnabled`, `isGrammarCheckingEnabled`), reemplazo de texto (`isAutomaticTextReplacementEnabled`), comillas y guiones inteligentes (`isAutomaticQuoteSubstitutionEnabled`, `isAutomaticDashSubstitutionEnabled`), detección de datos y enlaces (`isAutomaticDataDetectionEnabled`, `isAutomaticLinkDetectionEnabled`), completado de texto (`isAutomaticTextCompletionEnabled`), predicción en línea (`inlinePredictionType = .no`) y, desde macOS 15, Writing Tools (`writingToolsBehavior = .none`) y completado de expresiones matemáticas (`mathExpressionCompletionType = .no`).
- **Red de seguridad en `shouldChangeText(in:replacementString:)`:** rechaza todo cambio con `replacementString` no nulo y `affectedCharRange.length > 0` donde `affectedCharRange != selectedRange()` y el texto nuevo tenga el mismo largo (`NSString`) y solo cambie mayúsculas o minúsculas respecto al texto ya escrito (`existingText != replacementString` y `existingText.caseInsensitiveCompare(replacementString) == .orderedSame`). Así bloquea cambios automáticos retroactivos (como `g` → `G` al teclear espacio), mientras que escribir con Shift, pegar, borrar o escribir sobre una selección siguen funcionando igual.
- **Pruebas:** la lógica de "solo mayúsculas" está en `SharedKit` (depende de AppKit) y no puede probarse en `CoreChecks`. Prueba manual del usuario: con "Usar mayúscula inicial automáticamente" encendida, escribir `g wikipedia` en el buscador y en el filtro del portapapeles queda en minúscula; con Shift sí sale mayúscula.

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
- Si el **nombre del primer resultado** empieza por lo escrito (comparación normalizada) y la última edición fue una inserción (no un borrado), el campo muestra **lo escrito tal cual** (con sus mayúsculas y tildes) seguido de la **cola** del nombre: con `g` y "Google Chrome" muestra `g` + `oogle Chrome`. La cola queda **seleccionada**, así que la siguiente tecla la reemplaza. Detrás va una etiqueta gris " — Abrir" en `tertiaryLabelColor`.
  - Corrección del 2026-12-12: hasta la 1.2.9 el campo mostraba el nombre completo del candidato, así que el prefijo escrito se reemplazaba por el del nombre (`g` → `G`) y quedaba como texto escrito al seguir tecleando (`g wikipedia` terminaba en `G wikipedia`).
  - La lógica pura está en `SearchCore/InlineAutocomplete.swift`: `InlineAutocomplete.match(typed:candidateName:) -> InlineAutocompleteMatch?` devuelve el texto mostrado (`typed` + cola) y el rango seleccionado (desde el largo UTF-16 de `typed`, toda la cola), o `nil` si no es prefijo o no queda cola. Se prueba en `CoreChecks` (`g`/"Google Chrome", `cafe`/"Café Mocha" precompuesto y descompuesto, `GO`/"Google Chrome", prefijo igual al nombre, vacío y no prefijo).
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
- Cada vez que se **abre, se muestra en Finder o se copia** un resultado, se registra `(consulta normalizada escrita, ruta, fecha)`. Se guarda en `~/Library/Application Support/Lurch/usage.json`: por consulta → ruta → `{veces, última}`, y por ruta → `{veces, última}`. La escritura es atómica y en segundo plano.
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
11. **Barra de menús, arranque y Ajustes completos:** sección 16 y la sección 15 reescrita.
12. **Actualizaciones y publicación:** sección 17. Con esto sale la versión 1.1.0, la primera pública y de código abierto.
13. **Íconos de la barra de menús:** `docs/MENUBAR.md`. Reemplaza a Hidden Bar. Sale en la versión 1.2.0; en la 1.2.2 el botón pasa del mayordomo a una flecha propia.
14. **Búsquedas web (`g` y `c`):** sección 19.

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
  - El actualizador **no** usa timers: revisa al arrancar y al despertar el Mac, como mucho una vez al día (sección 17.3).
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
2. Cierra cualquier instancia (`pkill -f "Lurch.app/Contents/MacOS/Lurch"`, de cualquier ruta).
3. Reemplaza `~/Applications/Lurch.app` y lo firma (10.2).
4. Lo abre con `open "$HOME/Applications/Lurch.app"`.
5. Imprime qué firma usó y si quedó registrado para abrir al iniciar sesión.

### 10.4 Abrir al iniciar sesión
> **Desde la fase 11 lo decide el ajuste "Abrir al iniciar sesión" (sección 16.3).** Por defecto sigue activado, así que sin tocar nada el comportamiento es el mismo.

- `SMAppService.mainApp.register()` al arrancar, **solo si la app corre desde `~/Applications` o `/Applications`**, nunca desde `build/`. Si ya está registrada, no hace nada. Registrar en el log el estado (`SMAppService.mainApp.status`).
- Argumento `--unregister-login-item`: llama a `unregister()`, registra el resultado y termina sin mostrar nada.

### 10.5 `scripts/uninstall.sh`
Cierra la app, ejecuta la instalada con `--unregister-login-item` y borra `~/Applications/Lurch.app`. **Conserva** `~/Library/Application Support/Lurch/` (incluido el historial del portapapeles) y los Ajustes salvo que se pase `--purge`, que borra esa carpeta y también los Ajustes (`defaults delete io.github.dellingeer1.lurch`).

## 11. Ícono: el mayordomo

**Fuente del diseño: `Resources/AppIcon.svg`** (1024 × 1024, vectorial). Lo diseñó Claude a pedido del usuario, después de dos versiones dibujadas por código que no le gustaron. **Los cambios de diseño se hacen editando el SVG**, no el script.
- **Diseño actual (simple, "aire de mayordomo"):** inspirado en la sobriedad del ícono de Acceso a Llaveros. Lleva un cuerpo de ícono de macOS grafito (degradado `#6A6D74` → `#2A2C31`, con un bisel claro sutil) y **solo tres piezas metálicas** que juntas forman la cara de un caballero: **monóculo dorado** con lente de vidrio y brillo (el acento: buscar), **bigote de manubrio** plateado y **pajarita** plateada. Las sombras son copias desplazadas al 30 %, sin desenfoque. No hay caricatura ni personaje: el usuario descartó dos versiones de caricatura, una tipo Jenkins entre ellas. La variante "todo plateado" quedó como alternativa: se obtiene cambiando el trazo del anillo de `url(#gold)` a `url(#silverring)`.
- `scripts/make-icon.swift` dibuja el SVG con `NSImage` (sin dependencias) en todos los tamaños del iconset, arma **`Resources/AppIcon.icns`** con `iconutil` y deja la vista previa en `build/AppIcon-preview.png`. Uso: `swift scripts/make-icon.swift` desde la raíz.
- `Info.plist`: `CFBundleIconFile` = `AppIcon`. `build.sh` copia el `.icns` al bundle.
- Requisito de lectura: a 32 px tiene que distinguirse el monóculo dorado sobre el grafito, con el bigote y la pajarita debajo.

## 12. Tecla de Apps: fn+F4

El usuario tiene activado "Usar F1, F2… como teclas de función estándar" (`com.apple.keyboard.fnState = 1`). Por eso **fn+F4** activa la tecla especial de la lupa (uso HID de consumidor `0xC00000221`, "AC Search"), que abre el Spotlight de macOS. Quiere que **fn+F4 abra la cuadrícula de apps**: en macOS 26 es `/System/Applications/Apps.app`, porque Launchpad ya no existe.
- **Reasignación con `hidutil`:** la tecla de la lupa (`0xC00000221`) pasa a **F18** (`0x70000006D`), una tecla que no existe en el teclado y no choca con nada. F4 sin fn sigue siendo F4. Hoy no hay ninguna reasignación (`UserKeyMapping` = null) ni Karabiner.
  - Persistencia: LaunchAgent `~/Library/LaunchAgents/io.github.dellingeer1.lurch.keymap.plist` con `RunAtLoad`, que ejecuta `/usr/bin/hidutil property --set '{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0xC00000221,"HIDKeyboardModifierMappingDst":0x70000006D}]}'`.
  - `install.sh` lo instala y lo aplica en el momento, **solo** si instala en `~/Applications` o `/Applications` (igual que el login item). Con `INSTALL_DIR` de prueba no toca nada.
  - `uninstall.sh` borra el LaunchAgent y, si la reasignación vigente es exactamente la nuestra, la limpia (`UserKeyMapping` = `[]`).
- **En la app:** un segundo atajo de Carbon, **F18 sin modificadores**, que abre `Apps.app` con `openApplication` y `addsToRecentItems = false`. Si `Apps.app` no existe, se registra en el log y no se hace nada. `HotKey` se generaliza (tecla, modificadores e id por instancia) sin duplicar código. Si no se puede registrar F18, solo se registra en el log; no hay alerta.
- **Prohibido en pruebas automáticas:** abrir `Apps.app`, simular teclas o aplicar `hidutil`. Eso lo prueba el usuario. Las pruebas solo comprueban en el log que F18 quedó registrado.

## 13. Cuadrícula de apps (fase 7)

Con el campo vacío, el panel muestra las apps en cuadrícula, como la vista Apps de macOS 26 (`Apps.app`), pero sin lo que sobra: **sin pestañas de categorías, sin menú "…" y sin otro campo de búsqueda**. El campo de arriba sigue siendo el de siempre. En cuanto se escribe la primera letra, la cuadrícula desaparece y se ven los resultados de apps y archivos como hasta ahora. Si se borra todo, vuelve la cuadrícula. Es lo que tiene Apps y le falta a nuestro buscador (ver apps sin escribir), sin perder lo que Apps no tiene (buscar archivos).

### 13.1 Contenido
- **Fila 1, "frecuentes":** las 6 apps que más se usan, en orden de uso (la más usada a la izquierda). Debajo va una línea separadora como la de la lista (`#DCDCDE`, 1 pt, con 20 pt de margen a cada lado).
- **Resto:** **todas** las apps del catálogo (5.1) en orden alfabético por nombre visible (`localizedStandardCompare`, así "Ajedrez" va antes de "App Store" y no importan mayúsculas ni tildes). Las frecuentes también aparecen en su lugar alfabético, igual que en Apps.
- **Se excluye** Lurch (su propio bundle id). Lo demás del catálogo entra tal cual.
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

Lurch deja de ser solo un buscador: es el **mayordomo** del usuario, una sola app de barra (sin Dock) que aloja varias **herramientas** de calidad de vida. Hoy son la búsqueda (con la cuadrícula de apps), la gestión de ventanas, el historial del portapapeles y, desde la fase 13, la ocultación de íconos de la barra de menús. Más adelante podría sumarse, por ejemplo, un limpiador de apps. Cada herramienta vive separada en el repositorio, con su lógica pura probada aparte.

### 14.1 Por qué una sola app
- Un solo proceso residente, un solo permiso por tipo (Accesibilidad, Acceso total al disco), un solo login item y una sola firma.
- Las herramientas comparten utilidades (atajos de Carbon, permisos y logs) sin duplicar código.
- Hasta la fase 12 el nombre de la app, su bundle id (`local.spotlight-light`) y el ejecutable (`SpotlightLight`) no cambiaban, porque macOS pide todos los permisos de nuevo si cambian. En la fase 12, antes de la primera versión pública, el usuario pidió el renombre completo a **Lurch** (sección 18).

### 14.2 Estructura del repositorio
```
Package.swift
Sources/
  App/                          target ejecutable "Lurch": main.swift y AppDelegate.
                                Ciclo de vida, instancia única, argumentos, login item, tecla F18 → Apps.app.
                                Crea las herramientas y les llama start()/stop(). Nada de lógica de herramientas.
                                Ventana de Ajustes y sus valores guardados (sección 15), ícono de la barra
                                de menús y apertura al iniciar sesión (sección 16).
  Shared/                       target "SharedKit" (AppKit/Carbon): HotKey, permiso de Accesibilidad, la
                                constante del subsystem de logs y, desde la fase 10, FloatingPanel,
                                LiteralFieldEditor, ToastPanel, las vistas de superficie y PanelStyle.
                                Lo que usan dos o más herramientas.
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
    Updates/
      UpdatesCore/              target "UpdatesCore" (sin AppKit): versiones, release de GitHub y cuándo revisar
      UpdatesTool/              target "UpdatesTool": revisar, descargar, verificar firma, reemplazar y reiniciar
    MenuBar/
      MenuBarCore/              target "MenuBarCore" (sin AppKit): geometría de la barra, zonas, guía con ⌘ y
                                cuándo volver a ocultar (ver docs/MENUBAR.md)
      MenuBarTool/              target "MenuBarTool" (AppKit): separador, monitores de ⌘ y panel guía
  CoreChecks/                   ejecutable de pruebas: main.swift (runner y resumen), SearchChecks.swift,
                                WindowsChecks.swift, ClipboardChecks.swift, UpdatesChecks.swift y MenuBarChecks.swift. Depende solo de los targets *Core
```
- **Reglas de dependencia:** `App` → `*Tool` → `*Core` y `SharedKit`. Una herramienta **nunca** importa otra herramienta. Los `*Core` no importan AppKit ni `SharedKit`. `CoreChecks` solo depende de los `*Core`.
- **Contrato de una herramienta:** una clase `@MainActor` con `start()` (registra sus atajos y monitores) y `stop()` (los quita), creada por `AppDelegate`. Con cinco herramientas sigue sin hacer falta un protocolo común: `AppDelegate` las llama una por una.
- **Ids de atajos de Carbon** (para que no choquen): App 1–9 (F18 = 2), Search 10–19 (⌘Space = 10), Windows 20–39, Clipboard 40–49 (⌘⇧V = 40), MenuBar 50–59 (reservados: hoy no tiene atajos).
- **Logs:** subsystem `io.github.dellingeer1.lurch` y una categoría por herramienta (`app`, `search`, `windows`, `clipboard`, `updates` y `menubar`). Los Ajustes registran en `app`.
- **Documentación:** `docs/SPEC.md` sigue siendo la spec general y la de la búsqueda (secciones 1–14). Cada herramienta nueva tiene su propio documento: `docs/WINDOWS.md`, `docs/CLIPBOARD.md` y `docs/MENUBAR.md`.
- **Para agregar una herramienta** (por ejemplo, el limpiador): `Sources/Tools/Cleaner/CleanerCore` + `CleanerTool`, sus targets en `Package.swift`, su documento `docs/CLEANER.md`, sus checks en `CoreChecks/CleanerChecks.swift` y una línea en `AppDelegate` para crearla y arrancarla.

### 14.3 Reorganización (fase 8)
- Es una mudanza **sin cambios de comportamiento** (salvo ⌘Q, sección 3). Hay que usar `git mv` para conservar el historial. El ejecutable y el bundle no cambian, y `scripts/build.sh` sigue funcionando sin tocarlo (usa el producto `SpotlightLight`).
- `AppDelegate` pierde todo lo de búsqueda (panel, bindings, abrir, Finder, copiar y monitor de clics), que pasa a `SearchTool`. `--show` y `--query` se le pasan a `SearchTool`.
- Lo que hoy es `public` en `SpotlightLightCore` sigue siendo `public` en `SearchCore`. Los tipos de la interfaz que use `App` (`SearchTool`) pasan a ser `public`.

## 15. Ajustes (fases 10 y 11)

La app no tiene Dock ni menú de app, pero necesita un lugar para sus opciones, como todas. En la fase 10 solo había opciones del historial del portapapeles. En la fase 11 la ventana pasa a reunir **todas** las opciones: lo general (inicio de sesión, ícono de la barra de menús y permiso de Accesibilidad) y un interruptor por herramienta. Las opciones nuevas se agregan como filas o secciones de la misma ventana cuando hagan falta, no antes.

### 15.1 Cómo se abre
- **Abriendo la app**, esté corriendo o no (Finder, Aplicaciones, nuestro buscador u `open`): ver secciones 3 y 16.2.
- **"Ajustes…"** en el menú del ícono de la barra de menús (sección 16.1).
- **⌘,** con el panel de búsqueda o el del portapapeles abierto (oculta el panel). `SearchTool` y `ClipboardTool` exponen `onOpenSettings`, y `AppDelegate` lo conecta.
- `--settings` al arrancar (se conserva, aunque abrir la app ya muestra los Ajustes).

### 15.2 Ventana
- `NSWindow` normal (no el estilo de los paneles): con título "Ajustes de Lurch", se puede cerrar pero no redimensionar, sigue la apariencia del sistema y mide **520 × 520 pt** de contenido, con scroll (ver "Alto máximo y scroll"; hasta la fase 13 medía 480 pt de ancho y el alto salía del contenido). Se centra en la pantalla del mouse. Se crea una sola vez (`isReleasedWhenClosed = false`) y se reutiliza.
- Al abrirse: `NSApp.activate()` y `makeKeyAndOrderFront`. **Esc, ⌘W y ⌘Q la cierran** (la app no tiene menú, así que la ventana maneja esas teclas). Al cerrarse, `NSApp.hide(nil)` devuelve el foco a la app anterior.
- **App normal mientras los Ajustes están abiertos** (corrección de la fase 11, encontrada por el usuario): con `activationPolicy = .accessory`, si el usuario deja los Ajustes abiertos, cambia de app y luego elige la ventana en Mission Control, la ventana aparece un segundo y queda tapada otra vez, porque macOS no deja quedar al frente a una app accesorio. Tampoco se puede volver a ella con ⌘Tab. Por eso, como hacen las apps de barra de menús (y las Preferencias de Alfred):
  - en `show()`, **antes** de `NSApp.activate()`: `NSApp.setActivationPolicy(.regular)`. Mientras la ventana esté abierta, la app aparece en el Dock (con su ícono) y en ⌘Tab, y Mission Control la trata como cualquier app;
  - al cerrarse (`windowWillClose`): `NSApp.hide(nil)` (devuelve el foco a la app anterior) y después `NSApp.setActivationPolicy(.accessory)`, y la app sale del Dock;
  - cada cambio de política se registra en el log (categoría `app`): "Ajustes abiertos: app visible en el Dock" y "Ajustes cerrados: app fuera del Dock";
  - **menú principal mínimo**, porque con `.regular` macOS muestra la barra de menús de la app: un solo menú "Lurch" con "Acerca de Lurch" (`orderFrontStandardAboutPanel`), un separador, "Ocultar Lurch" (⌘H, `NSApp.hide`), un separador y "Salir de Lurch" **sin atajo de teclado**. No lleva ⌘Q: según la sección 3, ⌘Q en los Ajustes solo cierra la ventana, y un ⌘Q en el menú principal le ganaría a la ventana. Se crea una sola vez en `AppDelegate` y se asigna a `NSApp.mainMenu`; con `.accessory` no se ve;
  - si la ventana se oculta con ⌘H y el usuario hace clic en el ícono del Dock, `applicationShouldHandleReopen` la vuelve a mostrar, como ya hace.
- **Alto máximo y scroll** (corrección de la fase 13, encontrada por el usuario: con la sección "Barra de menús" la ventana ya no cabía en la pantalla de 956 pt del MacBook y no se veía "Actualizaciones"):
  - el contenido (secciones y pie) va dentro de un `NSScrollView` vertical (`hasVerticalScroller = true`, `autohidesScrollers = true`, sin scroll horizontal, `drawsBackground = false`), con el contenido anclado arriba;
  - **tamaño fijo, cuadrado** (lo pidió el usuario): el área de contenido mide **520 × 520 pt** siempre, quepa o no el contenido, y el contenido se recorre con scroll. El contenido (márgenes de 20 pt incluidos) mide 520 pt de ancho. El tamaño va en dos constantes juntas (`windowWidth` y `windowHeight`) para cambiarlo en un solo lugar;
  - solo si la pantalla no da para 520 pt (su `visibleFrame` menos la barra de título y 40 pt de margen), el alto baja a lo que quepa;
  - la ventana ya no cambia de alto cuando cambia el contenido (avisos, estado de las actualizaciones): solo se actualiza el tamaño del documento dentro del scroll;
  - al abrir los Ajustes desde **"Actualizar a la versión X…"** del menú de la barra (sección 17.5), el scroll baja hasta que la sección "Actualizaciones" se vea entera (`scrollToVisible` del marco de esa sección). Desde cualquier otro lado, la ventana se abre arriba de todo. `SettingsWindowController.show(scrollToUpdates: Bool = false)`; `StatusItemController` suma un `onOpenUpdates` separado de `onOpenSettings` para ese ítem.
- **Cerrarla (botón rojo, Esc, ⌘W o ⌘Q) solo cierra la ventana: la app y sus herramientas siguen corriendo.** La única forma de salir desde la interfaz es "Salir de Lurch" en el menú de la barra (sección 16.1).
- Los cambios se aplican **al instante**, sin botón de guardar, como en Configuración del Sistema.
- Cada vez que la ventana se abre o vuelve a ser la ventana activa (`windowDidBecomeKey`), relee el estado real de lo que no depende de la app: el inicio de sesión (`SMAppService.mainApp.status`) y el permiso de Accesibilidad (`AXIsProcessTrusted`). Así refleja lo que el usuario cambió en Configuración del Sistema sin reabrir nada.

### 15.3 Diseño
Estilo de **Configuración del Sistema** de macOS, hecho con AppKit:
- Márgenes de 20 pt. Cada sección tiene un **título** (13 pt semibold, `labelColor`) y debajo un **grupo**: caja con esquinas redondeadas de 10 pt, fondo `NSColor.quaternarySystemFill` (o equivalente que se vea bien en claro y oscuro) y borde de 0,5 pt `separatorColor`. Entre título y grupo, 6 pt; entre un grupo y la siguiente sección, 18 pt.
- Dentro del grupo, **filas** separadas por una línea fina (`separatorColor`) con sangría de 12 pt a los lados. Cada fila: a la izquierda el **título** (13 pt `labelColor`) y, si tiene, la **descripción** debajo (11 pt `secondaryLabelColor`, varias líneas si hace falta); a la derecha el **control**, centrado en vertical. Relleno vertical de 8 pt en filas de una línea y 10 pt en filas con descripción.
- Encendido y apagado con **`NSSwitch`** (`controlSize = .small`), no con casillas.
- Al pie, centrado: "Lurch 1.1.0" (11 pt `tertiaryLabelColor`), con la versión leída de `CFBundleShortVersionString` (si no hay bundle, solo "Lurch").
- Todo el código de vistas de la ventana vive en `Sources/App/` (no hay otra ventana así en la app). Una función auxiliar para armar filas y grupos está bien; no hace falta una jerarquía de clases.

### 15.4 Contenido

**General**
1. **"Abrir al iniciar sesión"** — `NSSwitch`. Descripción: "Lurch arranca solo al encender el Mac, sin abrir ninguna ventana." Comportamiento en la sección 16.3.
   - Si la app no corre desde `~/Applications` ni `/Applications`: el interruptor queda desactivado (gris) y la descripción dice "Disponible con la app instalada en Aplicaciones (./scripts/install.sh)."
   - Si el estado es `.requiresApproval`: la descripción dice "Falta aprobarla en Configuración del Sistema → General → Ítems de inicio." y debajo aparece un botón pequeño **"Abrir Ítems de inicio…"** que llama a `SMAppService.openSystemSettingsLoginItems()`.
2. **"Mostrar en la barra de menús"** — `NSSwitch`, encendido por defecto. Descripción: "Si lo ocultas, abre Lurch otra vez para volver a estos Ajustes." Muestra u oculta el ícono al instante (sección 16.1).
3. **"Permiso de Accesibilidad"** — Descripción: "Lo usan Ventanas, el pegado directo del portapapeles y la guía con ⌘ de la barra de menús." (texto de la fase 13) A la derecha:
   - con permiso: el texto "Concedido" (13 pt `secondaryLabelColor`) con el símbolo `checkmark.circle.fill` en `systemGreen`;
   - sin permiso: un botón **"Abrir Configuración…"** que abre `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility` con `NSWorkspace.shared.open`. No llama a `AXIsProcessTrustedWithOptions` (eso ya lo hacen las herramientas al arrancar).

**Búsqueda**
4. **"Buscar con ⌘Space"** — `NSSwitch`. Descripción: "Abre el panel para buscar apps y archivos." Encendido: `searchTool.start()`; apagado: `searchTool.stop()`, que oculta el panel si está abierto y libera ⌘Space.
5. **"Abrir Apps con fn+F4"** — `NSSwitch`. Descripción: "Abre la cuadrícula de apps de macOS (Apps.app)." Encendido: registra el atajo F18 de la sección 12; apagado: lo quita. La reasignación de `hidutil` no cambia: con el ajuste apagado, fn+F4 no hace nada.

**Ventanas**
6. **"Ordenar ventanas"** — `NSSwitch`. Descripción: "⌃⌥ + flechas para mitades y cuartos, ⌃⌥↩ para maximizar y arrastrar a los bordes de la pantalla." Encendido: `windowsTool.start()` (si falta el permiso, la herramienta lo pide como siempre); apagado: `windowsTool.stop()`.

**Barra de menús** (fase 13): tres filas, descritas en `docs/MENUBAR.md`, sección 9: "Ocultar íconos de la barra de menús", "Volver a ocultarlos" y "Quitar los íconos que nunca usas".

**Portapapeles**
7. **"Guardar el historial del portapapeles"** — `NSSwitch`, encendido por defecto. Descripción: "Ábrelo con ⌘⇧V. Mientras esté activo, ⌘⇧V no llega a las demás apps. No se guarda lo que las apps de contraseñas marcan como privado." Encendido: `clipboardTool.start()`; apagado: `clipboardTool.stop()`. El historial guardado se conserva.
8. **"Conservar durante"** — menú (`NSPopUpButton`) con 24 horas, 7 días, 1 mes (por defecto) y 3 meses. Desactivado (gris) mientras el historial esté apagado. Al cambiarlo se recorta el historial al instante.
9. **"Borrar el historial"** — botón **"Borrar…"**, siempre activo (también con el historial apagado, porque lo guardado sigue en disco). Pide confirmación con una hoja: "¿Borrar todo el historial del portapapeles?", "Se borran todos los textos, imágenes y archivos guardados. No se puede deshacer.", con los botones "Borrar" (destructivo) y "Cancelar". Llama a `clipboardTool.clearHistory()`, que borra el JSON y las imágenes aunque la herramienta esté detenida.

### 15.5 Valores guardados
- En `UserDefaults.standard` (dominio `io.github.dellingeer1.lurch`), con las claves y valores por defecto juntos en `Sources/App/AppSettings.swift`:

  | Clave | Tipo | Por defecto |
  |---|---|---|
  | `general.launchAtLogin` | `Bool` | `true` (es la intención del usuario; el estado real lo da `SMAppService`, sección 16.3) |
  | `general.showMenuBarIcon` | `Bool` | `true` |
  | `search.enabled` | `Bool` | `true` |
  | `appsGrid.enabled` | `Bool` | `true` |
  | `windows.enabled` | `Bool` | `true` |
  | `clipboard.enabled` | `Bool` | `true` |
  | `clipboard.retentionDays` | `Int` | 30. Vale uno de 1, 7, 30 y 90; cualquier otro valor cuenta como 30 |
  | `menuBar.enabled` | `Bool` | `false` (fase 13, `docs/MENUBAR.md`) |
  | `menuBar.autoHideSeconds` | `Int` | 10. Vale uno de 0 (nunca), 5, 10, 30 y 60; cualquier otro valor cuenta como 10 |

  Una clave que no existe vale lo de la tabla, así que una instalación existente arranca igual que antes.
- Al arrancar, `AppDelegate` lee los valores y **solo arranca lo que está encendido**: cada herramienta, el atajo F18 y el ícono de la barra. Si algo está apagado, lo registra en el log (por ejemplo "Búsqueda desactivada en Ajustes").
- `--show` solo muestra el panel si la búsqueda está encendida, y `--show-clipboard` solo si el historial lo está; si no, lo registran en el log.
- Cada cambio se registra en el log (categoría `app`): qué ajuste, valor nuevo y, para el inicio de sesión, el estado de `SMAppService` después del cambio.
- **Archivos:** `Sources/App/AppSettings.swift` y `Sources/App/SettingsWindowController.swift` (más un archivo auxiliar de vistas si hace falta, sección 15.3).

## 16. Barra de menús y arranque (fase 11)

Hasta la fase 10 la app vivía "debajo" del sistema: nada indicaba que estaba corriendo y para llegar a sus Ajustes había que saber reabrirla o pasarle argumentos. Desde la fase 11 funciona como Alfred: un ícono en la barra de menús muestra que está activa y da acceso a todo, y abrir la app siempre lleva a sus Ajustes.

### 16.1 Ícono en la barra de menús
- `NSStatusItem` creado con `NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)` en `Sources/App/StatusItemController.swift`.
- **Glifo: `Resources/MenuBarIcon.svg`** (monóculo, bigote y pajarita del ícono de la sección 11, en negro sobre transparente). Lo diseñó Claude; **los cambios de diseño se hacen editando el SVG**. Se carga con `NSImage(contentsOf:)` desde `Bundle.main` (`MenuBarIcon.svg` en `Contents/Resources/`), con tamaño de 18 × 18 pt e `isTemplate = true`, para que macOS lo pinte claro u oscuro según la barra. Si el archivo no está (por ejemplo, con `swift run`), usa el símbolo `magnifyingglass` y lo registra en el log.
- `toolTip` y etiqueta de accesibilidad: "Lurch".
- Un clic (izquierdo o derecho) abre este menú (`statusItem.menu`). (En la 1.2.0, con "Ocultar íconos de la barra de menús" encendido, el clic izquierdo mostraba u ocultaba los íconos; desde la 1.2.2 eso lo hace una flecha propia y el mayordomo vuelve a abrir siempre el menú: `docs/MENUBAR.md`.)

  | Ítem | Atajo mostrado | Acción |
  |---|---|---|
  | Buscar | ⌘Space | `searchTool.showPanel()`. Desactivado si la búsqueda está apagada |
  | Historial del portapapeles | ⌘⇧V | `clipboardTool.showPanel()`. Desactivado si el historial está apagado |
  | — separador — | | |
  | Ajustes… | ⌘, | Abre los Ajustes (sección 15) |
  | — separador — | | |
  | Salir de Lurch | ⌘Q | `NSApp.terminate(nil)`: detiene las herramientas y cierra la app |

  - Los atajos se ponen como `keyEquivalent` + `keyEquivalentModifierMask` (⌘Space es `" "` con `.command`) solo para **mostrarlos**: un menú de la barra solo los atiende mientras está abierto, así que no chocan con los atajos globales.
  - El estado activo/desactivado de los ítems se calcula al abrir el menú (`NSMenuDelegate.menuNeedsUpdate(_:)`) con `autoenablesItems = false`.
  - "Salir" es la salida deliberada que pidió el usuario, como en Alfred. No contradice la sección 3: ⌘Q **en los paneles y en los Ajustes** sigue sin cerrar la app.
- Visible según `general.showMenuBarIcon` (`statusItem.isVisible`). Apagarlo en Ajustes lo oculta al instante; volver a abrir la app (sección 16.2) lleva a los Ajustes para encenderlo de nuevo.
- `StatusItemController` no conoce las herramientas: recibe closures (`onSearch`, `onClipboard`, `onOpenSettings`, `onQuit`) y dos consultas (`isSearchEnabled`, `isClipboardEnabled`) que conecta `AppDelegate`. Desde la 1.2.1 suma `onOpenUpdates` para el ítem "Actualizar a la versión X…" (sección 15.2).

### 16.2 Abrir la app
| Cómo arranca | ¿Abre los Ajustes? |
|---|---|
| El usuario la abre (Finder, Aplicaciones, Apps.app, nuestro buscador, `open`, `install.sh`) | **Sí** |
| Ya estaba corriendo y se vuelve a abrir (`applicationShouldHandleReopen`) | Sí (como hasta ahora) |
| Al iniciar sesión (ítem de inicio) | **No**: arranca en silencio, solo aparece el ícono de la barra |
| Con `--show` o `--show-clipboard` (pruebas y capturas) | No |
| Con `--settings` | Sí (como hasta ahora) |
| Con `--unregister-login-item` | No (termina enseguida, como hasta ahora) |
| Es una segunda instancia (instancia única, sección 3) | No: termina enseguida, como hasta ahora |

- **Cómo se sabe que arrancó al iniciar sesión:** en `applicationDidFinishLaunching`, con el evento de Apple que la abrió:
  ```swift
  let event = NSAppleEventManager.shared().currentAppleEvent
  let launchedAtLogin = event?.eventID == kAEOpenApplication
      && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
  ```
  Es la forma habitual de detectarlo, pero con `SMAppService.mainApp` no está garantizado; por eso hay que registrar en el log, siempre, una línea "Arranque: inicio de sesión" o "Arranque: abierta por el usuario" para que el usuario pueda comprobarlo después de reiniciar el Mac. Si las constantes de C dan advertencias de concurrencia en Swift 6, usar sus valores literales con un nombre claro (como ya se hizo con `kAXTrustedCheckOptionPrompt`).
- Los Ajustes se abren **después** de arrancar las herramientas, igual que con `--settings`.

### 16.3 Abrir al iniciar sesión (reemplaza a 10.4)
- La **intención** del usuario se guarda en `general.launchAtLogin` (por defecto `true`). El **estado real** es `SMAppService.mainApp.status`, que también puede cambiar el usuario desde Configuración del Sistema → General → Ítems de inicio.
- **Al arrancar**, y solo si la app corre desde `~/Applications` o `/Applications` (nunca desde `build/`):
  - intención `true` y estado `.notRegistered` (o `.notFound`) → `register()`;
  - intención `false` y estado `.enabled` → `unregister()`;
  - estado `.requiresApproval` → no hace nada (lo resuelve el usuario en Configuración del Sistema);
  - en cualquier otro caso, nada.
  - Registra en el log la intención, el estado antes y el estado después.
- **Al tocar el interruptor** en Ajustes: guarda la intención, llama a `register()` o `unregister()` y vuelve a leer el estado para pintar el interruptor. Si la llamada falla, registra el error en el log y el interruptor muestra el estado real (no la intención).
- El interruptor está encendido si el estado es `.enabled` o `.requiresApproval` (en el segundo caso, con el aviso de la sección 15.4).
- `--unregister-login-item` (de `uninstall.sh`) no cambia: llama a `unregister()` y termina. No toca la intención guardada, así que al reinstalar la app vuelve a registrarse si el usuario no la había apagado. `uninstall.sh --purge` borra todos los ajustes.
- Todo lo de `SMAppService` (estado, si la ruta es elegible, registrar, quitar, describir el estado para el log y detectar el arranque al iniciar sesión) sale de `AppDelegate` a **`Sources/App/LoginItem.swift`**, un `enum` con funciones estáticas.

### 16.4 Herramientas que se encienden y apagan
- Las tres herramientas deben aguantar `start()` y `stop()` **repetidos y en cualquier orden** (idempotentes): `ClipboardTool` y `WindowsTool` ya cumplen. `SearchTool` debe adaptarse:
  - lo que solo se hace una vez (enlazar vistas y controlador, la importación inicial y los elementos conocidos) se hace solo en el primer `start()`;
  - cada `start()` registra ⌘Space si no está registrado; cada `stop()` oculta el panel si está visible, cancela búsquedas, quita el monitor de clics y libera ⌘Space;
  - `showPanel()` no hace nada si la herramienta está detenida;
  - si ⌘Space no se puede registrar al encenderla desde Ajustes, se muestra la misma alerta de la sección 3 y la app sigue corriendo.
- El atajo F18 (sección 12) sigue en `AppDelegate`, con dos funciones: registrar y quitar.

### 16.5 Scripts
- `scripts/build.sh` copia `Resources/MenuBarIcon.svg` a `Contents/Resources/`, igual que el `.icns`.
- `scripts/install.sh`: en el resumen final, la línea del inicio de sesión dice que depende del ajuste "Abrir al iniciar sesión" (activado por defecto) y que se aplica al abrir la app. Agrega una línea "Se abrieron los Ajustes de Lurch" porque `open` ahora los muestra.
- `scripts/uninstall.sh` no cambia.

### 16.6 Archivos de la fase 11
- Nuevos: `Resources/MenuBarIcon.svg` (ya está), `Sources/App/StatusItemController.swift`, `Sources/App/LoginItem.swift`.
- Cambian: `Sources/App/AppDelegate.swift`, `Sources/App/AppSettings.swift`, `Sources/App/SettingsWindowController.swift`, `Sources/Tools/Search/SearchTool/SearchTool.swift`, `scripts/build.sh` y `scripts/install.sh`.
- No hay lógica pura nueva que probar en `CoreChecks` (todo es integración con AppKit y `SMAppService`). Las pruebas de esta fase son de la app corriendo (QA) y del usuario.

## 17. Actualizaciones y publicación (fase 12)

Hasta la fase 11, actualizar exigía clonar el repositorio y correr `./scripts/install.sh`. Desde la fase 12 cualquier persona puede actualizar sin la terminal: la app revisa sola si hay una versión nueva en GitHub, avisa y, con un clic, la baja, comprueba que esté firmada igual que ella, se reemplaza y se reinicia. **Nunca instala sin que el usuario lo pida.**

### 17.1 De dónde salen las versiones
- Repositorio público `Dellingeer1/lurch`. Cada versión es una **release** de GitHub con etiqueta `v<versión>` (por ejemplo `v1.1.0`) y un adjunto **`Lurch-<versión>.zip`** con `Lurch.app` en la raíz, firmado con el certificado estable de la sección 10.2.
- La app consulta `https://api.github.com/repos/Dellingeer1/lurch/releases/latest` (GitHub ya excluye borradores y versiones previas). Cabeceras: `Accept: application/vnd.github+json`, `X-GitHub-Api-Version: 2022-11-28` y `User-Agent: Lurch/<versión>`. Sin token ni datos del usuario.
- **Sin rastros en disco:** la consulta y la descarga usan una sesión propia `URLSession(configuration: .ephemeral)`, no `URLSession.shared`. Así no se guarda caché de respuestas ni cookies: no se crean `~/Library/Caches/io.github.dellingeer1.lurch/` (`Cache.db`, `fsCachedData`) ni `~/Library/HTTPStorages/io.github.dellingeer1.lurch/`, y cada revisión lee la release más reciente. Corrección del 2026-12-08: hasta la 1.2.x se usaba `URLSession.shared` y quedaban esas carpetas (sección 17.10).
- **Límite de consultas de GitHub (2026-12-12):** GitHub permite 60 consultas por hora sin sesión por IP pública, compartidas con todo lo de esa red. Lurch solo consulta al arrancar o despertar (con el margen de 20 h) y cuando el usuario pulsa "Buscar ahora" o "Reintentar" (o `--install-update`). Al agotarse ese cupo antes, Lurch mostraba el mensaje falso `"No se pudo conectar con GitHub. Revisa tu conexión."` y el log solo decía `FetchError` (`error 0`); ahora detecta el límite, informa cuándo reintentar y evita nuevas consultas hasta entonces.
- La versión instalada es `CFBundleShortVersionString`. `Resources/Info.plist` pasa a **1.1.0** (`CFBundleShortVersionString` y `CFBundleVersion`).

### 17.2 Lógica pura (`UpdatesCore`, probada en `CoreChecks`)
- `AppVersion`: `Comparable`, se crea desde `"1.2.3"`, `"v1.2.3"` o `"1.2"` (lo que falta vale 0). Cualquier otra cosa (`""`, `"1.x"`, `"1.2.3.4"`, negativos) da `nil`. `description` devuelve `"1.2.3"`.
- `ReleaseInfo` (`Decodable`, con los nombres de la API: `tag_name`, `name`, `html_url`, `body`, `draft`, `prerelease`, `assets[]` con `name`, `browser_download_url` y `size`). Los campos opcionales de la API pueden faltar o venir `null` sin que falle la decodificación.
- `UpdateCheck.assetName(for: AppVersion) -> String` = `"Lurch-\(version).zip"`.
- `UpdateCheck.evaluate(currentVersion: String, release: ReleaseInfo) -> UpdateCheckResult`:
  - `.invalid(String)` si la versión actual o la etiqueta no se pueden leer, si la release es borrador o previa, o si no trae exactamente el adjunto de `assetName`; el texto explica por qué, en español;
  - `.upToDate(AppVersion)` si la de GitHub es igual o más vieja que la instalada;
  - `.available(version: AppVersion, downloadURL: URL, notesURL: URL?)` si es más nueva.
- `UpdateCheck.shouldAutoCheck(lastSuccessfulCheck: Date?, now: Date) -> Bool`: `true` si nunca se revisó o pasaron **20 h** o más (no 24, para que la revisión diaria no se corra cada día un poco más tarde). Una fecha futura cuenta como "nunca".
- `RateLimit.detect(statusCode:remaining:reset:retryAfter:now:) -> RateLimitInfo?` (`RateLimit.swift`, con `RateLimitInfo: Equatable, Sendable` que expone `resetDate: Date?`):
  - detecta límite si `statusCode == 429`, o si `statusCode == 403` y además `x-ratelimit-remaining` (recortando espacios y saltos de línea) es `"0"` o `retry-after` trae un entero ASCII ≥ 0 válido (recortando espacios y saltos de línea). Cualquier otro código HTTP (o un `403` sin ninguno de esos dos datos válidos) devuelve `nil`;
  - calcula `resetDate`: si `x-ratelimit-reset` trae un entero ASCII ≥ 0 válido, usa `Date(timeIntervalSince1970:)` (tiene prioridad sobre `retry-after`, sin descartar fechas pasadas); si no, si `retry-after` es válido, usa `now + retryAfter`; si ambos faltan o son inválidos (vacíos, texto o negativos), devuelve `resetDate: nil`;
  - **Casos en `UpdatesChecks.swift` (`CoreChecks`):** `403` con `remaining: "0"` y `reset` válido devuelve la fecha exacta (también cuando hay `retry-after`, donde gana `reset`); `429` sin cabeceras devuelve `resetDate: nil` y con `retry-after: "60"` devuelve `now + 60 s`; `403` sin cabeceras, con `remaining: "5"` sin `retry-after`, o con `retry-after: "-5"` sin `remaining: "0"` devuelve `nil`; `403` con `remaining: "5"` y `retry-after: "45"` devuelve `now + 45 s`; `200` y `500` devuelven `nil` incluso con cabeceras de límite; `403` con `remaining: "0"` y `reset` inválido (`"abc"`, `"-100"`) usa `retry-after` si es válido; `403` con `remaining: "0"` y ambos inválidos (`"abc"` / `"-10"`), así como `429` con ambos inválidos (`"-1"` / `"xyz"`), devuelven `RateLimitInfo(resetDate: nil)`.

### 17.3 Cuándo revisa
- Ajuste **"Buscar actualizaciones automáticamente"** (`updates.autoCheck`, `Bool`, por defecto `true`). Con él encendido, revisa:
  - al arrancar, 10 s después (para no competir con el arranque y dar tiempo a la red al iniciar sesión);
  - al despertar el Mac (`NSWorkspace.didWakeNotification`), también 10 s después;
  - en ambos casos solo si `shouldAutoCheck` lo permite y no hay un bloqueo activo en memoria. La fecha de la última revisión **exitosa** se guarda en `updates.lastSuccessfulCheck` (`Date`). Un fallo de red o un límite de GitHub no la actualiza, así que se reintenta en el próximo arranque o despertar (cuando venza el bloqueo).
- **Sin timers ni sondeos** (sección 9): no hay revisión periódica mientras el Mac está despierto. Un Mac que se usa a diario duerme y despierta a diario.
- **A mano:** botón "Buscar ahora" en Ajustes (y "Reintentar" tras un error de búsqueda; tras un error de instalación con actualización ya detectada, "Reintentar" reintenta instalar). Siempre revisa sin mirar `updates.lastSuccessfulCheck`, salvo que haya un bloqueo por límite activo.
- **Bloqueo en memoria (`rateLimitedUntil`):** si una revisión (automática o manual) recibe un límite de GitHub con `resetDate > now`, `UpdatesTool` guarda `rateLimitedUntil = resetDate` **solo en memoria** (no se persiste en `UserDefaults`; si viene sin fecha o ya venció, no bloquea). Mientras `now < rateLimitedUntil`:
  - la revisión automática se omite sin hacer petición de red y deja aviso en el log (17.6);
  - la revisión manual ("Buscar ahora", "Reintentar" tras error de búsqueda o `--install-update`) tampoco consulta la red y pasa directo a estado `.error` con el mensaje de límite (17.5);
  - al cumplirse la hora (`now >= rateLimitedUntil`), el bloqueo se limpia y la siguiente revisión vuelve a consultar.
- Las revisiones automáticas no muestran nada si no hay novedades o si fallan (solo log). Si hay una versión nueva, aparece en el menú de la barra (17.5) y en Ajustes.

### 17.4 Instalar (al pedirlo el usuario)
`UpdatesTool.installAvailableUpdate()` hace, en orden, y se detiene en el primer error:
1. **Comprobar dónde corre:** `Bundle.main.bundleURL` termina en `.app` y su carpeta permite escribir (`FileManager.isWritableFile`). Si no: "No se puede actualizar: la carpeta de la app no permite cambios."
2. **Descargar** el adjunto con `URLSession` a una carpeta temporal en el **mismo volumen** que la app (`FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundleURL, create: true)`), para que el reemplazo sea atómico. Comprueba que la respuesta sea 200 (o un archivo local, ver 17.7).
3. **Descomprimir** con `/usr/bin/ditto -x -k <zip> <carpeta>` (`Process`, esperando su fin sin bloquear el hilo principal).
4. **Validar la app nueva:** tiene que haber exactamente un `.app` en la carpeta, con `CFBundleIdentifier` igual al de la app que corre y `CFBundleShortVersionString` igual a la versión anunciada.
5. **Validar la firma** con Security: el requisito designado de la app que corre (`SecCodeCopySelf` + `SecCodeCopyDesignatedRequirement`) debe cumplirlo la app nueva (`SecStaticCodeCreateWithPath` + `SecStaticCodeCheckValidity` con validación estricta, todas las arquitecturas y código anidado). Así solo se instala lo firmado con el mismo certificado. Si falla: "La actualización no está firmada igual que esta app; no se instaló." (Una copia compilada a mano con firma ad-hoc nunca acepta actualizaciones: es lo esperado.)
6. **Reemplazar** con `FileManager.replaceItemAt(bundleURL, withItemAt: appNueva)`. Si macOS lo impide por permisos (la protección "Gestión de apps" puede hacerlo con una app que se bajó con el navegador), el mensaje es "macOS no dejó reemplazar la app. Permite a Lurch en Configuración del Sistema → Privacidad y seguridad → Gestión de apps y vuelve a intentarlo." con un botón **"Abrir Gestión de apps…"** (`x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles`).
7. **Reiniciar:** guarda `updates.justInstalledVersion` = versión nueva, lanza con `Process` un ayudante `/bin/sh -c 'while kill -0 <pid> 2>/dev/null; do sleep 0.2; done; /usr/bin/open "<ruta de la app>"'` y pide a `AppDelegate` que cierre la app (`onRelaunchRequested` → `NSApp.terminate(nil)`). La app nueva arranca como abierta por el usuario, así que muestra los Ajustes y el aviso flotante tras actualizar.
- La carpeta temporal se borra siempre, salga bien o mal.
- Al arrancar, si `updates.justInstalledVersion` coincide con la versión que corre (`UpdatesTool` entra en estado `.justInstalled(version:)`), los Ajustes siguen mostrando "Se actualizó a la versión X." en la fila de versión, se registra "Actualizado a la versión X" en el log (`updates`) y se borra la clave. Además (pedido por el usuario el 2026-12-12, porque al reiniciarse no se notaba que la app se había actualizado), `AppDelegate.scheduleUpdateToast(version:)` programa un aviso flotante (`ToastPanel`, en `SharedKit`) **0,8 s** después de terminar el arranque:
  - aparece arriba al centro de la pantalla donde está el cursor (**64 pt** bajo el borde superior de `visibleFrame`; alto 48 pt, ancho hasta 480 pt, mismo fondo `#F2F2F4` y esquinas continuas de 26 pt de `RoundedPanelSurfaceView`), con el texto `"Lurch se actualizó a la versión X"` y el símbolo `checkmark.circle.fill` en `systemGreen`;
  - no toma el foco (`styleMask [.borderless, .nonactivatingPanel]`, `canBecomeKey = false`, `canBecomeMain = false`) ni recibe clics (`ignoresMouseEvents = true`);
  - sale con fundido de **0,2 s**, permanece **4 s** y se va con fundido de **0,3 s** (sin fundidos si está activo "Reducir movimiento"), y VoiceOver lo anuncia (`NSAccessibility.post` con `.announcementRequested` y prioridad alta);
  - registra `"Aviso de actualización mostrado: X"` en el log, categoría `updates`.
- Todo lo que sale del hilo principal (descarga, `Process`, Security) usa cierres `@Sendable` o `async`/`await`; nada de `DispatchWorkItem` creado en una clase `@MainActor` (en la fase 10 eso cerraba la app al arrancar).

### 17.5 Interfaz
**Ajustes**, sección nueva **"Actualizaciones"**, al final (después de Portapapeles):
1. **"Buscar actualizaciones automáticamente"** — `NSSwitch`. Descripción: "Revisa una vez al día si hay una versión nueva en GitHub. Nunca instala sin preguntarte."
2. **"Versión <actual>"** — la descripción muestra el estado y a la derecha va un botón:

   | Estado | Descripción | Botón |
   |---|---|---|
   | Sin revisar en esta sesión | "Última revisión: <fecha y hora relativa>" o "Todavía no se buscaron actualizaciones." | "Buscar ahora" |
   | Revisando | "Buscando actualizaciones…" | "Buscar ahora" desactivado |
   | Al día | "Estás al día." | "Buscar ahora" |
   | Disponible | "Hay una versión nueva: X." y debajo un botón pequeño "Ver novedades…" que abre `html_url` en el navegador | **"Instalar y reiniciar"** |
   | Instalando | "Descargando…", "Verificando…", "Instalando…" según el paso | desactivado |
   | Error | El mensaje del error (ver detalle debajo y 17.4) | "Reintentar" (y "Abrir Gestión de apps…" si corresponde) |
   | Recién actualizada | "Se actualizó a la versión X." (además del aviso flotante de 17.4) | "Buscar ahora" |

   Mensajes de error en la fila de estado (además de los de `UpdateCheck.evaluate` en 17.2 y los de instalación en 17.4):
   - **Límite de GitHub con hora conocida:** `"GitHub limitó las consultas por un rato. Vuelve a intentarlo a las <hora>."` (con `Locale.current` y `TimeZone.current`: si es hoy, plantilla localizada `"HH:mm"`; si es otro día, fecha y hora cortas — `dateStyle = .short`, `timeStyle = .short`).
   - **Límite de GitHub sin fecha:** `"GitHub limitó las consultas por un rato. Vuelve a intentarlo más tarde."`
   - **Otro código HTTP:** `"GitHub respondió con un error (código N). Vuelve a intentarlo más tarde."` (`-1` si la respuesta no es HTTP).
   - **Error de red (`URLError` u otro error no tipificado):** `"No se pudo conectar con GitHub. Revisa tu conexión."`
   - **JSON ilegible (`DecodingError`):** `"La respuesta de GitHub no se pudo leer. Vuelve a intentarlo más tarde."`
- **Menú de la barra:** si hay una versión nueva, aparece arriba de todo el ítem **"Actualizar a la versión X…"** seguido de un separador; abre los Ajustes (donde está "Instalar y reiniciar"). Sin novedades, el menú queda como en 16.1.
- `UpdatesTool` avisa sus cambios con `onStateChange: (UpdateState) -> Void`. `AppDelegate` lo reenvía a los Ajustes y al ícono de la barra. Las herramientas no se conocen entre sí.

### 17.6 Herramienta y archivos
- Sigue la arquitectura de la sección 14, como una herramienta más: `Sources/Tools/Updates/UpdatesCore/` (`AppVersion`, `ReleaseInfo`, `UpdateCheck` y `RateLimit` de 17.2, sin AppKit ni `SharedKit`) y `Sources/Tools/Updates/UpdatesTool/` (`UpdatesTool`, `@MainActor`, con `start()` para las revisiones automáticas, `stop()`, `checkNow()`, `installAvailableUpdate()` y `state`). Targets nuevos en `Package.swift`; `CoreChecks` agrega `UpdatesChecks.swift`.
- `UpdatesTool` no tiene atajos de teclado. Logs en la categoría **`updates`**: cada revisión (automática o manual, versión encontrada o error), cada paso de la instalación y el reinicio.
  - Si una revisión se omite por el bloqueo en memoria (nivel `info`): `"Revisión automática (<motivo>) omitida: límite de GitHub hasta <hora>"` o `"Revisión manual omitida: límite de GitHub hasta <hora>"` (con el mismo formato de hora de 17.5).
  - Errores de consulta o descarga (nivel `error`, tras `"Error en revisión automática: "`, `"Error al buscar actualizaciones: "` o `"Error instalando actualización: "`):
    - límite de GitHub con fecha: `"límite de GitHub (HTTP N), se renueva a las <hora>"` (hoy `HH:mm`, otro día fecha y hora cortas);
    - límite de GitHub sin fecha: `"límite de GitHub (HTTP N), sin fecha de renovación"`;
    - otro código HTTP: `"HTTP N"`;
    - error de red: `"URLError N: <descripción>"`;
    - JSON ilegible: `"JSON inválido: <detalle>"` (`keyNotFound(clave): …`, `typeMismatch(tipo): …`, `valueNotFound(tipo): …`, `dataCorrupted: …`).
  - La descarga del `.zip` (`downloadArchive`, al instalar) reutiliza estos mismos mensajes de usuario y de log para errores HTTP o de red, pero **sin** aplicar ni registrar el bloqueo en memoria (`rateLimitedUntil`) y **sin** evaluar cabeceras de `RateLimit.detect` (un 403 o 429 descargando el adjunto se registra como `HTTP 403` / `HTTP 429`).
- `AppSettings` suma `updates.autoCheck`; `updates.lastSuccessfulCheck` y `updates.justInstalledVersion` los maneja `UpdatesTool`.

### 17.7 Pruebas sin GitHub
- `--update-feed <url>`: usa esa URL en vez de la API de GitHub. Acepta `file://` (un JSON con el formato de la API cuyo `browser_download_url` también puede ser `file://`), para que QA pruebe todo el flujo sin red.
- `--install-update`: al arrancar revisa enseguida (sin esperar 10 s ni mirar la última fecha) y, si hay una versión nueva, la instala sin esperar el clic. Solo para pruebas.
- `--test-update-toast <versión>`: muestra el aviso flotante de actualización (`ToastPanel`) con esa versión 0,8 s después de terminar el arranque, sin leer ni cambiar el estado del actualizador ni `updates.justInstalledVersion` (`open build/Lurch.app --args --test-update-toast 1.2.8`). Solo para pruebas.
- Ninguno cambia ajustes guardados, salvo `updates.justInstalledVersion` y `updates.lastSuccessfulCheck` cuando se prueba la revisión o instalación con `--update-feed` / `--install-update`.

### 17.8 Publicar una versión (`scripts/release.sh`)
Lo ejecuta solo el dueño del repositorio (los agentes tienen prohibido ejecutarlo). Uso: `./scripts/release.sh`, sin argumentos; la versión sale de `Resources/Info.plist`.
1. **Comprobaciones** (si alguna falla, se detiene sin publicar nada): `CFBundleShortVersionString` y `CFBundleVersion` iguales; árbol de git limpio; rama `main`; `HEAD` igual a `origin/main` (después de `git fetch`); la etiqueta `v<versión>` no existe ni en local ni en `origin`; existe `docs/releases/<versión>.md` (las notas); `gh auth status` correcto.
2. **Compilar y firmar:** `scripts/build.sh` y luego `codesign --force --sign "$SIGN_IDENTITY"` (por defecto `Dellingeer`), **sin** recurrir a ad-hoc: si la identidad no existe, se detiene. Verifica con `codesign --verify --strict`.
3. **Empaquetar:** borra los zips anteriores de `build/release/` (`Lurch-*.zip`, para que la carpeta no crezca con cada versión: las versiones publicadas ya están en GitHub), luego `ditto -c -k --sequesterRsrc --keepParent "build/Lurch.app" "build/release/Lurch-<versión>.zip"` e imprime su SHA-256.
4. **Publicar:** `gh release create "v<versión>" <zip> --repo "${RELEASE_REPO:-Dellingeer1/lurch}" --target "$(git rev-parse HEAD)" --title "Lurch <versión>" --notes-file docs/releases/<versión>.md` y después `git fetch --tags`.
5. Imprime la URL de la release.

### 17.9 Primera instalación sin la terminal (documentar en el README)
- Bajar `Lurch-<versión>.zip` de la página de releases, abrirlo y mover `Lurch.app` a **Aplicaciones**.
- La app no está notarizada por Apple (eso requiere una cuenta de desarrollador paga), así que la primera vez macOS la bloquea: hay que ir a **Configuración del Sistema → Privacidad y seguridad** y pulsar **"Abrir igualmente"**. Solo la primera vez; las actualizaciones posteriores no lo piden.
- La reasignación de **fn+F4** (sección 12) solo la instala `scripts/install.sh`. Con la app bajada de GitHub, el resto funciona igual.

### 17.10 Limpieza de restos de versiones anteriores
Lo pidió el usuario el 2026-12-08: que al instalar una versión nueva se limpien los archivos que dejaban las anteriores.
- **Regla:** si una versión deja de usar un archivo o una carpeta que creaban versiones anteriores, la versión nueva los borra al arrancar. Cada caso se anota en la lista de abajo, con la versión que lo dejó de crear.
- **Cuándo:** en cada arranque de la app, al crear `UpdatesTool` (en su `init`, no en `start()`, que no se llama si "Buscar actualizaciones automáticamente" está apagado). Vale para la instalación con el actualizador y con `scripts/install.sh`. Corre en segundo plano con prioridad `.utility`. Si no hay nada, solo cuesta comprobar que no existe. Solo se borran rutas exactas de la lista, dentro de la carpeta personal; nunca se recorren carpetas ni se usan comodines.
- **Lista:**

  | Ruta | Qué era | Deja de crearse en |
  |---|---|---|
  | `~/Library/Caches/io.github.dellingeer1.lurch/Cache.db`, `Cache.db-shm`, `Cache.db-wal` y `fsCachedData/` | Caché de respuestas de `URLSession.shared` (17.1) | 1.2.7 |
  | `~/Library/HTTPStorages/io.github.dellingeer1.lurch/` | Cookies y almacenamiento HTTP de `URLSession.shared` | la misma |

  Después de borrar lo de `Caches/io.github.dellingeer1.lurch/`, esa carpeta se borra solo si quedó vacía (otros frameworks del sistema podrían usarla).
- **Log** (categoría `updates`): "Restos de versiones anteriores borrados: N" solo si borró algo, y el error si alguno no se pudo borrar (sin alerta; se reintenta en el próximo arranque).
- `scripts/uninstall.sh --purge` también borra `~/Library/Caches/io.github.dellingeer1.lurch/` y `~/Library/HTTPStorages/io.github.dellingeer1.lurch/` enteras.
- Los restos del nombre viejo "Spotlight Light" (sección 18) **no** entran en la lista: solo existían en la Mac del autor y se borraron a mano el 2026-12-08.

## 18. Nombre: Lurch (fase 12)

Antes de publicar la primera versión, el usuario renombró la app a **Lurch**, el mayordomo de los Locos Addams, a tono con el ícono del mayordomo (sección 11, que no cambia). Es un renombre **completo**: para macOS es una app nueva. Se hizo ahora porque todavía nadie más la usaba.

| Qué | Antes | Ahora |
|---|---|---|
| Nombre visible (`CFBundleName`, `CFBundleDisplayName`, textos) | Spotlight Light | **Lurch** |
| Bundle | `Spotlight Light.app` | `Lurch.app` |
| Ejecutable, producto y target de SwiftPM | `SpotlightLight` | `Lurch` |
| Paquete SwiftPM | `spotlight-light` | `lurch` |
| Bundle id y subsystem de logs (`logSubsystem`) | `local.spotlight-light` | `io.github.dellingeer1.lurch` |
| Etiquetas de colas de Dispatch | `local.spotlight-light.*` | `io.github.dellingeer1.lurch.*` |
| Datos (historial del portapapeles, aprendizaje de la búsqueda) | `~/Library/Application Support/spotlight-light/` | `~/Library/Application Support/Lurch/` |
| Ajustes (`UserDefaults`) | dominio `local.spotlight-light` | dominio `io.github.dellingeer1.lurch` (las claves no cambian) |
| LaunchAgent de fn+F4 (sección 12) | `local.spotlight-light.keymap` | `io.github.dellingeer1.lurch.keymap` |
| Repositorio público | — | `github.com/Dellingeer1/lurch` |
| Adjunto de cada release | — | `Lurch-<versión>.zip` |
| Título de cada release | — | `Lurch <versión>` |
| `User-Agent` del actualizador | — | `Lurch/<versión>` |

- **Textos de la interfaz:** "Ajustes de Lurch", "Acerca de Lurch", "Ocultar Lurch", "Salir de Lurch", pie "Lurch 1.1.0", tooltip y etiqueta de accesibilidad "Lurch". Las frases con género pasan a masculino: "Lurch arranca solo al encender el Mac, sin abrir ninguna ventana." y "Si lo ocultas, abre Lurch otra vez para volver a estos Ajustes.". La alerta de ⌘Space termina en "…y vuelve a abrir Lurch". El error de 17.4 dice "Permite a Lurch en Configuración del Sistema → …".
- **Lo que no cambia:** las claves de `UserDefaults`, las categorías de log, los ids de atajos de Carbon, el ícono y la versión (1.1.0).
- **Sin código de migración:** la app no busca datos de "Spotlight Light". La única instalación anterior era la del autor, y su migración se hace una sola vez a mano: se quita el login item viejo, se borran `~/Applications/Spotlight Light.app` y el LaunchAgent `local.spotlight-light.keymap`, y se copian el dominio de ajustes y la carpeta de datos a los nombres nuevos.
- Las secciones anteriores conservan "Spotlight Light" solo donde cuentan historia (por ejemplo, avisos que macOS mostró con ese nombre). Todo lo que describe el comportamiento actual usa Lurch.

## 19. Búsquedas web: `g` y `c` (fase 14)

Lo pidió el usuario el 2026-12-08, como las búsquedas web de Alfred: una letra sola al principio de la consulta manda lo que sigue al navegador por defecto.

### 19.1 Palabras clave
| Escribes | Se abre en el navegador por defecto |
|---|---|
| `g <texto>` | `https://www.google.com/search?q=<texto>` |
| `c <texto>` | `https://claude.ai/new?q=<texto>` |

- La palabra clave es el **primer token** de la consulta, sin distinguir mayúsculas (`g` o `G`), y tiene que ir **seguida de un espacio y de texto**. Se ignoran los espacios al principio y al final.
  - Son búsquedas web: `g hola`, `G hola mundo`, `  c ¿qué es Swift?  `.
  - **No** lo son, y siguen siendo búsquedas normales: `g`, `g ` (sin texto), `gmail`, `go test`, `google maps`, `c`, `calendario`.
- El texto se manda **tal como se escribió** (con mayúsculas, tildes y espacios internos), sin normalizar.
- **Codificación:** todo carácter fuera de `A–Z a–z 0–9 - . _ ~` se codifica en UTF-8 con `%XX`, y el espacio pasa a ser `%20`. No sirve `URLComponents.queryItems`, porque deja `+` sin codificar y Google lo lee como espacio: `c++` tiene que llegar como `c%2B%2B`.
- **Claude:** `claude.ai/new?q=` deja la pregunta escrita en un chat nuevo. Que además la envíe sola depende de claude.ai, no de Lurch; si solo la deja escrita, se envía con ↩ en el navegador. Se usa siempre el navegador, aunque esté instalada la app de escritorio de Claude.
- La lista de palabras clave es fija, en `SearchCore`. No se edita desde Ajustes.

### 19.2 Resultados
- Cuando la consulta es una búsqueda web, la lista muestra **solo una fila**, la de la búsqueda web: no se rankean apps ni archivos y **no se consulta Spotlight**. El resultado es final al instante (sección 4, "Altura estable"), así que el panel queda con una fila.
- Mientras la consulta siga siendo una búsqueda web, los re-rankeos diferidos (refresco de apps, elementos conocidos) **no** reemplazan esa fila.
- Al borrar hasta volver a `g ` o `g`, vuelve la búsqueda normal.
- **Fila:**
  - título: `Buscar en Google «<texto>»` o `Preguntar a Claude «<texto>»`, truncado al final;
  - subtítulo: `Se abre en <navegador>`, con el nombre visible del navegador por defecto (por ejemplo, "Se abre en Brave Browser"), o `Se abre en el navegador` si no se puede saber cuál es;
  - ícono: el del navegador por defecto (`NSWorkspace.shared.urlForApplication(toOpen:)` con una URL `https`), o el SF Symbol `globe` si no hay. El ícono de la derecha de la barra (el del primer resultado) es el mismo.
- La fila tiene una **identidad estable por proveedor** (no cambia con cada tecla): la selección no salta y la fila no hace el fade-in de filas nuevas a cada letra. Su título sí se actualiza con cada tecla.
- No hay autocompletado en línea con una búsqueda web.

### 19.3 Teclado y mouse (fila de búsqueda web)
| Tecla | Acción |
|---|---|
| ↩, doble clic o ⌘1 | Oculta el panel y abre la URL con `NSWorkspace.shared.open(url)`, es decir, en el navegador por defecto |
| ⌘↩ | Lo mismo que ↩ (no hay nada que mostrar en Finder) |
| ⌘C (sin texto seleccionado en el campo) | Copia la URL |

- Las búsquedas web **no** se registran en el aprendizaje (`UsageStore`, sección 6.1): no son rutas.
- Si `open` devuelve `false`, se registra el error en el log.

### 19.4 Código
- `SearchCore/WebSearch.swift` (sin AppKit): el proveedor (`google`, `claude`), la petición (proveedor, texto y URL), `parse(_:)` de la consulta cruda (devuelve `nil` si no es una búsqueda web), la construcción de la URL con la codificación de 19.1 y el título de la fila.
- `SearchCandidate` suma un campo opcional para la búsqueda web, con valor `nil` por defecto en el `init`, como pide la sección 8. Las apps y los archivos no cambian.
- `SearchController.updateQuery` decide la búsqueda web antes que nada, en un solo lugar; `SearchTool` abre la URL; `ResultRowView` y la barra pintan el ícono y el subtítulo de 19.2.
- **Logs** (categoría `search`): con `--debug`, "Búsqueda web: google (N caracteres)" al abrirla. **Nunca** el texto buscado.
- **Rendimiento:** detectar la búsqueda web es leer el primer token; la fase instantánea sigue por debajo de 8 ms (sección 9).

### 19.5 Pruebas
- **Automáticas** (`CoreChecks`, en `SearchChecks.swift`):
  - detecta `g` y `c` en mayúsculas y minúsculas, con espacios al principio, al final y repetidos entre la palabra clave y el texto; el texto conserva mayúsculas, tildes y espacios internos;
  - no detecta `""`, `g`, `g `, `gmail`, `go test`, `google maps`, `c`, `calendario` ni `x hola`;
  - URLs exactas: `g hola mundo` → `https://www.google.com/search?q=hola%20mundo`; `g c++ & go #1` → `…?q=c%2B%2B%20%26%20go%20%231`; `c ¿qué es?` → `https://claude.ai/new?q=%C2%BFqu%C3%A9%20es%3F`;
  - títulos `Buscar en Google «hola»` y `Preguntar a Claude «hola»`;
  - la identidad de la fila es la misma para `g ho` y `g hola`, y distinta entre `g hola` y `c hola`.
- **Prohibido en pruebas automáticas:** abrir el navegador o cualquier URL, simular teclas y mandar preguntas a Claude. Para ver la fila: `open build/Lurch.app --args --show --query "g hola"`.
- **Las pruebas de verdad las hace el usuario:** `g` y `c` con ↩, ⌘1 y doble clic; ⌘C copia la URL; borrar hasta `g` vuelve a la búsqueda normal; con otro navegador por defecto cambian el ícono y el subtítulo.
