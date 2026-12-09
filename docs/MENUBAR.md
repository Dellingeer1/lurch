# Íconos de la barra de menús — especificación

Reemplaza a **Hidden Bar**: oculta los íconos de la barra de menús que el usuario no necesita ver siempre y los muestra con un clic en una **flecha** propia, como Hidden Bar. Lo que Hidden Bar hacía mal es que nadie sabía cómo elegir qué se oculta. Aquí, al mantener ⌘ con el mouse sobre la barra, se marcan las dos zonas y el usuario arrastra cada ícono al lado que quiera. Vive en `Sources/Tools/MenuBar/` (arquitectura en `docs/SPEC.md`, sección 14). Prioridades, en orden: que nunca deje al usuario sin poder ver sus íconos, que no gaste nada mientras no se usa y que el código sea simple.

> **Versión 1.2.2 (pedido del usuario):** en la 1.2.0 el botón era el mayordomo y el límite entre zonas, una línea aparte. Al usuario no le gustó tener que usar el mayordomo y quería poder ocultarlo. Desde la 1.2.2 hay **un solo ítem, la flecha**, que es a la vez el botón y el límite; el mayordomo vuelve a abrir siempre su menú y se puede ocultar como cualquier ícono.

> **Versión 1.2.6 (corrección, encontrada por el usuario):** la flecha dibujada dentro del ítem estirado nunca se vio: macOS 26 no dibuja los ítems más anchos que la pantalla (en `CGWindowListCopyWindowInfo` con `.optionOnScreenOnly` ese ítem no aparece) y solo se veía con ⌘, cuando el ítem se achicaba. Desde la 1.2.6 son **dos ítems**, como Hidden Bar e Ice: la **flecha** (`menubar.arrow`, `variableLength`, la imagen del botón la dibuja la barra como cualquier ícono, sin subvistas) y un **espaciador** invisible pegado a su izquierda (`menubar.separator`, el nombre de antes, así conserva el lugar del usuario) que mide 0 pt desplegado y `collapsedLength` plegado. La flecha nueva se crea con la posición guardada del espaciador menos 1, para quedar justo a su derecha. La flecha cambia entre `chevron.compact.left` y `chevron.compact.right` sin girar. Con ⌘ la flecha se pinta de color de acento; no se muestra ninguna línea (el usuario no la quiere). Si la flecha queda a la izquierda del espaciador, no se pliega. Apagar la función quita los dos ítems con `removeStatusItem` después de respaldar las posiciones (`menuBar.arrowPosition` y `menuBar.toggleArrowPosition`), que se reponen al volver a crearlos. Las secciones 3 y 3.1 describen el diseño anterior.

## 1. Decisiones fijas

| Tema | Decisión |
|---|---|
| Ocultar | Un `NSStatusItem` propio, la **flecha**. Plegada mide un poco más que la pantalla más ancha (sección 3) y empuja fuera de la pantalla todo lo que está a su izquierda, con la flecha dibujada en su borde derecho, así que siempre se ve. Desplegada mide 24 pt (solo la flecha). Es la técnica de Hidden Bar e Ice: solo API pública y sin permisos |
| Elegir qué se oculta | El ⌘ + arrastrar nativo de macOS. **Lurch nunca mueve íconos de otras apps ni simula eventos**: solo cambia el ancho de su propia flecha |
| Botón | La **flecha** (sección 3): un clic sobre ella muestra u oculta. Apunta a la izquierda con los íconos ocultos y a la derecha con los íconos a la vista, y gira al cambiar. El mayordomo no cambia: cualquier clic abre su menú (sección 16.1 de `docs/SPEC.md`) |
| Guía | Con ⌘ mantenido y el mouse sobre la barra, se despliega todo y aparece una guía debajo de la barra con las zonas "Ocultos" y "Siempre visibles" (sección 5). Usa un monitor global de teclas modificadoras, que macOS solo entrega con el permiso de **Accesibilidad** (ya lo tiene Lurch). Sin permiso, el clic en la flecha funciona igual |
| Saber de quién es cada ícono | **No se intenta.** En macOS 26 `CGWindowListCopyWindowInfo` atribuye todos los ítems de la barra a "Centro de control" (comprobado en la Mac del usuario, macOS 26.7.3). Lurch solo usa sus **posiciones y anchos**, que no piden el permiso de Grabación de pantalla |
| Por defecto | **Apagada** (`menuBar.enabled` = `false`): una actualización no agrega una flecha a la barra de nadie que no lo pida |
| Independiente del mayordomo | No necesita el ícono de Lurch: funciona con "Mostrar en la barra de menús" apagado, y el mayordomo se puede dejar en la zona oculta como cualquier otro ícono |
| Atajos | Ninguno. Se reservan los ids de Carbon 50–59 |
| Logs | Categoría `menubar` |
| Animación | Solo gira la flecha (sección 3.1). Los íconos aparecen y desaparecen de golpe: animar su deslizamiento obligaría a macOS a reacomodar toda la barra muchas veces por segundo |
| Fuera de alcance | Mover íconos desde una ventana de Lurch, un panel con los íconos ocultos al estilo de Windows o Ice Bar, una tercera zona "Siempre ocultos", mostrar al pasar el mouse y atajos de teclado |

