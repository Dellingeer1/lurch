# spotlight-light

**Versión 1.0**

Mayordomo personal para macOS: una sola app en segundo plano (sin ícono en el Dock) que reúne varias herramientas en Swift 6 y AppKit, sin dependencias externas:

- **Búsqueda y cuadrícula de apps** (reemplazo del buscador de Alfred): `⌘Space` abre un panel flotante en el centro de la pantalla donde escribes para abrir apps, archivos y carpetas al instante. Usa un catálogo en memoria para apps, el índice de Spotlight (`MDQuery`) para archivos (sin indexador propio) y aprende qué eliges para cada consulta.
- **Gestión de ventanas** (reemplazo de Rectangle): atajos `⌃⌥` y arrastre a bordes o esquinas para acomodar ventanas en mitades, cuartos y pantalla maximizada.

## Requisitos

- macOS 14 o posterior (desarrollado en macOS 26, arm64).
- Command Line Tools de Xcode con Swift 6 (no hace falta instalar Xcode).

## Instalar y desinstalar

### Instalación para uso diario

```zsh
./scripts/install.sh
```

El script hace lo siguiente:

1. Compila en release (`swift build -c release`) y arma el bundle reutilizando `./scripts/build.sh`.
2. Cierra cualquier instancia previa de `Spotlight Light.app`.
3. Copia la app a `~/Applications/Spotlight Light.app` (o al directorio indicado en `INSTALL_DIR`).
4. Firma el bundle con el certificado indicado en `SIGN_IDENTITY` (por defecto `Dellingeer`). Si no existe en el Llavero, usa firma ad-hoc (`-`) y muestra un aviso con los pasos.
5. Si el destino es `~/Applications` o `/Applications`, instala y aplica el LaunchAgent de la tecla `fn+F4` (ver [Tecla de Apps (fn+F4)](#tecla-de-apps-fnf4)).
6. Abre la app instalada. Al arrancar desde `~/Applications` o `/Applications`, se registra automáticamente para abrir al iniciar sesión mediante `SMAppService.mainApp`.

Para probar una instalación sin tocar `~/Applications`:

```zsh
INSTALL_DIR="$PWD/build/install-test" ./scripts/install.sh
```

Cuando corre desde una ruta distinta a `~/Applications` o `/Applications`, no se registra como ítem de inicio de sesión ni instala la reasignación de `fn+F4`.

### Certificado estable (recomendado)

Con firma ad-hoc (`codesign --sign -`), cada compilación cambia la identidad de la app y macOS revoca permisos como "Gestión de apps" o "Accesibilidad". Para conservarlos entre actualizaciones, crea una sola vez un certificado autofirmado genérico (sirve para todas tus apps personales):

1. Abre **Acceso a Llaveros** (*Keychain Access*).
2. Ve a **Acceso a Llaveros → Asistente para certificados → Crear un certificado…**
3. Configura:
   - **Nombre:** `Dellingeer` (o el nombre que quieras pasar por `SIGN_IDENTITY`)
   - **Tipo de identidad:** Raíz autofirmada
   - **Tipo de certificado:** Firma de código
4. Vuelve a ejecutar `./scripts/install.sh` (o `SIGN_IDENTITY="Tu Certificado" ./scripts/install.sh`).

### Desinstalación

```zsh
./scripts/uninstall.sh
```

Cierra la app, quita el registro de inicio de sesión ejecutando `--unregister-login-item` sobre la copia instalada, elimina el LaunchAgent de `fn+F4` y limpia la reasignación de `hidutil` si coincide con la nuestra (solo cuando `INSTALL_DIR` es `~/Applications` o `/Applications`), y elimina `~/Applications/Spotlight Light.app` (respeta `INSTALL_DIR` si se usó uno distinto).

Por defecto conserva los datos de aprendizaje en `~/Library/Application Support/spotlight-light/`. Para borrar también esa carpeta:

```zsh
./scripts/uninstall.sh --purge
```

## Uso

Al escribir una o dos letras, solo se muestran apps y elementos que ya elegiste antes; los resultados son inmediatos porque no se consulta Spotlight. A partir de la 3.ª letra se lanzan dos búsquedas en Spotlight: primero por inicio de palabra en el nombre visible y luego por subcadena en el nombre en disco.

Cuando el primer resultado empieza por lo que escribiste, el campo completa el nombre en línea y añade ` — Abrir`. La parte completada queda seleccionada para que la siguiente tecla la reemplace; las búsquedas siempre usan únicamente lo que escribiste tú.

### Cuadrícula de apps

Con el campo vacío, debajo de la barra aparecen tus apps en cuadrícula: arriba las 6 que más usas y, tras una línea, todas las apps en orden alfabético. Las frecuentes salen del contador de aperturas de macOS (`kMDItemUseCount` y `kMDItemLastUsedDate`, que cuentan aperturas desde cualquier lugar) combinado con lo que aprendió el buscador, y pesan más las apps usadas recientemente. Al escribir la primera letra, la cuadrícula da paso a los resultados de búsqueda; al borrar todo, vuelve.

| Atajo / acción (cuadrícula) | Qué hace |
|---|---|
| Flechas o `⌃P` / `⌃N` | La primera selecciona la primera app; después mueven la selección por la cuadrícula |
| `↩` | Abre la app seleccionada (al abrir el panel no hay ninguna seleccionada) |
| `⌘↩` / `⌘C` | Muestra la app en Finder / copia su ruta |
| `⌘1`…`⌘6` | Abre la frecuente 1 a 6 |
| Clic | Abre la app |

### Atajos y mouse (resultados)

| Atajo / acción | Qué hace |
|---|---|
| `⌘Space` | Muestra u oculta el panel |
| `↑` / `↓` o `⌃P` / `⌃N` | Mueve la selección en la lista |
| `↩` | Abre el resultado seleccionado |
| `⌘↩` | Muestra el resultado seleccionado en Finder |
| `⌘C` | Copia la ruta del resultado seleccionado (si no hay texto seleccionado manualmente en el campo) |
| `⌘1`…`⌘9` | Abre directamente el resultado de la fila 1 a la 9 |
| `Tab` o `→` | Acepta el autocompletado en línea cuando está visible |
| `Esc` | Oculta el panel (también al hacer clic fuera) |
| `⌘Q` | Oculta el panel (igual que `Esc`; no cierra la app) |
| Clic | Selecciona la fila y mantiene el foco en el campo |
| Doble clic | Abre el resultado |

También funcionan `⌘A`, `⌘V`, `⌘X` y `⌘Z` dentro del campo de búsqueda, y `⌫`/`⌦` limpia el autocompletado sin volver a aplicarlo hasta la siguiente inserción.

`⌘Q` solo oculta el panel para no dejar sin efecto el resto de herramientas (`⌘Space`, `fn+F4` y gestión de ventanas). Para cerrar la aplicación por completo ejecuta:

```zsh
osascript -e 'quit app id "local.spotlight-light"'
```

### Tecla de Apps (fn+F4)

Con la opción de macOS *"Usar F1, F2… como teclas de función estándar"* activa, `fn+F4` envía la tecla especial de la lupa (`0xC00000221`), que normalmente abre el Spotlight del sistema. Al instalar en `~/Applications` o `/Applications`, `./scripts/install.sh` configura un LaunchAgent (`~/Library/LaunchAgents/local.spotlight-light.keymap.plist`) con `hidutil` para reasignar esa tecla a `F18` (`0x70000006D`), y Spotlight Light registra `F18` para abrir la cuadrícula de apps (`/System/Applications/Apps.app`).

- `F4` sin `fn` no cambia: sigue funcionando como tecla de función `F4`.
- `./scripts/uninstall.sh` borra el LaunchAgent y restablece `UserKeyMapping` a `[]` únicamente si la reasignación activa coincide exactamente con la nuestra.

## Cómo decide el orden

El `Ranker` filtra y ordena los candidatos combinando varios criterios:

- **Coincidencia por nombre:** evalúa nombre visible y nombre en disco (en minúsculas y sin diacríticos). Puntúa más alto la coincidencia exacta (100), seguida por prefijo del nombre (80), prefijo de palabra incluyendo *camelCase* y separadores (60), acrónimo para consultas de un token de 2+ letras como `vsc` (50) y subcadena (30). Si un token no coincide, el candidato se descarta.
- **Apps primero:** las aplicaciones suman +40 puntos.
- **Uso reciente y frecuencia de macOS:** suma puntos si `lastUsed` es de los últimos 7 o 30 días, y según el contador `kMDItemUseCount` de Spotlight.
- **Aprendizaje propio:** cada vez que abres un resultado, lo muestras en Finder o copias su ruta, se guarda `(consulta, ruta, fecha)` en `~/Library/Application Support/spotlight-light/usage.json`. Las rutas ya elegidas para una consulta (o prefijo/extensión de ella) reciben un impulso fuerte, además de un bono por uso general.
- **Importación desde Alfred:** en el primer arranque lee `~/Library/Application Support/Alfred/Databases/knowledge.alfdb` en modo estrictamente de solo lectura para importar tu historial y *latching* previos, sin modificar la base de Alfred.
- **Penalización de rutas:** resta −40 puntos si la ruta pasa por dependencias, cachés o carpetas generadas (`Library`, `node_modules`, componentes que empiezan por `.`, `.app/Contents`, `go/pkg/mod`, `.build`, `target`, `vendor`, `Pods`, `DerivedData`, `__pycache__`, `site-packages`, `venv`, `.venv`, `dist`, `build`) y −1 por nivel de profundidad tras el 4.º componente. Quedan exentos de la penalización por `Library` los archivos en `~/Library/CloudStorage/`, `~/Library/Mobile Documents/` y las apps en `/System/Library/CoreServices/` (como `Finder.app`).

## Ventanas

Reemplaza a **Rectangle** (no uses los dos a la vez para evitar conflictos). Además, el mosaico nativo de macOS debe seguir apagado en **Configuración del Sistema → Escritorio y Dock → Ventanas** para que no intenten acomodar las ventanas dos sistemas a la vez.

### Atajos de teclado

Actúan sobre la ventana enfocada de la app activa y respetan la zona útil de la pantalla (sin tapar la barra de menú ni el Dock):

| Atajo | Qué hace |
|---|---|
| `⌃⌥←` / `⌃⌥→` / `⌃⌥↑` / `⌃⌥↓` | Acomoda la ventana en esa mitad. Si ya está ahí y hay un monitor vecino en esa dirección, la pasa a la mitad opuesta de ese monitor (el borde que toca) |
| `⌃⌥→`+`↑` / `⌃⌥←`+`↑` / `⌃⌥→`+`↓` / `⌃⌥←`+`↓` | Mantén una flecha y pulsa la perpendicular (en cualquier orden) para acomodar en el cuarto superior derecho, superior izquierdo, inferior derecho o inferior izquierdo, en la pantalla donde estaba la ventana antes de la primera flecha |
| `⌃⌥↩` | Maximiza la ventana en la zona útil de la pantalla actual (no crea un escritorio de pantalla completa nativa) |
| `⌃⌥⌫` | Vuelve al tamaño y la posición previos a que la ventana fuera acomodada (o anteriores a la primera flecha al armar un cuarto) |

### Arrastrar a bordes y esquinas

Al arrastrar una ventana por su barra de título hasta un borde o esquina aparece una vista previa translúcida con el rectángulo destino; al soltar dentro de la zona se acomoda, y al salir de la zona la vista previa desaparece (el movimiento se detecta mediante el servidor de ventanas con `CGWindowListCopyWindowInfo`, y Accesibilidad se consulta una sola vez al confirmarlo):

- **Bordes** izquierdo, derecho, superior o inferior (≤ 5 pt del borde): mitad correspondiente.
- **Esquinas** (≤ 5 pt de un borde y ≤ 20 pt del borde perpendicular): cuarto correspondiente.
- **Bordes compartidos entre pantallas:** si al otro lado del borde hay otro monitor pegado, ese borde no activa zonas para que el cursor pase libremente de una pantalla a otra.

**Ventanas con tamaño mínimo** (por ejemplo WhatsApp, de 800×600): si no caben en la mitad o el cuarto elegidos, se mueven sin cambiar su tamaño para quedar enteras dentro de la pantalla, pegadas al borde o la esquina correspondientes.

### Permiso de Accesibilidad

La herramienta usa la API de Accesibilidad de macOS para leer y mover ventanas de otras aplicaciones. Concede el permiso una sola vez en **Configuración del Sistema → Privacidad y seguridad → Accesibilidad** activando `Spotlight Light`:

- Si falta el permiso al arrancar o al pulsar un atajo `⌃⌥`, Spotlight Light muestra el diálogo del sistema para ir a ese ajuste (el arrastre sin permiso se ignora en silencio).
- En cuanto lo activas funciona al instante, sin necesidad de reiniciar la app.
- Con firma estable (`Dellingeer` o el certificado configurado en `SIGN_IDENTITY`), macOS conserva el permiso entre actualizaciones.

## Desarrollo

### Comandos principales

```zsh
swift build                   # Compila en debug (debe quedar con 0 warnings)
swift run CoreChecks          # Ejecuta las pruebas de SearchCore y WindowsCore (no hay XCTest)
swift scripts/make-icon.swift # Regenera Resources/AppIcon.icns desde Resources/AppIcon.svg
./scripts/build.sh            # Compila en release y arma build/Spotlight Light.app (ad-hoc)
./scripts/build.sh --run      # Igual que build.sh, cierra la instancia previa y la abre
```

### Argumentos de lanzamiento

Puedes probar la app compilada con `open`:

```zsh
open "build/Spotlight Light.app" --args --show
open "build/Spotlight Light.app" --args --show --debug --query "saf"
```

- `--show`: abre el panel al arrancar. Si `⌘Space` está ocupado, solo registra el error en el log y continúa sin mostrar la alerta modal.
- `--debug`: registra en el log los tiempos en milisegundos de cada etapa de búsqueda, el catálogo de apps, los 5 primeros resultados, cada acción de ventanas (app, acción, pantalla, marco pedido/real y milisegundos) y los cambios de estado durante el arrastre.
- `--query <texto>`: precarga el texto inicial en el panel cuando se usa junto con `--show`.
- `--unregister-login-item`: elimina el registro de inicio de sesión (`SMAppService.mainApp`) y termina sin mostrar interfaz.

### Logs

```zsh
/usr/bin/log stream --info --predicate 'subsystem == "local.spotlight-light"'
```

Usa siempre `/usr/bin/log`: en `zsh`, `log` sin ruta es un comando interno de la shell y no hace nada. Los mensajes de nivel `info` no se guardan en disco, así que `log show` no los devuelve; hay que dejar `log stream` abierto mientras lanzas o pruebas la app.

El subsystem `local.spotlight-light` usa tres categorías: `app` (ciclo de vida y `F18`), `search` (panel, catálogo y búsquedas) y `windows` (atajos, arrastre y Accesibilidad).

### Estructura del proyecto

```
Package.swift
Sources/
  App/                          target ejecutable "SpotlightLight": main.swift y AppDelegate.swift.
                                Ciclo de vida, instancia única, argumentos, login item, tecla F18 → Apps.app.
                                Crea las herramientas y les llama start()/stop().
  Shared/                       target "SharedKit" (AppKit/Carbon): HotKey.swift,
                                AccessibilityPermission.swift y Logging.swift (subsystem de logs).
  Tools/
    Search/
      SearchCore/               target "SearchCore" (sin AppKit): AppCatalog, AppGrid, Ranker,
                                SpotlightQuery, TextNormalizer y UsageStore.
      SearchTool/               target "SearchTool" (AppKit): SearchTool, SearchController, SearchPanel,
                                SearchViewController, ResultRowView, AppGridView, AppGridItem,
                                IconCache y Theme.
    Windows/
      WindowsCore/              target "WindowsCore" (sin AppKit): WindowLayout y ArrowChordTracker.
      WindowsTool/              target "WindowsTool" (AppKit + Accesibilidad): WindowsTool,
                                AccessibilityWindow, WindowServerWindow, DragSnapper,
                                PlacementRegistry y SnapPreviewPanel.
  CoreChecks/                   target ejecutable "CoreChecks": main.swift, SearchChecks.swift y
                                WindowsChecks.swift.
```

- **Reglas de dependencia:** `SpotlightLight` (`App`) → `*Tool` → `*Core` y `SharedKit`. Una herramienta **nunca** importa otra herramienta. Los targets `*Core` no importan AppKit ni `SharedKit`. `CoreChecks` solo depende de los targets `*Core`.
- **IDs de atajos de Carbon:** App `1–9` (`F18 = 2`), Search `10–19` (`⌘Space = 10`) y Windows `20–39` (`20–25` para los atajos `⌃⌥`).
- **Cómo agregar una herramienta nueva:** crea `Sources/Tools/<Nombre>/<Nombre>Core` y `<Nombre>Tool`, declara sus targets en [Package.swift](Package.swift), documenta su diseño en `docs/<NOMBRE>.md`, añade sus comprobaciones en `Sources/CoreChecks/<Nombre>Checks.swift` (invocándolas desde [Sources/CoreChecks/main.swift](Sources/CoreChecks/main.swift)) y créala/arráncala en [Sources/App/AppDelegate.swift](Sources/App/AppDelegate.swift) con `start()` y `stop()`.
- **Otros archivos:** [Resources/Info.plist](Resources/Info.plist) (`local.spotlight-light`, `LSUIElement = true`), `Resources/AppIcon.svg` (edítalo y corre `swift scripts/make-icon.swift` para regenerar `Resources/AppIcon.icns`) y `scripts/` (`make-icon.swift`, `build.sh`, `install.sh`, `uninstall.sh`).

La especificación general y de búsqueda está en [docs/SPEC.md](docs/SPEC.md), la de ventanas en [docs/WINDOWS.md](docs/WINDOWS.md) y las reglas de trabajo en [AGENTS.md](AGENTS.md).

## Solución de problemas

### ⌘Space, fn+F4 o ⌃⌥ no hacen nada (la app no está abierta)

`⌘Q` con el panel abierto ya **no** cierra la app: solo oculta el panel (igual que `Esc`). Si la app se cerró por otro medio (por ejemplo con `osascript -e 'quit app id "local.spotlight-light"'`), nadie escucha `⌘Space`, `F18` ni `⌃⌥`. Vuelve a abrirla con `open ~/Applications/"Spotlight Light.app"` o desde Finder (carpeta Aplicaciones de tu usuario). No muestra ventana ni ícono en el Dock: comprueba que funciona con `⌘Space`. También se abre sola al iniciar sesión.

### Los atajos ⌃⌥ no mueven la ventana

La herramienta de ventanas omite el atajo sin sonido ni alerta en cualquiera de estas situaciones:

- **Falta el permiso de Accesibilidad:** actívalo para `Spotlight Light` en **Configuración del Sistema → Privacidad y seguridad → Accesibilidad**. Si recompilaste con firma ad-hoc, quita y vuelve a activar el permiso (o usa un certificado estable como `Dellingeer`).
- **La ventana está en pantalla completa nativa:** las ventanas con `AXFullScreen` activo no se mueven ni redimensionan; sal primero de la pantalla completa.
- **La app activa es Spotlight Light** (o no hay una ventana estándar enfocada): los atajos actúan sobre la ventana enfocada de la app en primer plano y omiten el propio panel, ventanas flotantes o diálogos del sistema.

### El arrastre a los bordes no acomoda la ventana

Para diagnosticar qué ocurre durante el arrastre:

1. Cierra la app en ejecución y ábrela con `--debug`:

   ```zsh
   osascript -e 'quit app id "local.spotlight-light"'
   open ~/Applications/"Spotlight Light.app" --args --debug
   ```

2. En otra terminal, observa los mensajes de la categoría `windows`:

   ```zsh
   /usr/bin/log stream --info --predicate 'subsystem == "local.spotlight-light" AND category == "windows"'
   ```

3. Arrastra una ventana hasta un borde o esquina y revisa las líneas que aparecen:
   - **`Arrastre: ventana encontrada`**: el servidor de ventanas (`CGWindowListCopyWindowInfo`) identificó la ventana bajo el clic inicial.
   - **`Arrastre: movimiento confirmado`**: la ventana se desplazó (> 2 pt) sin cambiar de tamaño, confirmando un movimiento real y no un clic ni un redimensionado.
   - **`Arrastre: resolución AX por posición`** o **`Arrastre: resolución AX por lista`**: al confirmar el movimiento se resolvió una sola vez la ventana vía Accesibilidad (primero bajo el cursor; si no coincide, entre la lista de ventanas de esa app).
   - **`Arrastre: entra en zona`**: el cursor entró en una zona de borde o esquina válidos y debería mostrarse la vista previa.
   - **`Arrastre finalizado: dragged=N, estado=…, acción=…`**: resumen al soltar el mouse con los eventos `.leftMouseDragged` recibidos, el estado final y la acción aplicada. Si `dragged=0` en un arrastre real, significa que no están llegando eventos de arrastre.

4. Al terminar, cierra la instancia de depuración y vuelve a abrir la app normal (sin `--debug`):

   ```zsh
   osascript -e 'quit app id "local.spotlight-light"'
   open ~/Applications/"Spotlight Light.app"
   ```

### ⌘Space no hace nada (o aparece una alerta al abrir)

Otra aplicación tiene tomado `⌘Space` (normalmente Alfred o el atajo de Spotlight del sistema). Spotlight Light muestra una alerta al arrancar, pero sigue abierta y los atajos `⌃⌥` y `fn+F4` funcionan igual. Quita el atajo en Alfred (**Preferencias → General → Alfred Hotkey**) o en **Configuración del Sistema → Teclado → Atajos de teclado → Spotlight**, y vuelve a abrir la app.

### Aviso de macOS "se impidió que Spotlight Light modificara apps"

Al abrir una app con el método estándar de LaunchServices, macOS intenta escribir la fecha de último uso dentro del paquete `.app`, lo que dispara la protección **Gestión de apps**. Spotlight Light ya lo mitiga abriendo los `.app` con `openApplication` y `addsToRecentItems = false`.

Si el aviso aparece alguna vez, habilita el permiso en **Configuración del Sistema → Privacidad y seguridad → Gestión de apps**. Si usas el certificado `Dellingeer` (o el configurado en `SIGN_IDENTITY`) al instalar, no tendrás que volver a concederlo tras actualizar.

### El nombre de una app no aparece en tu idioma

El bundle incluye `CFBundleAllowMixedLocalizations = true` en [Resources/Info.plist](Resources/Info.plist) para que el sistema resuelva los nombres localizados según tu idioma (por ejemplo, *Configuración del Sistema*). Además, el ranking compara siempre contra el nombre localizado y contra el nombre en disco (por ejemplo, `System Settings.app`), así que puedes buscarlo en cualquiera de los dos idiomas.

### Un archivo no aparece en los resultados

La búsqueda de archivos depende por completo del índice de Spotlight (`MDQuery`). Si una carpeta está excluida en **Configuración del Sistema → Spotlight → Privacidad de búsqueda** o aún no terminó de indexarse, Spotlight Light tampoco la verá. Recuerda además que los archivos recién aparecen a partir del tercer carácter escrito (antes solo se muestran apps y rutas ya elegidas).
