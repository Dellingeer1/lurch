# spotlight-light

Buscador personal para macOS pensado como reemplazo directo del buscador de Alfred. `⌘Space` abre un panel flotante en el centro de la pantalla donde escribes para abrir apps, archivos y carpetas al instante.

Busca apps mediante un catálogo en memoria y archivos usando el índice de Spotlight (`MDQuery`), sin indexador propio. Aprende qué eliges para cada consulta. Está escrito en Swift 6 y AppKit, sin dependencias externas.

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

Con firma ad-hoc (`codesign --sign -`), cada compilación cambia la identidad de la app y macOS revoca permisos como "Gestión de apps". Para conservarlos entre actualizaciones, crea una sola vez un certificado autofirmado genérico (sirve para todas tus apps personales):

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
| `⌘Q` | Cierra la aplicación |
| Clic | Selecciona la fila y mantiene el foco en el campo |
| Doble clic | Abre el resultado |

También funcionan `⌘A`, `⌘V`, `⌘X` y `⌘Z` dentro del campo de búsqueda, y `⌫`/`⌦` limpia el autocompletado sin volver a aplicarlo hasta la siguiente inserción.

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

## Desarrollo

### Comandos principales

```zsh
swift build                   # Compila en debug (debe quedar con 0 warnings)
swift run CoreChecks          # Ejecuta las pruebas de SpotlightLightCore (no hay XCTest)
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
- `--debug`: registra en el log los tiempos en milisegundos de cada etapa, el catálogo de apps y los 5 primeros resultados.
- `--query <texto>`: precarga el texto inicial en el panel cuando se usa junto con `--show`.
- `--unregister-login-item`: elimina el registro de inicio de sesión (`SMAppService.mainApp`) y termina sin mostrar interfaz.

### Logs

```zsh
/usr/bin/log stream --info --predicate 'subsystem == "local.spotlight-light"'
```

Usa siempre `/usr/bin/log`: en `zsh`, `log` sin ruta es un comando interno de la shell y no hace nada. Los mensajes de nivel `info` no se persisten en disco, así que `log show` no los devuelve; hay que dejar `log stream` abierto mientras lanzas o pruebas la app.

### Estructura del proyecto

- `Sources/SpotlightLightCore/`: lógica pura sin AppKit (`TextNormalizer`, `AppCatalog`, `SpotlightQuery`, `Ranker`, `UsageStore`).
- `Sources/SpotlightLight/`: interfaz AppKit, atajo Carbon y orquestación (`AppDelegate`, `HotKey`, `SearchPanel`, `SearchViewController`, `ResultRowView`, `Theme`, `IconCache`, `SearchController`).
- `Sources/CoreChecks/`: suite de comprobaciones ejecutada con `swift run CoreChecks`.
- `Resources/Info.plist`: metadatos del bundle (`local.spotlight-light`, `LSUIElement = true`).
- `Resources/AppIcon.svg`: diseño del ícono (el mayordomo). Para cambiarlo, edita el SVG y corre `swift scripts/make-icon.swift`, que regenera `Resources/AppIcon.icns`.
- `scripts/`: scripts de ícono, empaquetado, instalación y desinstalación (`make-icon.swift`, `build.sh`, `install.sh`, `uninstall.sh`).

La especificación completa está en [docs/SPEC.md](docs/SPEC.md) y las reglas de trabajo en [AGENTS.md](AGENTS.md).

## Solución de problemas

### ⌘Space y fn+F4 no hacen nada después de pulsar ⌘Q

`⌘Q` con el panel abierto cierra la app entera (para cerrar solo el panel usa `Esc`). Sin la app abierta nadie escucha `⌘Space` ni `F18`, por eso fn+F4 tampoco responde. Vuelve a abrirla con `open ~/Applications/"Spotlight Light.app"` o desde Finder (carpeta Aplicaciones de tu usuario). No muestra ventana ni ícono en el Dock: comprueba que funciona con `⌘Space`. También se abre sola al iniciar sesión.

### ⌘Space no hace nada (o aparece una alerta al abrir)

Otra aplicación tiene tomado `⌘Space` (normalmente Alfred o el atajo de Spotlight del sistema). Sin `--show`, Spotlight Light muestra una alerta al arrancar y se cierra. Quita el atajo en Alfred (**Preferencias → General → Alfred Hotkey**) o en **Configuración del Sistema → Teclado → Atajos de teclado → Spotlight**, y vuelve a abrir la app.

### Aviso de macOS "se impidió que Spotlight Light modificara apps"

Al abrir una app con el método estándar de LaunchServices, macOS intenta escribir la fecha de último uso dentro del paquete `.app`, lo que dispara la protección **Gestión de apps**. Spotlight Light ya lo mitiga abriendo los `.app` con `openApplication` y `addsToRecentItems = false`.

Si el aviso aparece alguna vez, habilita el permiso en **Configuración del Sistema → Privacidad y seguridad → Gestión de apps**. Si usas el certificado `Dellingeer` (o el configurado en `SIGN_IDENTITY`) al instalar, no tendrás que volver a concederlo tras actualizar.

### El nombre de una app no aparece en tu idioma

El bundle incluye `CFBundleAllowMixedLocalizations = true` en [Resources/Info.plist](Resources/Info.plist) para que el sistema resuelva los nombres localizados según tu idioma (por ejemplo, *Configuración del Sistema*). Además, el ranking compara siempre contra el nombre localizado y contra el nombre en disco (por ejemplo, `System Settings.app`), así que puedes buscarlo en cualquiera de los dos idiomas.

### Un archivo no aparece en los resultados

La búsqueda de archivos depende por completo del índice de Spotlight (`MDQuery`). Si una carpeta está excluida en **Configuración del Sistema → Spotlight → Privacidad de búsqueda** o aún no terminó de indexarse, Spotlight Light tampoco la verá. Recuerda además que los archivos recién aparecen a partir del tercer carácter escrito (antes solo se muestran apps y rutas ya elegidas).