## 2. Cómo se usa

1. El usuario enciende **"Ocultar íconos de la barra de menús"** en Ajustes (sección 9). Aparece la flecha; la primera vez, macOS la pone a la izquierda de todos los íconos, así que no se oculta nada.
2. Mantiene **⌘** con el mouse sobre la barra: se ve todo, la flecha se pinta del color de acento y debajo aparecen "Ocultos" a la izquierda y "Siempre visibles" a la derecha.
3. Sin soltar ⌘, arrastra los íconos que no quiere ver a la izquierda de la flecha (y los que quiere ver siempre, a la derecha), incluido el mayordomo si quiere. Suelta ⌘: lo de la izquierda desaparece.
4. Desde entonces, **clic en la flecha** muestra los ocultos y otro clic los vuelve a ocultar. Si no los oculta él, se ocultan solos a los 10 s (ajustable).

macOS guarda la posición de cada ícono, también la de la flecha: el orden sobrevive a reinicios.

## 3. La flecha

- Es un solo `NSStatusItem`. Lo crea `MenuBarTool` en su primer `start()`: un ítem nuevo aparece a la izquierda de los que ya existen.
- `NSStatusBar.system.statusItem(withLength: 24)` y, enseguida, `autosaveName = "menubar.separator"` (el mismo nombre de la 1.2.0, para que la flecha aparezca donde el usuario dejó la línea; macOS guarda la posición en `NSStatusItem Preferred Position menubar.separator`).
- `behavior` vacío (el usuario no puede sacarla de la barra arrastrándola).
- **Dibujo:** el botón no lleva `image` ni título. La flecha es una subvista `NSImageView` de 24 × 22 pt **pegada al borde derecho** del botón (`autoresizingMask = [.minXMargin, .height]`), así queda a la vista con cualquier largo del ítem. Imagen: el símbolo `chevron.compact.left` (una flecha más abierta y plana que el carácter "<"), `NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)` (en la 1.2.4 era de 14 pt y `.medium`; el usuario la pidió un poco más grande y ancha), `isTemplate = true`, centrada en la subvista.
- **Color sólido** (corrección de la 1.2.5, encontrada por el usuario): la barra tiene apariencia vibrante (`NSAppearanceNameVibrantDark`, medido) y una `NSImageView` dentro del botón se mezclaba con el fondo: quedaba translúcida y casi invisible sobre un fondo de pantalla claro; solo se veía con ⌘, pintada de color de acento. Por eso la subvista no permite vibrancia (`allowsVibrancy` = `false`) y se pinta con `contentTintColor` **blanco** si su apariencia efectiva es oscura (`darkAqua` o `vibrantDark`) o **negro** si es clara, recalculado en `viewDidChangeEffectiveAppearance()`. Durante la guía con ⌘ se pinta de `controlAccentColor`.
- **Plegada:** `length = MenuBarGeometry.collapsedLength(screenWidths:)` (sección 8.1) con los anchos de `NSScreen.screens`, flecha apuntando a la **izquierda** (rotación 0°).
  - **Por qué no 10 000** (corrección de la 1.2.3, encontrada por el usuario): macOS 26 recorta la ventana del ítem a unos 5 016 pt (medido en la Mac del usuario). El botón seguía midiendo 10 000 pt y la flecha, pegada a su borde derecho, quedaba en la parte recortada: no se veía y sus clics no llegaban. Para ocultar basta con que el ítem llegue hasta más allá del borde izquierdo de la pantalla, así que se usa el ancho de la pantalla más ancha más 200 pt, con un tope de 5 000 pt. `toolTip` de la subvista: "Mostrar íconos ocultos".
