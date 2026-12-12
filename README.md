# Lurch

**Versión 1.2.9**

Lleva el nombre de Lurch, el mayordomo de los Locos Addams, a tono con el ícono. Es una app de código abierto (licencia MIT) para macOS que corre en segundo plano (sin ícono en el Dock y con un ícono en la barra de menús —monóculo, bigote y pajarita—) y reúne varias herramientas en Swift 6 y AppKit, sin dependencias externas:

- **Búsqueda y cuadrícula de apps** (reemplazo del buscador de Alfred): `⌘Space` abre un panel flotante en el centro de la pantalla donde escribes para abrir apps, archivos y carpetas al instante, o eliges entre tus apps en cuadrícula cuando el campo está vacío. Usa un catálogo en memoria para apps, el índice de Spotlight (`MDQuery`) para archivos (sin indexador propio) y aprende qué eliges para cada consulta. Con `g <texto>` busca en Google y con `c <texto>` le pregunta a Claude, en el navegador por defecto.
- **Gestión de ventanas** (reemplazo de Rectangle): atajos `⌃⌥` y arrastre a bordes o esquinas para acomodar ventanas en mitades, cuartos y pantalla maximizada.
- **Historial del portapapeles** (`⌘⇧V`): guarda los textos, imágenes y archivos que copias para buscarlos al instante con vista previa y pegarlos directo en la app donde estabas.
- **Íconos de la barra de menús** (reemplazo de Hidden Bar): oculta los íconos de la barra que no necesitas ver siempre y muéstralos con un clic en una flecha propia; mantén `⌘` sobre la barra para elegir cuáles se ocultan *(opcional, apagado por defecto en Ajustes)*.
- **Barra de menús, Ajustes y actualizaciones**: menú rápido en la barra, ventana de Ajustes para encender o apagar cada herramienta, arranque al iniciar sesión y actualización desde GitHub en un clic.

## Requisitos

- **macOS 14** o posterior (`LSMinimumSystemVersion` `14.0`).
- **Mac con Apple Silicon**: el binario se compila solo para arquitectura `arm64` (`swift build -c release` en [scripts/build.sh](scripts/build.sh) y [Package.swift](Package.swift), sin compilación universal para Intel).