- **Desplegada:** `length = 24`, flecha apuntando a la **derecha** (rotación 180°). `toolTip`: "Ocultar íconos".
- Etiqueta de accesibilidad del botón: "Mostrar u ocultar íconos de la barra de menús".
- **Clic:** el botón tiene `target`/`action` y `sendAction(on: [.leftMouseUp])`. Plegada, el botón mide 10 000 pt y cubre el espacio vacío de la barra a la izquierda de los íconos visibles, así que la acción **solo** alterna si el clic cayó sobre la flecha: el punto de `NSApp.currentEvent` (`locationInWindow` pasado a coordenadas del botón) está dentro del marco de la subvista. Cualquier otro clic se ignora. Sin resaltado al apretar en ninguna parte del botón: `(button.cell as? NSButtonCell)?.highlightsBy = []`.
- **Nunca `isVisible = false`** (corrección de la 1.2.4, encontrada por el usuario): en macOS 26, ocultar el ítem así borra su posición guardada aunque se vuelva a escribir enseguida. Al actualizar de la 1.2.2 a la 1.2.3 la flecha reapareció a la izquierda de todo y los íconos ocultos quedaron a la vista. Por eso:
  - **`show()` sí pone `isVisible = true`** si el ítem no está visible (corrección de la 1.2.5): las versiones 1.2.0 a 1.2.3 dejaban anotado `NSStatusItem VisibleCC menubar.separator` = 0 al cerrarse, y la 1.2.4, que nunca tocaba `isVisible`, heredaba el ítem oculto y la flecha no aparecía. Poner `true` no borra nada; lo que borra la posición es `false`.
  - **`stop()`** (apagar la función en Ajustes) deja el ítem con `length = 0` y la flecha escondida (`arrowView.isHidden = true`), sin `isVisible = false`. `start()` vuelve a mostrar la flecha y pliega.
  - **Al cerrar Lurch** no se llama a `stop()` de esta herramienta (en `applicationWillTerminate` se llama a `menuBarTool.prepareForTermination()`, que solo quita monitores y esperas). El ítem desaparece con el proceso, como el mayordomo, cuya posición sí se conserva.
- **Respaldo de la posición:** Lurch guarda una copia del valor de `NSStatusItem Preferred Position menubar.separator` en su propia clave `menuBar.arrowPosition` (`Double`), cada vez que pliega, despliega o termina una guía con ⌘. Si el valor del sistema existe, copia ese; **si no existe** (en macOS 26 no se escribe para la flecha mientras el usuario no la arrastre a ella misma), lo calcula con la misma fórmula que macOS usa para el mayordomo (comprobado: 1470 − 1076 = 394): `screen.frame.maxX - marco.minX`, con el marco de la ventana del ítem **desplegado** (24 pt) y la pantalla de esa ventana. Plegada no se calcula (su marco no sirve); solo se copia el valor del sistema si existe. En `start()`, **antes** de crear el ítem, si la clave del sistema no existe y el respaldo sí, escribe el respaldo en la clave del sistema. Así, aunque macOS pierda la posición, la flecha vuelve a donde el usuario la dejó.
- Si Lurch se cierra o se cae, la flecha desaparece con el proceso y todos los íconos vuelven a verse.

### 3.1 Animación
- Al plegar o desplegar, la flecha **gira 180°** en **0,2 s** con curva `easeInEaseOut`: la subvista tiene capa (`wantsLayer = true`) y se anima `frameCenterRotation` con `NSAnimationContext.runAnimationGroup` y `animator()`. El largo del ítem cambia al instante, sin animación.
- Si el usuario tiene activado **"Reducir movimiento"** (`NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`), la flecha cambia de dirección sin girar.
- Costo: una animación de Core Animation sobre una vista de 20 × 22 pt, solo al hacer clic. En reposo no hay nada.

## 4. Mostrar y ocultar

- Estados: **plegado** (oculta) y **desplegado** (muestra). `MenuBarTool.toggle()` alterna entre los dos.
- **Desplegar:** la flecha pasa a 24 pt, gira a la derecha y, si `autoHideSeconds` no es 0, se programa la ocultación automática (sección 6).
- **Plegar:** se cancela la ocultación programada, la flecha pasa a 10 000 pt y gira a la izquierda. Plegar nunca puede esconder la flecha (está en el borde derecho del propio ítem que oculta), así que no hace falta ninguna comprobación previa.
- **Al arrancar** (`start()`), la herramienta queda **plegada** de entrada, sin animación.
- Cada cambio de estado se registra en el log ("Íconos ocultos", "Íconos a la vista").

## 5. Guía con ⌘

### 5.1 Cuándo aparece
- **⌘ solo**: las teclas modificadoras activas son exactamente ⌘ (se ignoran Bloq Mayús y fn). ⌘ con ⇧, ⌥ o ⌃ no cuenta: así ⌘⇧V y los demás atajos no despliegan nada.
- **Mouse sobre la barra**: el cursor (`NSEvent.mouseLocation`) está dentro de la franja de la barra de menús de la pantalla en la que está (sección 8.1).
- Las dos cosas a la vez, en cualquier orden:
  - Monitor de `.flagsChanged`, global (`NSEvent.addGlobalMonitorForEvents`) y local (para cuando Lurch es la app activa, por ejemplo con los Ajustes abiertos). Se instala en `start()` y se quita en `stop()`.
  - Mientras ⌘ solo está apretado y la guía no se muestra, un monitor **temporal** de `.mouseMoved` y `.leftMouseDragged` (global y local) detecta cuando el cursor entra en la barra. Se quita al soltar ⌘ o al mostrar la guía. Fuera de ese momento no hay ningún monitor de movimiento.
- Así, pulsar ⌘Space o cualquier atajo con ⌘ con el mouse fuera de la barra no hace nada.

### 5.2 Qué hace
- **Al empezar:** recuerda si estaba plegado, despliega, cancela la ocultación programada, pinta la flecha con `contentTintColor = .controlAccentColor` (en la subvista) y, **150 ms** después (para que macOS acomode la barra), muestra el panel guía (5.3). Mientras dura, un monitor temporal de `.leftMouseUp` (global y local) vuelve a medir y redibujar el panel 150 ms después de cada vez que se suelta el botón (el usuario acaba de mover un ícono).
- **Mientras ⌘ siga apretado**, la guía sigue aunque el cursor salga de la barra (al arrastrar es normal salirse un poco).
- **Al soltar ⌘:** si el botón izquierdo del mouse sigue apretado (`NSEvent.pressedMouseButtons & 1 != 0`), espera al `.leftMouseUp`; si no, termina enseguida. **Terminar:** oculta el panel, quita el color de la flecha (`contentTintColor = nil`) y los monitores temporales y, si **estaba plegado** antes de empezar, pliega. Si ya estaba desplegado, queda desplegado y se vuelve a programar la ocultación automática.
- `stop()` termina la guía si está activa (sin plegar).
- La lógica de estas decisiones es pura y está probada: `CommandRevealTracker` (sección 8.3).

### 5.3 El panel guía
- `NSPanel` sin borde, `nonactivatingPanel`, `ignoresMouseEvents = true`, fondo transparente, sin sombra, nivel `.statusBar` y `collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]`. Se crea una vez y se reutiliza.
- **Dónde:** pegado debajo de la barra de la pantalla del cursor, 30 pt de alto. En horizontal, va desde el borde izquierdo de la zona oculta (o 120 pt a la izquierda de la flecha si no hay ocultos) hasta el borde derecho de la pantalla.
- **Qué dibuja** (con las zonas de la sección 8.2):
  - Arriba de todo, una **franja de 3 pt** con puntas redondeadas: la parte de la zona oculta en `systemGray` y la de la zona visible en `controlAccentColor`.
  - Debajo, dos **etiquetas** tipo píldora (`NSVisualEffectView` con material `.hudWindow`, radio 6 pt, texto de 11 pt medium `labelColor`, relleno de 4 × 8 pt):
    - **"Ocultos"**, centrada bajo la zona oculta. Si no hay ocultos, dice **"← Arrastra aquí para ocultar"** y termina 4 pt a la izquierda de la flecha.
    - **"Siempre visibles"**, centrada bajo la zona visible.
  - Si hay íconos detrás del notch (`behindNotchCount > 0`), la etiqueta de ocultos suma " · N no caben por el notch" (singular: "1 no cabe por el notch"), con ese tramo en `systemOrange`.
- Sin animaciones: aparece y desaparece de golpe.

## 6. Volver a ocultar solo