*(Para compilar desde el código fuente también necesitas las Command Line Tools de Xcode con Swift 6; ver [Desarrollo](#desarrollo)).*

## Instalar

1. Descarga `Lurch-<versión>.zip` (por ejemplo, `Lurch-1.2.9.zip`) desde [la última release en GitHub](https://github.com/Dellingeer1/lurch/releases/latest).
2. Abre el archivo `.zip` para descomprimirlo y mueve **Lurch.app** a la carpeta **Aplicaciones** (`/Applications` o `~/Applications`).
3. **Primera apertura (Gatekeeper):** la app no está notarizada por Apple (requiere una cuenta de desarrollador de pago), así que la primera vez macOS la bloqueará. Ve a **Configuración del Sistema → Privacidad y seguridad** y pulsa **Abrir igualmente**. Solo hace falta hacerlo la primera vez; las actualizaciones posteriores conservan la firma y no vuelven a pedirlo.
4. Al abrirse verás la ventana de **Ajustes**, donde puedes revisar **Abrir al iniciar sesión** (activado por defecto cuando la app está en Aplicaciones) y cada herramienta.
5. **Permiso de Accesibilidad:** necesario para ordenar ventanas, para que el historial del portapapeles pegue directamente (`⌘V`) y para mostrar la guía con `⌘` de la barra de menús. Activa `Lurch` una sola vez en **Configuración del Sistema → Privacidad y seguridad → Accesibilidad**.

> **Sobre `fn+F4`:** la reasignación de `fn+F4` para abrir la cuadrícula de apps de macOS (`Apps.app`) utiliza `hidutil` mediante un LaunchAgent y **solo se instala al compilar e instalar desde el código** con `./scripts/install.sh` (ver [Tecla de Apps (fn+F4)](#tecla-de-apps-fnf4)). Si instalas la app descargada desde GitHub, todas las demás herramientas funcionan igual.

## Actualizar

Con **Buscar actualizaciones automáticamente** activado en Ajustes (viene encendido por defecto), Lurch consulta [la última release en GitHub](https://github.com/Dellingeer1/lurch/releases/latest) una vez al día (cada 20 horas o más desde la última revisión exitosa; 10 segundos después de arrancar o al despertar el Mac, sin timers periódicos). Si no hay novedades o falla la conexión, no interrumpe con avisos; **nunca instala nada sin que se lo pidas**.

Cuando hay una versión nueva:

- Aparece **Actualizar a la versión X…** arriba de todo en el menú de la barra de menús (abre los Ajustes).
- En **Ajustes → Actualizaciones**, puedes pulsar **Ver novedades…** para abrir las notas en el navegador o **Instalar y reiniciar**.

Al pulsar **Instalar y reiniciar**, la app descarga el `.zip`, descomprime el paquete, comprueba que el identificador, la versión y la firma de código coincidan exactamente con la app en ejecución, reemplaza la app y se reinicia sola.

El actualizador consulta GitHub sin guardar caché ni cookies en disco y, en cada arranque —aunque la revisión automática esté apagada—, Lurch borra los restos que dejaban versiones anteriores (hoy, la caché de red en `~/Library/Caches/io.github.dellingeer1.lurch/` y `~/Library/HTTPStorages/io.github.dellingeer1.lurch/`).

**Si macOS pide el permiso de "Gestión de apps":** cuando la app se descargó con el navegador, macOS puede impedir que se reemplace a sí misma al actualizar. Si ocurre, Ajustes muestra el aviso con el botón **Abrir Gestión de apps…**: activa `Lurch` en **Configuración del Sistema → Privacidad y seguridad → Gestión de apps** y pulsa **Reintentar**.

## Uso

### Búsqueda y cuadrícula de apps

Al escribir una o dos letras, solo se muestran apps y elementos que ya elegiste antes; los resultados son inmediatos porque no se consulta Spotlight. A partir de la 3.ª letra se lanzan dos búsquedas en Spotlight: primero por inicio de palabra en el nombre visible y luego por subcadena en el nombre en disco.

Cuando el primer resultado empieza por lo que escribiste, el campo completa el nombre en línea y añade ` — Abrir`. La parte completada queda seleccionada para que la siguiente tecla la reemplace; las búsquedas siempre usan únicamente lo que escribiste tú.

#### Cuadrícula de apps

Con el campo vacío, debajo de la barra aparecen tus apps en cuadrícula: arriba las 6 que más usas y, tras una línea, todas las apps en orden alfabético. Las frecuentes salen del contador de aperturas de macOS (`kMDItemUseCount` y `kMDItemLastUsedDate`, que cuentan aperturas desde cualquier lugar) combinado con lo que aprendió el buscador, y pesan más las apps usadas recientemente. Al escribir la primera letra, la cuadrícula da paso a los resultados de búsqueda; al borrar todo, vuelve.

| Atajo / acción (cuadrícula) | Qué hace |
|---|---|
| Flechas o `⌃P` / `⌃N` | La primera selecciona la primera app; después mueven la selección por la cuadrícula |
| `↩` | Abre la app seleccionada (al abrir el panel no hay ninguna seleccionada) |
| `⌘↩` / `⌘C` | Muestra la app en Finder / copia su ruta |
| `⌘1`…`⌘6` | Abre la frecuente 1 a 6 |
| Clic | Abre la app |

#### Búsquedas web (g y c)

| Escribes | Se abre en el navegador por defecto |
|---|---|
| `g <texto>` | `https://www.google.com/search?q=<texto>` |
| `c <texto>` | `https://claude.ai/new?q=<texto>` |

- La letra (`g` o `c`, sin distinguir mayúsculas) debe ir seguida de un espacio y texto; `gmail`, `go test` o `calendario` siguen siendo búsquedas normales.
- El panel muestra una sola fila ("Buscar en Google «…»" / "Preguntar a Claude «…»") con el ícono del navegador por defecto y "Se abre en <navegador>", sin buscar apps ni archivos.
- `↩`, `⌘1` o doble clic la abren en el navegador (`⌘↩` hace lo mismo); `⌘C` copia el enlace. No se guardan en el aprendizaje de la búsqueda.
- En Claude, `claude.ai` deja la pregunta escrita en un chat nuevo; si no la envía sola, se envía con `↩` en el navegador.

#### Atajos y mouse (resultados)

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
| `⌘,` | Abre los Ajustes y oculta el panel |
| Clic | Selecciona la fila y mantiene el foco en el campo |
| Doble clic | Abre el resultado |

También funcionan `⌘A`, `⌘V`, `⌘X` y `⌘Z` dentro del campo de búsqueda, y `⌫`/`⌦` limpia el autocompletado sin volver a aplicarlo hasta la siguiente inserción.

`⌘Q` dentro del panel (y en Ajustes) solo oculta o cierra esa ventana para no dejar sin efecto el resto de herramientas (`⌘Space`, `fn+F4`, ventanas, portapapeles e íconos de la barra de menús). La forma normal de cerrar la aplicación por completo es elegir **Salir de Lurch** en el menú del ícono de la barra de menús; también puedes cerrarla desde la terminal:

```zsh
osascript -e 'quit app id "io.github.dellingeer1.lurch"'
```

#### Cómo decide el orden

El `Ranker` filtra y ordena los candidatos combinando varios criterios:

- **Coincidencia por nombre:** evalúa nombre visible y nombre en disco (en minúsculas y sin diacríticos). Puntúa más alto la coincidencia exacta (100), seguida por prefijo del nombre (80), prefijo de palabra incluyendo *camelCase* y separadores (60), acrónimo para consultas de un token de 2+ letras como `vsc` (50) y subcadena (30). Si un token no coincide, el candidato se descarta.
- **Apps primero:** las aplicaciones suman +40 puntos.
- **Uso reciente y frecuencia de macOS:** suma puntos si `lastUsed` es de los últimos 7 o 30 días, y según el contador `kMDItemUseCount` de Spotlight.
- **Aprendizaje propio:** cada vez que abres un resultado, lo muestras en Finder o copias su ruta, se guarda `(consulta, ruta, fecha)` en `~/Library/Application Support/Lurch/usage.json`. Las rutas ya elegidas para una consulta (o prefijo/extensión de ella) reciben un impulso fuerte, además de un bono por uso general.
- **Importación desde Alfred:** en el primer arranque lee `~/Library/Application Support/Alfred/Databases/knowledge.alfdb` en modo estrictamente de solo lectura para importar tu historial y *latching* previos, sin modificar la base de Alfred.
- **Penalización de rutas:** resta −40 puntos si la ruta pasa por dependencias, cachés o carpetas generadas (`Library`, `node_modules`, componentes que empiezan por `.`, `.app/Contents`, `go/pkg/mod`, `.build`, `target`, `vendor`, `Pods`, `DerivedData`, `__pycache__`, `site-packages`, `venv`, `.venv`, `dist`, `build`) y −1 por nivel de profundidad tras el 4.º componente. Quedan exentos de la penalización por `Library` los archivos en `~/Library/CloudStorage/`, `~/Library/Mobile Documents/` y las apps en `/System/Library/CoreServices/` (como `Finder.app`).

### Historial del portapapeles (⌘⇧V)

`⌘⇧V` abre u oculta un panel flotante con lo último que copiaste, con lista a la izquierda y vista previa a la derecha. Mientras el historial esté activo en Ajustes, `⌘⇧V` lo intercepta Lurch y no llega a otras apps; si lo apagas en Ajustes, el atajo vuelve al resto de aplicaciones (conservando lo ya guardado).

- **Qué guarda:** **archivos** copiados (por ejemplo en Finder), **texto** (como texto plano, hasta 512 KB) e **imágenes** (`.png` o `.tiff`, guardadas como PNG hasta 50 MB), además del nombre de la app de origen. Si una copia incluye varios tipos (como celdas de Excel o diapositivas de Keynote), aplica este orden de prioridad: archivos → texto → imagen. Si copias algo que ya existe en el historial, sube al primer lugar sin duplicarse.
- **Privacidad:** ignora textos vacíos, contenido marcado como privado o transitorio según la convención de `nspasteboard.org` (y convenciones heredadas como `com.agilebits.onepassword` y `de.petermaurer.TransientPasteboardType`) y cualquier copia realizada desde gestores de contraseñas (**Contraseñas** de Apple, **Acceso a Llaveros**, **1Password**, **Bitwarden** y **KeePassXC**). El contenido copiado nunca se escribe en los logs.
- **Límites y guardado:** conserva hasta **1 000 elementos** (máximo **100 imágenes** y **20 MB** de texto en total) durante el plazo elegido en Ajustes (**24 horas**, **7 días**, **1 mes** por defecto o **3 meses**). Se guarda en `~/Library/Application Support/Lurch/clipboard/` con permisos restringidos (`0700` en la carpeta y `0600` en `history.json` y los PNG).

| Atajo / acción | Qué hace |
|---|---|
| `⌘⇧V` | Muestra u oculta el panel del historial |
| Escribir | Filtra al instante sin distinguir mayúsculas ni tildes (exige todas las palabras en el texto, rutas o app de origen) |
| `↑` / `↓` o `⌃P` / `⌃N` | Mueve la selección y actualiza la vista previa (al abrir queda seleccionado lo último copiado) |
| `↩`, doble clic o `⌘1`…`⌘9` | **Pega directo** en la app anterior (pone el elemento en el portapapeles y simula `⌘V` si hay permiso de Accesibilidad; si falta el permiso, lo deja copiado y pide el permiso) |
| `⌘↩` | Solo copia el elemento al portapapeles, sin simular `⌘V` |
| `⌘⌫` | Borra el elemento seleccionado del historial (sin confirmación) |
| `⌘⇧⌫` o botón **Borrar historial** | Borra todo el historial tras una confirmación en dos pasos dentro de 4 s |
| `⌘,` | Abre los Ajustes y oculta el panel |
| `Esc`, `⌘Q` o clic fuera | Oculta el panel |

### Ventanas

Reemplaza a **Rectangle** (no uses los dos a la vez para evitar conflictos). Además, el mosaico nativo de macOS debe seguir apagado en **Configuración del Sistema → Escritorio y Dock → Ventanas** para que no intenten acomodar las ventanas dos sistemas a la vez.

#### Atajos de teclado

Actúan sobre la ventana enfocada de la app activa y respetan la zona útil de la pantalla (sin tapar la barra de menú ni el Dock):

| Atajo | Qué hace |
|---|---|
| `⌃⌥←` / `⌃⌥→` / `⌃⌥↑` / `⌃⌥↓` | Acomoda la ventana en esa mitad. Si ya está ahí y hay un monitor vecino en esa dirección, la pasa a la mitad opuesta de ese monitor (el borde que toca) |
| `⌃⌥→`+`↑` / `⌃⌥←`+`↑` / `⌃⌥→`+`↓` / `⌃⌥←`+`↓` | Mantén una flecha y pulsa la perpendicular (en cualquier orden) para acomodar en el cuarto superior derecho, superior izquierdo, inferior derecho o inferior izquierdo, en la pantalla donde estaba la ventana antes de la primera flecha |
| `⌃⌥↩` | Maximiza la ventana en la zona útil de la pantalla actual (no crea un escritorio de pantalla completa nativa) |
| `⌃⌥⌫` | Vuelve al tamaño y la posición previos a que la ventana fuera acomodada (o anteriores a la primera flecha al armar un cuarto) |

#### Arrastrar a bordes y esquinas

Al arrastrar una ventana por su barra de título hasta un borde o esquina aparece una vista previa translúcida con el rectángulo destino; al soltar dentro de la zona se acomoda, y al salir de la zona la vista previa desaparece (el movimiento se detecta mediante el servidor de ventanas con `CGWindowListCopyWindowInfo`, y Accesibilidad se consulta una sola vez al confirmarlo):

- **Bordes** izquierdo, derecho, superior o inferior (≤ 5 pt del borde): mitad correspondiente.
- **Esquinas** (≤ 5 pt de un borde y ≤ 20 pt del borde perpendicular): cuarto correspondiente.
- **Bordes compartidos entre pantallas:** si al otro lado del borde hay otro monitor pegado, ese borde no activa zonas para que el cursor pase libremente de una pantalla a otra.

**Ventanas con tamaño mínimo** (por ejemplo WhatsApp, de 800×600): si no caben en la mitad o el cuarto elegidos, se mueven sin cambiar su tamaño para quedar enteras dentro de la pantalla, pegadas al borde o la esquina correspondientes.

#### Permiso de Accesibilidad

La herramienta usa la API de Accesibilidad de macOS para leer y mover ventanas de otras aplicaciones (además de simular `⌘V` al pegar desde el portapapeles y habilitar la guía con `⌘` de la barra de menús). Concede el permiso una sola vez en **Configuración del Sistema → Privacidad y seguridad → Accesibilidad** activando `Lurch`:

- Si falta el permiso al arrancar o al pulsar un atajo `⌃⌥`, Lurch muestra el diálogo del sistema para ir a ese ajuste (el arrastre sin permiso se ignora en silencio).
- En cuanto lo activas funciona al instante, sin necesidad de reiniciar la app.
- Las actualizaciones oficiales conservan la misma firma para mantener este permiso. Si compilas por tu cuenta con un certificado estable (`SIGN_IDENTITY`), macOS también conserva el permiso entre compilaciones.

### Íconos de la barra de menús

Reemplaza a **Hidden Bar**: oculta los íconos de la barra de menús que no necesitas ver siempre y los muestra con un clic en una **flecha** propia. Viene **apagada por defecto** (en **Ajustes → Barra de menús**, interruptor **Ocultar íconos de la barra de menús**) y no depende del ícono de Lurch: funciona aunque **Mostrar en la barra de menús** esté apagado, y el propio ícono de Lurch se puede dejar en la zona oculta como cualquier otro.

Con la función encendida:

- **Clic en la flecha:** un clic muestra u oculta los íconos que están a su izquierda. Apunta a la izquierda cuando están ocultos y a la derecha cuando están a la vista, y cambia de dirección al hacer clic. El ícono de Lurch sigue abriendo su menú con cualquier clic.
- **Cómo elegir qué se oculta:**
  1. Al encenderla aparece la flecha (la primera vez macOS la coloca a la izquierda de todos los íconos, así que al principio no se oculta nada).
  2. Mantén **`⌘`** (sin `⇧`, `⌥` ni `⌃`) con el mouse sobre la barra de menús: se muestran todos los íconos, la flecha se pinta del color de acento y debajo aparece la guía con **"Ocultos"** a la izquierda (o **"← Arrastra aquí para ocultar"** si todavía no hay ninguno) y **"Siempre visibles"** a la derecha. *(Esta guía requiere el permiso de Accesibilidad; si falta, el clic en la flecha funciona igual.)*
  3. Sin soltar `⌘`, arrastra cada ícono a un lado u otro de la flecha.
  4. Suelta `⌘`: todo lo que quedó a la izquierda de la flecha desaparece. macOS guarda la posición de cada ícono y de la flecha entre reinicios; si apagas la función o cierras Lurch, todos los íconos vuelven a verse.
- **Ocultado automático:** tras mostrar los íconos con un clic, Lurch vuelve a ocultarlos pasado el tiempo configurado en **Volver a ocultarlos** (**10 segundos** por defecto; también **5 segundos**, **30 segundos**, **Al minuto** o **Nunca**). Cuando vence la espera, la pospone **2 segundos** si el cursor está sobre la barra, si la guía con `⌘` sigue activa, si mantienes apretado el botón izquierdo del mouse o si hay algún menú abierto.
- **Aviso del notch:** en Mac con notch, si quedan íconos tapados detrás del notch, la etiqueta **"Ocultos"** de la guía indica cuántos no caben (`· N no caben por el notch` o `· 1 no cabe por el notch`).
- **Otros gestores de íconos:** si usas **Hidden Bar**, **Ice** o **Bartender**, ciérralo (Lurch no los cierra por su cuenta), ya que dos gestores a la vez se estorban.
- **Quitar íconos que nunca usas:** macOS permite sacar íconos de la barra sin cerrar la app desde **Configuración del Sistema → Barra de menús** (accesible con el botón **Abrir Barra de menús…** en Ajustes).

### Barra de menús y ciclo de vida

Lurch muestra un **ícono en la barra de menús** (monóculo, bigote y pajarita, desde [Resources/MenuBarIcon.svg](Resources/MenuBarIcon.svg)) mientras está en ejecución. Cualquier clic abre su menú:

| Opción | Atajo en menú | Qué hace |
|---|---|---|
| **Actualizar a la versión X…** | — | Solo aparece arriba del menú cuando hay una versión nueva en GitHub; abre los Ajustes |
| **Buscar** | `⌘Space` | Abre el panel de búsqueda (desactivado si la búsqueda está apagada en Ajustes) |
| **Historial del portapapeles** | `⌘⇧V` | Abre el historial del portapapeles (desactivado si está apagado en Ajustes) |
| **Ajustes…** | `⌘,` | Abre la ventana de Ajustes |
| **Salir de Lurch** | `⌘Q` | Detiene las herramientas y cierra la app por completo |

Los atajos del menú solo actúan cuando el menú está desplegado, por lo que no interfieren con los atajos globales. El ícono puede ocultarse desde Ajustes (**Mostrar en la barra de menús**) o quedar en la zona oculta de la flecha sin afectar a las demás herramientas.

- **Abrir la app** (desde Aplicaciones, Finder, el buscador u `open`), esté corriendo o no, abre la ventana de **Ajustes**. Así puedes volver a Ajustes incluso si ocultaste el ícono de la barra de menús.
- **Al iniciar sesión** (cuando arranca como ítem de inicio) lo hace en silencio, sin abrir ninguna ventana (solo muestra el ícono en la barra de menús si está visible).
- **Cerrar la ventana de Ajustes** (botón rojo, `Esc`, `⌘W` o `⌘Q`) solo cierra la ventana y devuelve el foco a la app anterior: la app sigue corriendo en segundo plano.
- **Cerrar la app:** la forma habitual es **Salir de Lurch** en el menú de la barra de menús; como alternativas siguen disponibles `osascript -e 'quit app id "io.github.dellingeer1.lurch"'` y `./scripts/uninstall.sh`.

### Ajustes

Puedes abrir **Ajustes de Lurch** abriendo la app, eligiendo **Ajustes…** en el menú de la barra de menús, pulsando `⌘,` con el panel de búsqueda o el del portapapeles abierto, o lanzándola con `--settings`. Todos los cambios se aplican al instante, sin botón de guardar:

- **General**
  - **Abrir al iniciar sesión** *(activado por defecto)*: Lurch arranca solo al encender el Mac, sin abrir ventanas. Solo está disponible con la app instalada en `~/Applications` o `/Applications` (en otra ruta el interruptor queda desactivado). Si macOS pide aprobación del usuario, muestra un aviso con el botón **Abrir Ítems de inicio…** para aprobarla en Configuración del Sistema.
  - **Mostrar en la barra de menús** *(activado por defecto)*: muestra u oculta al instante el ícono de la barra de menús.
  - **Permiso de Accesibilidad**: muestra **Concedido** si ya está autorizado, o el botón **Abrir Configuración…** para ir a **Configuración del Sistema → Privacidad y seguridad → Accesibilidad** (*"Lo usan Ventanas, el pegado directo del portapapeles y la guía con ⌘ de la barra de menús."*).
- **Búsqueda**
  - **Buscar con ⌘Space** *(activado por defecto)*: activa o detiene el buscador (al apagarlo oculta el panel si estaba abierto y libera `⌘Space`).
  - **Abrir Apps con fn+F4** *(activado por defecto)*: registra o quita el atajo `F18` que abre `Apps.app` (la reasignación de `fn+F4` a `F18` solo se instala con `./scripts/install.sh` desde el código fuente; apagado, `fn+F4` no hace nada).
- **Ventanas**
  - **Ordenar ventanas** *(activado por defecto)*: activa o detiene los atajos `⌃⌥` y el arrastre a los bordes y esquinas.
- **Barra de menús**
  - **Ocultar íconos de la barra de menús** *(apagado por defecto)*: activa o detiene la ocultación de íconos (*"Haz clic en la flecha para mostrarlos u ocultarlos. Para elegir cuáles, mantén ⌘ con el mouse sobre la barra y arrastra cada ícono a un lado u otro de la flecha."*). Si hay otro gestor abierto (Hidden Bar, Ice o Bartender), avisa para que lo cierres.
  - **Volver a ocultarlos**: elige cuándo se ocultan de nuevo tras mostrarlos con un clic: **A los 5 segundos**, **A los 10 segundos** *(por defecto)*, **A los 30 segundos**, **Al minuto** o **Nunca**. Se desactiva mientras el interruptor anterior esté apagado.
  - **Quitar los íconos que nunca usas**: botón **Abrir Barra de menús…** para abrir **Configuración del Sistema → Barra de menús** y sacar íconos de la barra sin cerrar sus apps.
- **Portapapeles**
  - **Guardar el historial del portapapeles** *(activado por defecto)*: activa o detiene el historial del portapapeles y el atajo `⌘⇧V` (al apagarlo se conserva el historial ya guardado).
  - **Conservar durante**: elige el plazo entre **24 horas**, **7 días**, **1 mes** *(por defecto)* y **3 meses**. Se desactiva cuando el historial está apagado y recorta el historial al instante al cambiarlo.
  - **Borrar el historial**: botón **Borrar…** (siempre activo, incluso con el historial apagado); pide confirmación antes de borrar textos, imágenes y archivos guardados.
- **Actualizaciones**
  - **Buscar actualizaciones automáticamente** *(activado por defecto)*: revisa una vez al día si hay una versión nueva en GitHub. Nunca instala sin preguntarte.
  - **Versión `<actual>`**: muestra cuándo fue la última revisión (o si estás al día, hay una versión nueva disponible, está descargando/verificando/instalando o se actualizó) junto al botón **Buscar ahora** (cambia a **Instalar y reiniciar** con el botón **Ver novedades…** cuando hay una actualización disponible, o a **Reintentar** / **Abrir Gestión de apps…** si falta ese permiso).

## Desarrollo

Para compilar o modificar el proyecto necesitas **macOS 14+**, Mac con **Apple Silicon** (`arm64`) y las **Command Line Tools de Xcode con Swift 6** (no hace falta instalar Xcode).

```zsh
git clone https://github.com/Dellingeer1/lurch.git
cd lurch
```

### Compilar e instalar desde el código

```zsh
./scripts/install.sh
```

El script hace lo siguiente:

1. Compila en release (`swift build -c release`) y arma el bundle reutilizando `./scripts/build.sh`.
2. Cierra cualquier instancia previa de `Lurch.app`.
3. Copia la app a `~/Applications/Lurch.app` (o al directorio indicado en `INSTALL_DIR`).
4. Firma el bundle con el certificado indicado en `SIGN_IDENTITY` (por defecto `Dellingeer`). Si no existe en el Llavero, usa firma ad-hoc (`-`) y muestra un aviso con los pasos.
5. Si el destino es `~/Applications` o `/Applications`, instala y aplica el LaunchAgent de la tecla `fn+F4` (ver [Tecla de Apps (fn+F4)](#tecla-de-apps-fnf4)).
6. Abre la app instalada (muestra los Ajustes). Si corre desde `~/Applications` o `/Applications`, sincroniza el registro de inicio de sesión mediante `SMAppService.mainApp` según el ajuste **Abrir al iniciar sesión** (activado por defecto).

> **Actualizaciones en copias compiladas por ti:** el actualizador verifica que la release descargada de GitHub esté firmada con el mismo certificado que la app en ejecución (`SecCodeCopyDesignatedRequirement` + validación estricta). Por ese motivo, una copia compilada por ti mismo (con firma ad-hoc o con tu propio certificado autofirmado) **no acepta las actualizaciones oficiales** y te avisará que la firma no coincide. Para actualizar una copia propia, vuelve a correr `./scripts/install.sh` tras `git pull`.

Para probar una instalación sin tocar `~/Applications`:

```zsh
INSTALL_DIR="$PWD/build/install-test" ./scripts/install.sh
```

Cuando corre desde una ruta distinta a `~/Applications` o `/Applications`, no registra el ítem de inicio de sesión (el interruptor queda desactivado en Ajustes) ni instala la reasignación de `fn+F4`.

#### Certificado estable (recomendado)

Con firma ad-hoc (`codesign --sign -`), cada compilación cambia la identidad de la app y macOS revoca permisos como "Gestión de apps" o "Accesibilidad". Para conservarlos entre compilaciones propias, crea una sola vez un certificado autofirmado genérico (sirve para todas tus apps personales):

1. Abre **Acceso a Llaveros** (*Keychain Access*).
2. Ve a **Acceso a Llaveros → Asistente para certificados → Crear un certificado…**
3. Configura:
   - **Nombre:** `Dellingeer` (o el nombre que quieras pasar por `SIGN_IDENTITY`)
   - **Tipo de identidad:** Raíz autofirmada
   - **Tipo de certificado:** Firma de código
4. Vuelve a ejecutar `./scripts/install.sh` (o `SIGN_IDENTITY="Tu Certificado" ./scripts/install.sh`).

#### Desinstalación

```zsh
./scripts/uninstall.sh
```

Cierra la app, quita el registro de inicio de sesión ejecutando `--unregister-login-item` sobre la copia instalada, elimina el LaunchAgent de `fn+F4` y limpia la reasignación de `hidutil` si coincide con la nuestra (solo cuando `INSTALL_DIR` es `~/Applications` o `/Applications`), y elimina `~/Applications/Lurch.app` (respeta `INSTALL_DIR` si se usó uno distinto).

Por defecto conserva los datos de aprendizaje y el historial del portapapeles en `~/Library/Application Support/Lurch/`. Para borrar también esa carpeta, las preferencias y las dos carpetas de caché (`~/Library/Caches/io.github.dellingeer1.lurch/` y `~/Library/HTTPStorages/io.github.dellingeer1.lurch/`):

```zsh
./scripts/uninstall.sh --purge
```

#### Tecla de Apps (fn+F4)

Con la opción de macOS *"Usar F1, F2… como teclas de función estándar"* activa, `fn+F4` envía la tecla especial de la lupa (`0xC00000221`), que normalmente abre el Spotlight del sistema. Al instalar en `~/Applications` o `/Applications`, `./scripts/install.sh` configura un LaunchAgent (`~/Library/LaunchAgents/io.github.dellingeer1.lurch.keymap.plist`) con `hidutil` para reasignar esa tecla a `F18` (`0x70000006D`), y Lurch registra `F18` para abrir la cuadrícula de apps (`/System/Applications/Apps.app`).

- `F4` sin `fn` no cambia: sigue funcionando como tecla de función `F4`.
- `./scripts/uninstall.sh` borra el LaunchAgent y restablece `UserKeyMapping` a `[]` únicamente si la reasignación activa coincide exactamente con la nuestra.

### Comandos principales

```zsh
swift build                   # Compila en debug (debe quedar con 0 warnings)
swift run CoreChecks          # Ejecuta las pruebas de SearchCore, WindowsCore, ClipboardCore, UpdatesCore y MenuBarCore (no hay XCTest)
swift scripts/make-icon.swift # Regenera Resources/AppIcon.icns desde Resources/AppIcon.svg
./scripts/build.sh            # Compila en release (arm64) y arma build/Lurch.app (ad-hoc)
./scripts/build.sh --run      # Igual que build.sh, cierra la instancia previa y la abre
```

### Argumentos de lanzamiento

Puedes probar la app compilada con `open`:

```zsh
open "build/Lurch.app" --args --show
open "build/Lurch.app" --args --show --debug --query "saf"
open "build/Lurch.app" --args --show --query "g hola"
```

- `--show`: abre el panel de búsqueda al arrancar y **no** abre los Ajustes (se ignora si la búsqueda está desactivada en Ajustes). Si `⌘Space` está ocupado, solo registra el error en el log y continúa sin mostrar la alerta modal.
- `--debug`: registra en el log los tiempos en milisegundos de cada etapa de búsqueda, el catálogo de apps, los 5 primeros resultados, cada acción de ventanas (app, acción, pantalla, marco pedido/real y milisegundos), los cambios de estado durante el arrastre y el detalle de capturas/pegados del portapapeles (sin contenido).
- `--query <texto>`: precarga el texto inicial en el panel cuando se usa junto con `--show`.
- `--settings`: abre la ventana de Ajustes al arrancar (aunque abrir la app normalmente ya la muestra).
- `--show-clipboard`: abre el panel del historial del portapapeles al arrancar y **no** abre los Ajustes (se ignora si el historial está desactivado en Ajustes).
- `--clipboard-dir <ruta>`: usa esa carpeta para el historial del portapapeles en modo de prueba (sin vigilar ni modificar el portapapeles real).
- `--update-feed <url>`: sustituye la URL de la API de GitHub por esa URL o ruta `file://` para probar actualizaciones sin red (solo para pruebas).
- `--install-update`: al arrancar revisa de inmediato (sin esperar 10 s ni las 20 h de margen) e instala la actualización si hay una disponible (solo para pruebas).
- `--test-update-toast <versión>`: muestra el aviso flotante de actualización con esa versión al arrancar, sin tocar el estado del actualizador (solo para pruebas).
- `--unregister-login-item`: elimina el registro de inicio de sesión (`SMAppService.mainApp`) y termina sin mostrar interfaz (sin cambiar la preferencia guardada).

### Logs

```zsh
/usr/bin/log stream --info --predicate 'subsystem == "io.github.dellingeer1.lurch"'
```

Usa siempre `/usr/bin/log`: en `zsh`, `log` sin ruta es un comando interno de la shell y no hace nada. Los mensajes de nivel `info` no se guardan en disco, así que `log show` no los devuelve; hay que dejar `log stream` abierto mientras lanzas o pruebas la app.

El subsystem `io.github.dellingeer1.lurch` usa las categorías `app` (ciclo de vida, barra de menús, inicio de sesión, Ajustes y `F18`), `search` (panel, catálogo y búsquedas), `windows` (atajos, arrastre y Accesibilidad), `clipboard` (historial del portapapeles), `updates` (revisión, descarga, verificación de firma, reemplazo y reinicio) y `menubar` (ocultación de íconos de la barra de menús, guía con `⌘` y detección de otros gestores).

### Estructura del proyecto

```
LICENSE
Package.swift
Sources/
  App/                          target ejecutable "Lurch": main.swift, AppDelegate.swift,
                                StatusItemController.swift, LoginItem.swift, AppSettings.swift,
                                SettingsWindowController.swift y SettingsLayoutViews.swift.
                                Ciclo de vida, instancia única, argumentos, barra de menús, Ajustes,
                                login item, tecla F18 → Apps.app. Crea las herramientas y les llama start()/stop().
  Shared/                       target "SharedKit" (AppKit/Carbon): HotKey.swift,
                                AccessibilityPermission.swift, Logging.swift (subsystem de logs),
                                FloatingPanel.swift, PanelStyle.swift y PanelSurfaceViews.swift.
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
    Clipboard/
      ClipboardCore/            target "ClipboardCore" (sin AppKit): ClipEntry, ClipHistory,
                                ClipCapturePolicy, ClipFormatter y ClipStore.
      ClipboardTool/            target "ClipboardTool" (AppKit): ClipboardTool, PasteboardMonitor,
                                ClipboardViewController, ClipRowView, ClipPreviewView y ClipboardTheme.
    Updates/
      UpdatesCore/              target "UpdatesCore" (sin AppKit): AppVersion, ReleaseInfo y UpdateCheck.
      UpdatesTool/              target "UpdatesTool" (AppKit + Security): UpdatesTool.
    MenuBar/
      MenuBarCore/              target "MenuBarCore" (sin AppKit): MenuBarGeometry, MenuBarZones,
                                CommandRevealTracker y AutoHidePolicy.
      MenuBarTool/              target "MenuBarTool" (AppKit): MenuBarTool, SeparatorItem,
                                MenuBarGuidePanel y StatusBarWindows.
  CoreChecks/                   target ejecutable "CoreChecks": main.swift, SearchChecks.swift,
                                WindowsChecks.swift, ClipboardChecks.swift, UpdatesChecks.swift
                                y MenuBarChecks.swift.
```

- **Reglas de dependencia:** `Lurch` (`App`) → `*Tool` → `*Core` y `SharedKit`. Una herramienta **nunca** importa otra herramienta. Los targets `*Core` no importan AppKit ni `SharedKit`. `CoreChecks` solo depende de los targets `*Core`.
- **IDs de atajos de Carbon:** App `1–9` (`F18 = 2`), Search `10–19` (`⌘Space = 10`), Windows `20–39` (`20–25` para los atajos `⌃⌥`), Clipboard `40–49` (`⌘⇧V = 40`) y MenuBar `50–59` (reservados; no registra atajos). `UpdatesTool` tampoco registra atajos.
- **Cómo agregar una herramienta nueva:** crea `Sources/Tools/<Nombre>/<Nombre>Core` y `<Nombre>Tool`, declara sus targets en [Package.swift](Package.swift), documenta su diseño en `docs/<NOMBRE>.md`, añade sus comprobaciones en `Sources/CoreChecks/<Nombre>Checks.swift` (invocándolas desde [Sources/CoreChecks/main.swift](Sources/CoreChecks/main.swift)) y créala/arráncala en [Sources/App/AppDelegate.swift](Sources/App/AppDelegate.swift) con `start()` y `stop()`.
- **Otros archivos:** [Resources/Info.plist](Resources/Info.plist) (`io.github.dellingeer1.lurch`, `LSUIElement = true`, versión `1.2.9`), `Resources/AppIcon.svg` (edítalo y corre `swift scripts/make-icon.swift` para regenerar `Resources/AppIcon.icns`), `Resources/MenuBarIcon.svg` (ícono de la barra de menús), `scripts/` (`make-icon.swift`, `build.sh`, `install.sh`, `uninstall.sh`, `release.sh`), `docs/releases/` (notas por versión) y `LICENSE`.

La especificación general, de búsqueda y de actualizaciones está en [docs/SPEC.md](docs/SPEC.md), la de ventanas en [docs/WINDOWS.md](docs/WINDOWS.md), la del portapapeles en [docs/CLIPBOARD.md](docs/CLIPBOARD.md), la de íconos de la barra de menús en [docs/MENUBAR.md](docs/MENUBAR.md) y las reglas de trabajo en [AGENTS.md](AGENTS.md).

### Publicar una versión

Reservado para quien mantiene el repositorio: usa [scripts/release.sh](scripts/release.sh) sin argumentos (toma la versión de [Resources/Info.plist](Resources/Info.plist)):

```zsh
./scripts/release.sh
```

1. **Comprobaciones previas:** verifica que `CFBundleShortVersionString` y `CFBundleVersion` existan y coincidan, que el árbol de git esté limpio, estar en la rama `main` igualada con `origin/main` tras `git fetch origin`, que la etiqueta `v<versión>` no exista ni en local ni en `origin`, que exista `docs/releases/<versión>.md` y que `gh auth status` esté autenticado.
2. **Compilación y firma:** ejecuta `./scripts/build.sh`, firma con `SIGN_IDENTITY` (por defecto `Dellingeer`, sin fallback a ad-hoc) y valida con `codesign --verify --strict`.
3. **Empaquetado:** borra los zips de versiones anteriores de `build/release/` (`Lurch-*.zip`), genera `build/release/Lurch-<versión>.zip` con `ditto -c -k --sequesterRsrc --keepParent` e imprime su SHA-256.
4. **Publicación:** crea la release en GitHub (`gh release create`) en `RELEASE_REPO` (por defecto `Dellingeer1/lurch`) adjuntando el `.zip` y usando `docs/releases/<versión>.md` como notas, y ejecuta `git fetch --tags`.

## Solución de problemas

### ⌘Space, ⌘⇧V, fn+F4 o ⌃⌥ no hacen nada (la app no está abierta o la herramienta está apagada)

`⌘Q` con un panel o Ajustes abiertos **no** cierra la app: solo oculta o cierra esa ventana. Si cerraste la app desde **Salir de Lurch** en la barra de menús (o con `osascript -e 'quit app id "io.github.dellingeer1.lurch"'`), nadie escucha los atajos. Vuelve a abrirla desde Aplicaciones (o con `open ~/Applications/Lurch.app`): se abrirán los **Ajustes** y aparecerá el ícono en la barra de menús (si no lo ocultaste). Comprueba también en Ajustes que la herramienta correspondiente esté activada. Si tienes activado **Abrir al iniciar sesión**, al encender el Mac arranca en silencio sin abrir ninguna ventana.

### Los atajos ⌃⌥ no mueven la ventana (o ⌘⇧V no pega directo)

Las herramientas de ventanas y pegado directo omiten la acción si falta el permiso correspondiente o no aplica al contexto actual:

- **Falta el permiso de Accesibilidad:** actívalo para `Lurch` en **Configuración del Sistema → Privacidad y seguridad → Accesibilidad**. Si recompilaste desde el código con firma ad-hoc, quita y vuelve a activar el permiso (o usa un certificado estable como `Dellingeer`).
- **La ventana está en pantalla completa nativa:** las ventanas con `AXFullScreen` activo no se mueven ni redimensionan; sal primero de la pantalla completa.
- **La app activa es Lurch** (o no hay una ventana estándar enfocada): los atajos de ventanas actúan sobre la ventana enfocada de la app en primer plano y omiten el propio panel, ventanas flotantes o diálogos del sistema.

### El arrastre a los bordes no acomoda la ventana

Para diagnosticar qué ocurre durante el arrastre:

1. Cierra la app en ejecución y ábrela con `--debug`:

   ```zsh
   osascript -e 'quit app id "io.github.dellingeer1.lurch"'
   open ~/Applications/Lurch.app --args --debug
   ```

2. En otra terminal, observa los mensajes de la categoría `windows`:

   ```zsh
   /usr/bin/log stream --info --predicate 'subsystem == "io.github.dellingeer1.lurch" AND category == "windows"'
   ```

3. Arrastra una ventana hasta un borde o esquina y revisa las líneas que aparecen:
   - **`Arrastre: ventana encontrada`**: el servidor de ventanas (`CGWindowListCopyWindowInfo`) identificó la ventana bajo el clic inicial.
   - **`Arrastre: movimiento confirmado`**: la ventana se desplazó (> 2 pt) sin cambiar de tamaño, confirmando un movimiento real y no un clic ni un redimensionado.
   - **`Arrastre: resolución AX por posición`** o **`Arrastre: resolución AX por lista`**: al confirmar el movimiento se resolvió una sola vez la ventana vía Accesibilidad (primero bajo el cursor; si no coincide, entre la lista de ventanas de esa app).
   - **`Arrastre: entra en zona`**: el cursor entró en una zona de borde o esquina válidos y debería mostrarse la vista previa.
   - **`Arrastre finalizado: dragged=N, estado=…, acción=…`**: resumen al soltar el mouse con los eventos `.leftMouseDragged` recibidos, el estado final y la acción aplicada. Si `dragged=0` en un arrastre real, significa que no están llegando eventos de arrastre.

4. Al terminar, cierra la instancia de depuración y vuelve a abrir la app normal (sin `--debug`):

   ```zsh
   osascript -e 'quit app id "io.github.dellingeer1.lurch"'
   open ~/Applications/Lurch.app
   ```

### ⌘Space no hace nada (o aparece una alerta al abrir)

Otra aplicación tiene tomado `⌘Space` (normalmente Alfred o el atajo de Spotlight del sistema). Lurch muestra una alerta al arrancar, pero sigue abierto y las demás herramientas funcionan igual. Quita el atajo en Alfred (**Preferencias → General → Alfred Hotkey**) o en **Configuración del Sistema → Teclado → Atajos de teclado → Spotlight**, y vuelve a abrir la app.

### Aviso de macOS "se impidió que Lurch modificara apps"

Al abrir una app con el método estándar de LaunchServices, macOS intenta escribir la fecha de último uso dentro del paquete `.app`, lo que dispara la protección **Gestión de apps**. Lurch ya lo mitiga abriendo los `.app` con `openApplication` y `addsToRecentItems = false`.

Si el aviso aparece alguna vez (o al reemplazar la app durante una actualización automática), habilita el permiso en **Configuración del Sistema → Privacidad y seguridad → Gestión de apps**. Si instalas versiones oficiales o usas un certificado estable (`SIGN_IDENTITY`) al compilar, no tendrás que volver a concederlo tras actualizar.

### El nombre de una app no aparece en tu idioma

El bundle incluye `CFBundleAllowMixedLocalizations = true` en [Resources/Info.plist](Resources/Info.plist) para que el sistema resuelva los nombres localizados según tu idioma (por ejemplo, *Configuración del Sistema*). Además, el ranking compara siempre contra el nombre localizado y contra el nombre en disco (por ejemplo, `System Settings.app`), así que puedes buscarlo en cualquiera de los dos idiomas.

### Un archivo no aparece en los resultados

La búsqueda de archivos depende por completo del índice de Spotlight (`MDQuery`). Si una carpeta está excluida en **Configuración del Sistema → Spotlight → Privacidad de búsqueda** o aún no terminó de indexarse, Lurch tampoco la verá. Recuerda además que los archivos recién aparecen a partir del tercer carácter escrito (antes solo se muestran apps y rutas ya elegidas).

### Mantener ⌘ sobre la barra no muestra la guía

- **Falta el permiso de Accesibilidad:** la guía usa un monitor global de teclas modificadoras que macOS solo entrega con ese permiso. Activa `Lurch` en **Configuración del Sistema → Privacidad y seguridad → Accesibilidad**.
- **`⌘` tiene que estar solo:** sin `⇧`, `⌥` ni `⌃` (por eso atajos como `⌘⇧V` no despliegan nada).
- **El mouse tiene que estar sobre la barra de menús:** mantén `⌘` solo con el cursor dentro de la franja de la barra de menús.
- **Permiso concedido con la función ya encendida:** si activaste el permiso de Accesibilidad mientras **Ocultar íconos de la barra de menús** ya estaba encendido, apágalo y vuelve a encenderlo en Ajustes.

### No se ocultan los íconos

- **Los íconos quedaron a la derecha de la flecha:** solo se ocultan los íconos que están a la izquierda de la flecha (la primera vez aparece a la izquierda de todo). Mantén `⌘` con el mouse sobre la barra y arrastra hacia la izquierda de la flecha los íconos que quieras ocultar.
- **Hay otro gestor de íconos abierto:** si tienes **Hidden Bar**, **Ice** o **Bartender** abierto, los dos gestores se estorban. Ciérralo (los Ajustes también muestran un aviso cuando detectan alguno abierto).
- **La función está apagada:** comprueba en **Ajustes → Barra de menús** que **Ocultar íconos de la barra de menús** esté encendido.

## Licencia

Este proyecto se distribuye bajo la licencia MIT. Consulta [LICENSE](LICENSE) para más detalles.