- Ajuste **"Volver a ocultarlos"** (`menuBar.autoHideSeconds`): 5, **10** (por defecto), 30 o 60 segundos, o 0 = nunca. Cualquier otro valor cuenta como 10 (`AutoHidePolicy.normalizedSeconds`).
- Al desplegar con el clic (y al terminar una guía que empezó desplegada), se programa **una sola espera** con una `Task` y `Task.sleep`, que se cancela al plegar, al empezar una guía o en `stop()`. Nada de `DispatchWorkItem` creado en una clase `@MainActor`.
- Cuando vence, `AutoHidePolicy.decide` (sección 8.4) elige entre plegar o **posponer 2 s**. Pospone si:
  - el cursor está sobre la barra;
  - hay una guía activa;
  - el botón izquierdo del mouse está apretado;
  - **hay un menú abierto**: alguna ventana en pantalla con el nivel de menú emergente (`CGWindowLevelForKey(.popUpMenuWindow)`). Así no se esconde el ícono cuyo menú el usuario está usando. Es una sola consulta de la lista de ventanas, solo cuando vence la espera.

## 7. (Eliminada en la 1.2.2)

En la 1.2.0 el botón era el mayordomo y había que impedir que quedara en la zona oculta. Con la flecha como botón y límite a la vez, ese caso no existe: se quitaron `canCollapse`, el aviso "Mueve el ícono de Lurch…" y el reintento del plegado inicial.

## 8. Lógica pura (`MenuBarCore`, probada en `CoreChecks`)

Sin AppKit ni `SharedKit`: solo `Foundation`/`CoreGraphics` (`CGRect`, `CGPoint`, `CGFloat`). Todas las coordenadas de entrada y salida son las de AppKit (origen abajo a la izquierda de la pantalla principal, y creciente hacia arriba).

### 8.1 `MenuBarGeometry`
- `menuBarStrip(screenFrame:visibleFrame:safeAreaTop:statusBarThickness:) -> CGRect`: la franja de la barra de esa pantalla. Alto = el mayor entre `screenFrame.maxY - visibleFrame.maxY`, `safeAreaTop` y `statusBarThickness` (si la barra se oculta sola, la primera resta da 0). Ocupa todo el ancho de la pantalla y termina en `screenFrame.maxY`.
- `collapsedLength(screenWidths: [CGFloat]) -> CGFloat`: el largo de la flecha plegada. `min(5000, mayor ancho + 200)`; sin pantallas, como si hubiera una de 1 470 pt (1 670).
- `contains(_ rect: CGRect, _ point: CGPoint) -> Bool`: como `CGRect.contains`, pero con **todos** los bordes incluidos (el cursor contra el borde superior de la pantalla tiene `y == maxY`).
- `appKitRect(fromWindowServerBounds:primaryScreenHeight:) -> CGRect`: pasa los límites de `CGWindowListCopyWindowInfo` (origen arriba a la izquierda) a AppKit: `y = primaryScreenHeight - bounds.minY - bounds.height`; `x`, ancho y alto no cambian.
- `notchRange(screenFrame:topLeftArea:topRightArea:) -> ClosedRange<CGFloat>?`: el tramo horizontal tapado por el notch, de `topLeftArea.maxX` a `topRightArea.minX`, o `nil` si falta alguna de las dos áreas o el tramo no es positivo. Si las áreas no están dentro de `screenFrame` (vienen relativas a la pantalla), primero se les suma `screenFrame.origin`.

### 8.2 `MenuBarZones`
- `MenuBarZones.classify(itemFrames: [CGRect], separator: CGRect, notch: ClosedRange<CGFloat>?) -> MenuBarZones`. `itemFrames` son los demás ítems de la barra de esa pantalla, sin la flecha. `separator` es el marco de la flecha desplegada.
  - Un ítem es **oculto** si su `midX < separator.midX`, y **visible** si no.
  - Está **detrás del notch** si hay notch y su `midX <= notch.upperBound` (no se ve, esté en la zona que esté). Se cuenta también en su zona.
  - `hiddenSpan: ClosedRange<CGFloat>?`: del menor `minX` de los ocultos a `separator.minX`; `nil` si no hay ocultos.
  - `visibleSpan: ClosedRange<CGFloat>`: de `separator.maxX` al mayor `maxX` de los visibles (o `separator.maxX` si no hay).
  - `hiddenCount`, `visibleCount` y `behindNotchCount`.
- Es `Equatable`.

### 8.3 `CommandRevealTracker`
Estructura con `isRevealing: Bool` (solo lectura) y una espera pendiente interna.
- `update(commandOnly: Bool, cursorInMenuBar: Bool, leftButtonDown: Bool) -> Action`, que se llama con cada `.flagsChanged` y cada movimiento del monitor temporal:
  - sin guía, con `commandOnly` y `cursorInMenuBar` → `.reveal` (empieza la guía);
  - con guía y `commandOnly` → `.none` (aunque el cursor salga de la barra);
  - con guía, sin `commandOnly` y sin botón apretado → `.conceal` (termina);
  - con guía, sin `commandOnly` y con el botón apretado → `.waitForMouseUp` (queda pendiente);
  - cualquier otro caso → `.none`.
- `mouseUp(commandOnly: Bool) -> Action`: si hay una espera pendiente y no hay `commandOnly` → `.conceal`; si hay espera pendiente y vuelve a haber ⌘ solo → `.none` y la espera se borra (la guía sigue); sin espera pendiente → `.none`.
- `reset()`: sin guía ni espera.
- `Action` es `Equatable`: `.none`, `.reveal`, `.conceal` y `.waitForMouseUp`.

### 8.4 `AutoHidePolicy`
- `validSeconds = [5, 10, 30, 60, 0]`, `defaultSeconds = 10` y `postponeSeconds = 2`.
- `normalizedSeconds(_:) -> Int`: el valor si está en `validSeconds`; si no, 10.
- `decide(cursorInMenuBar:revealing:leftButtonDown:menuOpen:) -> Decision`: `.postpone` si alguna es `true`; si no, `.collapse`.

## 9. Ajustes

Sección nueva **"Barra de menús"**, entre Ventanas y Portapapeles (diseño de la sección 15.3 de `docs/SPEC.md`):

1. **"Ocultar íconos de la barra de menús"**: `NSSwitch`. Descripción: "Haz clic en la flecha para mostrarlos u ocultarlos. Para elegir cuáles, mantén ⌘ con el mouse sobre la barra y arrastra cada ícono a un lado u otro de la flecha." Desde la 1.2.2 no depende del ícono de Lurch: nunca queda desactivado por eso (se quitó el texto "Necesita el ícono de Lurch…").
   - Si hay otro gestor de íconos abierto (sección 10), se agrega una línea: "Cierra Hidden Bar: dos gestores de íconos a la vez se estorban." (con el nombre que corresponda).
2. **"Volver a ocultarlos"**: `NSPopUpButton` con "A los 5 segundos", "A los 10 segundos" (por defecto), "A los 30 segundos", "Al minuto" y "Nunca". Desactivado (gris) mientras el interruptor 1 esté apagado. Se aplica al instante (`menuBarTool.autoHideSeconds`).
3. **"Quitar los íconos que nunca usas"**: descripción "macOS puede sacarlos de la barra del todo, sin cerrar la app." A la derecha, un botón **"Abrir Barra de menús…"** que abre `x-apple.systempreferences:com.apple.ControlCenter-Settings.extension` (el panel "Barra de menús" de Configuración del Sistema en macOS 26).

- La descripción del permiso de Accesibilidad (General) pasa a: "Lo usan Ventanas, el pegado directo del portapapeles y la guía con ⌘ de la barra de menús."
- Valores guardados (`Sources/App/AppSettings.swift`):

  | Clave | Tipo | Por defecto |
  |---|---|---|
  | `menuBar.enabled` | `Bool` | `false` |
  | `menuBar.autoHideSeconds` | `Int` | 10. Vale uno de 0, 5, 10, 30 y 60; cualquier otro cuenta como 10 |

- La descripción de la fila 1 se recalcula al abrir los Ajustes y en `windowDidBecomeKey` (puede haberse abierto o cerrado otro gestor).

## 10. Otros gestores de íconos

- Dos gestores a la vez se estorban. `MenuBarTool.runningConflictingManagerName() -> String?` devuelve el nombre del primero que esté abierto entre: Hidden Bar (`com.dwarvesv.minimalbar`), Ice (`com.jordanbaird.Ice`) y Bartender (`com.surteesstudios.Bartender`), según `NSRunningApplication.runningApplications(withBundleIdentifier:)`.
- `start()` lo registra en el log si hay alguno ("Hidden Bar está abierto: los dos gestores se estorban"). Los Ajustes lo muestran (sección 9). **Lurch no los cierra.**

## 11. Herramienta y conexión con la app

### 11.1 `MenuBarTool` (`@MainActor`, `public`)
- `init(debugMode: Bool = false)`.
- `var autoHideSeconds: Int` (se normaliza con `AutoHidePolicy`; cambiarlo reprograma la espera si hay una en curso).
- `private(set) var isExpanded: Bool`.
- `start()`, `stop()` (idempotentes, en cualquier orden: sección 16.4 de `docs/SPEC.md`), `toggle()` (no hace nada si está detenida) y `static func runningConflictingManagerName() -> String?`.
- `start()`: crea o muestra la flecha, instala el monitor de `.flagsChanged`, registra en el log si falta el permiso de Accesibilidad ("Sin permiso de Accesibilidad: la guía con ⌘ no funciona") **sin pedirlo** (eso lo hace Ventanas), avisa de otros gestores y pliega (sección 4).
- `stop()`: cancela esperas, termina la guía, quita todos los monitores, oculta el panel y deja la flecha con `isVisible = false`, así que todo queda a la vista.

### 11.2 Ítems de la barra (lista de ventanas)
- Para la guía y la comprobación del notch, `MenuBarTool` lee `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)` y se queda con las ventanas de nivel `CGWindowLevelForKey(.statusWindow)` cuyo marco (ya pasado a AppKit con `appKitRect`) corta la franja de la barra de la pantalla del cursor, de alto menor o igual al de la franja + 2 pt y de ancho **menor de 1000 pt** (descarta separadores estirados, también el de Hidden Bar). Se excluye la flecha propia comparando `kCGWindowNumber` con `button.window.windowNumber` y, además, cualquier ventana cuyo marco coincida con el de la flecha (±1 pt en cada borde), porque en macOS 26 las ventanas de la barra pertenecen a Centro de control y el número podría no coincidir.
- No lee nombres de ventanas ni imágenes: no pide Grabación de pantalla.
- Se consulta solo al mostrar la guía, después de cada `.leftMouseUp` durante la guía y al vencer la ocultación automática (para los menús abiertos). Nunca en reposo.

### 11.3 `AppDelegate`
- Crea `MenuBarTool(debugMode:)` como las demás.
- La herramienta corre si y solo si `menuBar.enabled` está encendido, **sin importar** `general.showMenuBarIcon`. Al arrancar: si corresponde, `menuBarTool.start()`; si no, lo registra ("Ocultar íconos desactivado en Ajustes").
- Al cambiar el interruptor en Ajustes, arranca o detiene la herramienta. Cambiar "Mostrar en la barra de menús" ya no la toca.
- `SettingsWindowController` recibe `onMenuBarEnabledChange`, `onMenuBarAutoHideChange` y una consulta `conflictingMenuBarManagerName: () -> String?`, como el resto de los callbacks.
- **Se deshace lo de la 1.2.0 en `StatusItemController`:** se quitan `togglesHiddenIcons`, `onToggleHiddenIcons`, `buttonFrameOnScreen`, `handleStatusButtonClick`, `menuDidClose` y el tooltip largo. El mayordomo vuelve a ser exactamente el de la sección 16.1 de `docs/SPEC.md` (`statusItem.menu = menu`, `toolTip` "Lurch"). Se conserva `onOpenUpdates` (es de la 1.2.1).

## 12. Rendimiento

- En reposo: 0 % de CPU, sin timers ni sondeos. El único monitor permanente es el de `.flagsChanged`: en cada cambio de modificadoras solo compara las teclas y, si hay ⌘ solo, la posición del cursor.
- El monitor de movimiento existe solo mientras ⌘ está apretado; el de soltar el botón, solo durante la guía.
- La única espera es la de ocultar solo, y solo mientras los íconos están a la vista.
- De ⌘ sobre la barra a la guía en pantalla: 150 ms (la espera para que macOS acomode la barra) más una lista de ventanas.

## 13. Estructura

```
Sources/Tools/MenuBar/
  MenuBarCore/                 target "MenuBarCore" (sin AppKit)
    MenuBarGeometry.swift      sección 8.1
    MenuBarZones.swift         sección 8.2
    CommandRevealTracker.swift sección 8.3
    AutoHidePolicy.swift       sección 8.4
  MenuBarTool/                 target "MenuBarTool" (AppKit; depende de MenuBarCore y SharedKit)
    MenuBarTool.swift          estados, monitores, esperas y conexión con todo lo demás
    SeparatorItem.swift        el NSStatusItem de la flecha y su animación (sección 3)
    MenuBarGuidePanel.swift    el panel guía (se quita el modo de aviso de la 1.2.0)
    StatusBarWindows.swift     lectura de la lista de ventanas (sección 11.2)
Sources/CoreChecks/MenuBarChecks.swift
```
- `Package.swift`: targets `MenuBarCore` y `MenuBarTool`; `Lurch` depende de `MenuBarTool` y `CoreChecks` de `MenuBarCore`. `CoreChecks/main.swift` llama a `runMenuBarChecks()`.
- Cambian en `Sources/App/`: `AppDelegate.swift`, `AppSettings.swift`, `SettingsWindowController.swift` y `StatusItemController.swift`.

## 14. Pruebas

### 14.1 `CoreChecks` (`MenuBarChecks.swift`)
- `menuBarStrip`: Mac con notch (marco 1470 × 956, `visibleFrame.maxY` 924, `safeAreaTop` 32, grosor 22 → alto 32); pantalla sin notch (alto de `visibleFrame`); barra que se oculta sola (resta 0 → gana el mayor entre `safeAreaTop` y el grosor); pantalla secundaria con origen distinto de cero.
- `collapsedLength`: una pantalla de 1 470 (1 670), varias pantallas (gana la más ancha), una de 6 000 (tope de 5 000) y lista vacía (1 670).
- `contains`: punto en cada borde, incluido `y == maxY`, y punto fuera por 0,5 pt.
- `appKitRect`: una ventana arriba de todo (`minY` 0) y otra en una pantalla secundaria.
- `notchRange`: los valores reales de la Mac del usuario (izquierda 0–646, derecha 825–1470 → 646…825), sin áreas (`nil`), áreas relativas en una pantalla con origen desplazado, y tramo no positivo (`nil`).
- `classify`: sin ítems; solo visibles; ocultos y visibles mezclados (rangos y conteos); un ítem con `midX` justo en el centro de la flecha cuenta como visible; ítems detrás del notch en las dos zonas; sin notch, `behindNotchCount` es 0.
- `CommandRevealTracker`: cada regla de 8.3, incluido ⌘ con ⇧ (no empieza), salir de la barra con ⌘ (sigue), soltar ⌘ arrastrando (espera y luego termina con `mouseUp`), volver a apretar ⌘ antes de soltar el botón (sigue) y `reset`.
- `AutoHidePolicy`: cada valor válido, valores inválidos (-1, 7, 3600 → 10) y cada motivo para posponer.

### 14.2 Lo que prueba el usuario (los agentes no pueden: simular clics y cambiar la barra real está prohibido en `AGENTS.md`)
1. Con Hidden Bar cerrado, encender la herramienta: aparece la flecha (apuntando a la izquierda) donde estaba la línea de la 1.2.0, o a la izquierda de todo si es la primera vez.
2. Clic en la flecha: muestra los ocultos y gira a la derecha; otro clic los oculta y gira a la izquierda. Con "Reducir movimiento" activado, cambia sin girar.
3. Con los íconos ocultos, clic en el espacio vacío de la barra a la izquierda de los íconos visibles: no pasa nada (ni se despliega ni se resalta nada).
4. ⌘ con el mouse sobre la barra: se despliega, la flecha se pinta y aparece la guía. Pasar dos íconos y el mayordomo a la izquierda de la flecha y soltar ⌘: desaparecen. La flecha sigue a la vista.
5. ⌘Space y ⌘⇧V con el mouse fuera de la barra: no se despliega nada.
6. Mostrar con un clic y esperar: se ocultan a los 10 s; no mientras el mouse está sobre la barra ni con el menú de un ícono abierto.
7. En el Mac con notch, con muchos íconos visibles: la guía dice cuántos no caben por el notch.
8. Clic en el mayordomo (desplegado): abre su menú, como siempre. Apagar "Mostrar en la barra de menús": la flecha sigue funcionando.
9. Apagar la herramienta: todo a la vista. Salir de Lurch con íconos ocultos: vuelven a verse. Al abrir Lurch otra vez, el orden se conserva.
10. Con Hidden Bar abierto, los Ajustes avisan.
11. Monitor de Actividad: 0 % de CPU en reposo con la herramienta encendida.
