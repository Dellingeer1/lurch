# Íconos de la barra de menús — especificación

Reemplaza a **Hidden Bar**: oculta los íconos de la barra de menús que el usuario no necesita ver siempre y los muestra con un clic en el mayordomo. Lo que Hidden Bar hacía mal es que nadie sabía cómo elegir qué se oculta. Aquí, al mantener ⌘ con el mouse sobre la barra, se marcan las dos zonas y el usuario arrastra cada ícono al lado que quiera. Vive en `Sources/Tools/MenuBar/` (arquitectura en `docs/SPEC.md`, sección 14). Prioridades, en orden: que nunca deje al usuario sin poder ver sus íconos, que no gaste nada mientras no se usa y que el código sea simple.

## 1. Decisiones fijas

| Tema | Decisión |
|---|---|
| Ocultar | Un `NSStatusItem` propio, el **separador**, a la izquierda del mayordomo. Plegado mide 10 000 pt y empuja fuera de la pantalla todo lo que está a su izquierda. Desplegado mide 12 pt y se ve como una línea. Es la técnica de Hidden Bar e Ice: solo API pública y sin permisos |
| Elegir qué se oculta | El ⌘ + arrastrar nativo de macOS. **Lurch nunca mueve íconos de otras apps ni simula eventos**: solo cambia el ancho de su propio separador |
| Botón | El **mayordomo** (sección 16.1 de `docs/SPEC.md`). Con la herramienta encendida: clic izquierdo muestra u oculta; clic derecho o ⌃-clic abre el menú de siempre. Apagada, cualquier clic abre el menú, como hasta ahora |
| Guía | Con ⌘ mantenido y el mouse sobre la barra, se despliega todo y aparece una guía debajo de la barra con las zonas "Ocultos" y "Siempre visibles" (sección 5). Usa un monitor global de teclas modificadoras, que macOS solo entrega con el permiso de **Accesibilidad** (ya lo tiene Lurch). Sin permiso, el clic en el mayordomo funciona igual |
| Saber de quién es cada ícono | **No se intenta.** En macOS 26 `CGWindowListCopyWindowInfo` atribuye todos los ítems de la barra a "Centro de control" (comprobado en la Mac del usuario, macOS 26.7.3). Lurch solo usa sus **posiciones y anchos**, que no piden el permiso de Grabación de pantalla |
| Por defecto | **Apagada** (`menuBar.enabled` = `false`): una actualización no cambia el clic del mayordomo a nadie que no lo pida |
| Requisito | Necesita el ícono de Lurch visible (`general.showMenuBarIcon`). Si el usuario lo oculta, la herramienta se detiene y todos los íconos quedan a la vista |
| Atajos | Ninguno. Se reservan los ids de Carbon 50–59 |
| Logs | Categoría `menubar` |
| Fuera de alcance | Mover íconos desde una ventana de Lurch, un panel con los íconos ocultos al estilo de Windows o Ice Bar, una tercera zona "Siempre ocultos", mostrar al pasar el mouse y atajos de teclado |

## 2. Cómo se usa

1. El usuario enciende **"Ocultar íconos de la barra de menús"** en Ajustes (sección 9). Aparece la línea a la izquierda del mayordomo; la primera vez, macOS la pone a la izquierda de todos los íconos, así que no se oculta nada.
2. Mantiene **⌘** con el mouse sobre la barra: se ve todo, la línea se pinta del color de acento y debajo aparecen "Ocultos" a la izquierda y "Siempre visibles" a la derecha.
3. Sin soltar ⌘, arrastra los íconos que no quiere ver a la izquierda de la línea (y los que quiere ver siempre, a la derecha). Suelta ⌘: lo de la izquierda desaparece.
4. Desde entonces, **clic en el mayordomo** muestra los ocultos y otro clic los vuelve a ocultar. Si no los oculta él, se ocultan solos a los 10 s (ajustable).

macOS guarda la posición de cada ícono, también la de la línea: el orden sobrevive a reinicios.

## 3. El separador

- Lo crea `MenuBarTool` en su primer `start()`, **después** de que exista el mayordomo (`AppDelegate` arranca la herramienta después de mostrar el ícono): un ítem nuevo aparece a la izquierda de los que ya existen.
- `NSStatusBar.system.statusItem(withLength: 12)` y, enseguida, `autosaveName = "menubar.separator"` para que macOS recuerde su posición (`NSStatusItem Preferred Position menubar.separator` en los ajustes de Lurch).
- `behavior` vacío (el usuario no puede sacarlo de la barra arrastrándolo). El botón **no tiene acción**: un clic sobre él no hace nada.
- **Desplegado:** `length = 12`. Imagen de plantilla (`isTemplate = true`) de 4 × 16 pt, dibujada con `NSImage(size:flipped:drawingHandler:)`: una línea vertical centrada de 1,5 pt de ancho y 14 pt de alto, con puntas redondeadas y opacidad 0,55, para que se lea como divisor y no como ícono. `toolTip`: "Lo que está a la izquierda de esta línea se oculta. Para mover un ícono, mantén ⌘ y arrástralo." Etiqueta de accesibilidad: "Separador de íconos ocultos".
- **Plegado:** `length = 10_000`, sin imagen y sin `toolTip`.
- **`stop()`** no destruye el ítem: `isVisible = false`. `start()` vuelve a `isVisible = true`.
- **Conservar la posición:** macOS puede borrar la posición guardada de un ítem al ponerle `isVisible = false` (Ice se protege de lo mismo), y el separador volvería a aparecer a la izquierda de todo, sin nada oculto. Por eso, antes de `isVisible = false`, se lee el valor de `NSStatusItem Preferred Position menubar.separator` en `UserDefaults.standard` y, justo después, se vuelve a escribir si existía.
- Si Lurch se cierra o se cae, el separador desaparece con el proceso y todos los íconos vuelven a verse.

## 4. Mostrar y ocultar

- Estados: **plegado** (oculta) y **desplegado** (muestra). `MenuBarTool.toggle()` alterna entre los dos.
- **Desplegar:** el separador pasa a 12 pt con su línea y, si `autoHideSeconds` no es 0, se programa la ocultación automática (sección 6).
- **Plegar:** se cancela la ocultación programada y, **solo si `canCollapse` lo permite** (sección 7), el separador pasa a 10 000 pt.
- **Al arrancar** (`start()`), la herramienta queda desplegada y a los **0,5 s** intenta plegar, para que macOS haya terminado de acomodar la barra antes de medir. Si en ese momento falta el marco del separador o del mayordomo (al iniciar sesión la barra puede tardar más), lo intenta **una sola vez más a los 2 s**.
- Cada cambio de estado se registra en el log ("Íconos ocultos", "Íconos a la vista").

### 4.1 Clic en el mayordomo (cambia la sección 16.1 de `docs/SPEC.md`)
- `StatusItemController` suma `var togglesHiddenIcons: Bool` (por defecto `false`), `var onToggleHiddenIcons: (() -> Void)?` y `var buttonFrameOnScreen: NSRect?` (el marco de `statusItem.button?.window`, o `nil` si no hay ítem visible).
- **`togglesHiddenIcons = true`:** `statusItem.menu = nil`; el botón tiene `target`/`action` propios y `sendAction(on: [.leftMouseUp, .rightMouseUp])`. En la acción, con `NSApp.currentEvent`:
  - clic derecho (`.rightMouseUp`) o clic con ⌃ → abre el menú de siempre: `statusItem.menu = menu`, `button.performClick(nil)` y, en `menuDidClose(_:)`, `statusItem.menu = nil` otra vez. Nada de `popUpMenu` (está obsoleto y daría advertencias);
  - cualquier otro clic → `onToggleHiddenIcons()`.
  - `toolTip`: "Lurch: clic para mostrar u ocultar íconos, clic derecho para el menú".
- **`togglesHiddenIcons = false`:** exactamente como hasta ahora (`statusItem.menu = menu`, sin acción, `toolTip` "Lurch").
- El menú no cambia: mismos ítems, mismos atajos mostrados y el mismo `menuNeedsUpdate(_:)`.

## 5. Guía con ⌘

### 5.1 Cuándo aparece
- **⌘ solo**: las teclas modificadoras activas son exactamente ⌘ (se ignoran Bloq Mayús y fn). ⌘ con ⇧, ⌥ o ⌃ no cuenta: así ⌘⇧V y los demás atajos no despliegan nada.
- **Mouse sobre la barra**: el cursor (`NSEvent.mouseLocation`) está dentro de la franja de la barra de menús de la pantalla en la que está (sección 8.1).
- Las dos cosas a la vez, en cualquier orden:
  - Monitor de `.flagsChanged`, global (`NSEvent.addGlobalMonitorForEvents`) y local (para cuando Lurch es la app activa, por ejemplo con los Ajustes abiertos). Se instala en `start()` y se quita en `stop()`.
  - Mientras ⌘ solo está apretado y la guía no se muestra, un monitor **temporal** de `.mouseMoved` y `.leftMouseDragged` (global y local) detecta cuando el cursor entra en la barra. Se quita al soltar ⌘ o al mostrar la guía. Fuera de ese momento no hay ningún monitor de movimiento.
- Así, pulsar ⌘Space o cualquier atajo con ⌘ con el mouse fuera de la barra no hace nada.

### 5.2 Qué hace
- **Al empezar:** recuerda si estaba plegado, despliega, cancela la ocultación programada, pinta la línea del separador con `button.contentTintColor = .controlAccentColor` y, **150 ms** después (para que macOS acomode la barra), muestra el panel guía (5.3). Mientras dura, un monitor temporal de `.leftMouseUp` (global y local) vuelve a medir y redibujar el panel 150 ms después de cada vez que se suelta el botón (el usuario acaba de mover un ícono).
- **Mientras ⌘ siga apretado**, la guía sigue aunque el cursor salga de la barra (al arrastrar es normal salirse un poco).
- **Al soltar ⌘:** si el botón izquierdo del mouse sigue apretado (`NSEvent.pressedMouseButtons & 1 != 0`), espera al `.leftMouseUp`; si no, termina enseguida. **Terminar:** oculta el panel, quita el color de la línea (`contentTintColor = nil`) y los monitores temporales y, si **estaba plegado** antes de empezar, pliega (con la comprobación de la sección 7). Si ya estaba desplegado, queda desplegado y se vuelve a programar la ocultación automática.
- `stop()` termina la guía si está activa (sin plegar).
- La lógica de estas decisiones es pura y está probada: `CommandRevealTracker` (sección 8.3).

### 5.3 El panel guía
- `NSPanel` sin borde, `nonactivatingPanel`, `ignoresMouseEvents = true`, fondo transparente, sin sombra, nivel `.statusBar` y `collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]`. Se crea una vez y se reutiliza.
- **Dónde:** pegado debajo de la barra de la pantalla del cursor, 30 pt de alto. En horizontal, va desde el borde izquierdo de la zona oculta (o 120 pt a la izquierda del separador si no hay ocultos) hasta el borde derecho de la pantalla.
- **Qué dibuja** (con las zonas de la sección 8.2):
  - Arriba de todo, una **franja de 3 pt** con puntas redondeadas: la parte de la zona oculta en `systemGray` y la de la zona visible en `controlAccentColor`.
  - Debajo, dos **etiquetas** tipo píldora (`NSVisualEffectView` con material `.hudWindow`, radio 6 pt, texto de 11 pt medium `labelColor`, relleno de 4 × 8 pt):
    - **"Ocultos"**, centrada bajo la zona oculta. Si no hay ocultos, dice **"← Arrastra aquí para ocultar"** y termina 4 pt a la izquierda del separador.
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

## 7. Nunca esconder el botón

- Si el mayordomo quedara a la izquierda del separador, plegar lo escondería y el usuario no tendría cómo volver a ver sus íconos. Por eso, **antes de cada plegado** se mide: `MenuBarGeometry.canCollapse(separator:toggle:)` con el marco del separador (`button.window.frame`) y el del mayordomo (`toggleButtonFrame`, que conecta `AppDelegate`). Si devuelve `false`:
  - no pliega y queda desplegado;
  - lo registra en el log: "No se ocultan íconos: el ícono de Lurch quedó a la izquierda de la línea";
  - muestra durante 4 s el panel guía con un solo mensaje bajo el separador: **"Mueve el ícono de Lurch (con ⌘) a la derecha de la línea para poder ocultar."**
- Si no hay marco del mayordomo (`nil`), tampoco pliega.

## 8. Lógica pura (`MenuBarCore`, probada en `CoreChecks`)

Sin AppKit ni `SharedKit`: solo `Foundation`/`CoreGraphics` (`CGRect`, `CGPoint`, `CGFloat`). Todas las coordenadas de entrada y salida son las de AppKit (origen abajo a la izquierda de la pantalla principal, y creciente hacia arriba).

### 8.1 `MenuBarGeometry`
- `menuBarStrip(screenFrame:visibleFrame:safeAreaTop:statusBarThickness:) -> CGRect`: la franja de la barra de esa pantalla. Alto = el mayor entre `screenFrame.maxY - visibleFrame.maxY`, `safeAreaTop` y `statusBarThickness` (si la barra se oculta sola, la primera resta da 0). Ocupa todo el ancho de la pantalla y termina en `screenFrame.maxY`.
- `contains(_ rect: CGRect, _ point: CGPoint) -> Bool`: como `CGRect.contains`, pero con **todos** los bordes incluidos (el cursor contra el borde superior de la pantalla tiene `y == maxY`).
- `appKitRect(fromWindowServerBounds:primaryScreenHeight:) -> CGRect`: pasa los límites de `CGWindowListCopyWindowInfo` (origen arriba a la izquierda) a AppKit: `y = primaryScreenHeight - bounds.minY - bounds.height`; `x`, ancho y alto no cambian.
- `notchRange(screenFrame:topLeftArea:topRightArea:) -> ClosedRange<CGFloat>?`: el tramo horizontal tapado por el notch, de `topLeftArea.maxX` a `topRightArea.minX`, o `nil` si falta alguna de las dos áreas o el tramo no es positivo. Si las áreas no están dentro de `screenFrame` (vienen relativas a la pantalla), primero se les suma `screenFrame.origin`.
- `canCollapse(separator: CGRect?, toggle: CGRect?) -> Bool`: `true` solo si hay los dos marcos y `separator.maxX <= toggle.minX + 1`.

### 8.2 `MenuBarZones`
- `MenuBarZones.classify(itemFrames: [CGRect], separator: CGRect, notch: ClosedRange<CGFloat>?) -> MenuBarZones`. `itemFrames` son los demás ítems de la barra de esa pantalla, sin el separador.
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

1. **"Ocultar íconos de la barra de menús"**: `NSSwitch`. Descripción: "Haz clic en el ícono de Lurch para mostrarlos u ocultarlos. Para elegir cuáles, mantén ⌘ con el mouse sobre la barra y arrastra cada ícono a un lado u otro de la línea."
   - Con el ícono de Lurch oculto (General): el interruptor queda desactivado (gris) y la descripción dice "Necesita el ícono de Lurch en la barra de menús (General)."
   - Si hay otro gestor de íconos abierto (sección 10), se agrega una línea: "Cierra Hidden Bar: dos gestores de íconos a la vez se estorban." (con el nombre que corresponda).
2. **"Volver a ocultarlos"**: `NSPopUpButton` con "A los 5 segundos", "A los 10 segundos" (por defecto), "A los 30 segundos", "Al minuto" y "Nunca". Desactivado (gris) mientras el interruptor 1 esté apagado o desactivado. Se aplica al instante (`menuBarTool.autoHideSeconds`).
3. **"Quitar los íconos que nunca usas"**: descripción "macOS puede sacarlos de la barra del todo, sin cerrar la app." A la derecha, un botón **"Abrir Barra de menús…"** que abre `x-apple.systempreferences:com.apple.ControlCenter-Settings.extension` (el panel "Barra de menús" de Configuración del Sistema en macOS 26).

- La descripción del permiso de Accesibilidad (General) pasa a: "Lo usan Ventanas, el pegado directo del portapapeles y la guía con ⌘ de la barra de menús."
- Valores guardados (`Sources/App/AppSettings.swift`):

  | Clave | Tipo | Por defecto |
  |---|---|---|
  | `menuBar.enabled` | `Bool` | `false` |
  | `menuBar.autoHideSeconds` | `Int` | 10. Vale uno de 0, 5, 10, 30 y 60; cualquier otro cuenta como 10 |

- La descripción de la fila 1 se recalcula al abrir los Ajustes y en `windowDidBecomeKey` (puede haber cambiado el otro gestor o el ícono).

## 10. Otros gestores de íconos

- Dos separadores a la vez se estorban. `MenuBarTool.runningConflictingManagerName() -> String?` devuelve el nombre del primero que esté abierto entre: Hidden Bar (`com.dwarvesv.minimalbar`), Ice (`com.jordanbaird.Ice`) y Bartender (`com.surteesstudios.Bartender`), según `NSRunningApplication.runningApplications(withBundleIdentifier:)`.
- `start()` lo registra en el log si hay alguno ("Hidden Bar está abierto: los dos gestores se estorban"). Los Ajustes lo muestran (sección 9). **Lurch no los cierra.**

## 11. Herramienta y conexión con la app

### 11.1 `MenuBarTool` (`@MainActor`, `public`)
- `init(debugMode: Bool = false)`.
- `var toggleButtonFrame: (() -> NSRect?)?`: lo conecta `AppDelegate` con `statusItemController.buttonFrameOnScreen`.
- `var autoHideSeconds: Int` (se normaliza con `AutoHidePolicy`; cambiarlo reprograma la espera si hay una en curso).
- `private(set) var isExpanded: Bool`.
- `start()`, `stop()` (idempotentes, en cualquier orden: sección 16.4 de `docs/SPEC.md`), `toggle()` (no hace nada si está detenida) y `static func runningConflictingManagerName() -> String?`.
- `start()`: crea o muestra el separador, instala el monitor de `.flagsChanged`, registra en el log si falta el permiso de Accesibilidad ("Sin permiso de Accesibilidad: la guía con ⌘ no funciona") **sin pedirlo** (eso lo hace Ventanas), avisa de otros gestores y programa el plegado inicial (sección 4).
- `stop()`: cancela esperas, termina la guía, quita todos los monitores, oculta el panel y deja el separador con `isVisible = false`, así que todo queda a la vista.

### 11.2 Ítems de la barra (lista de ventanas)
- Para la guía y la comprobación del notch, `MenuBarTool` lee `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)` y se queda con las ventanas de nivel `CGWindowLevelForKey(.statusWindow)` cuyo marco (ya pasado a AppKit con `appKitRect`) corta la franja de la barra de la pantalla del cursor, de alto menor o igual al de la franja + 2 pt y de ancho **menor de 1000 pt** (descarta separadores estirados, también el de Hidden Bar). Se excluye el separador propio comparando `kCGWindowNumber` con `button.window.windowNumber` y, además, cualquier ventana cuyo marco coincida con el del separador (±1 pt en cada borde), porque en macOS 26 las ventanas de la barra pertenecen a Centro de control y el número podría no coincidir.
- No lee nombres de ventanas ni imágenes: no pide Grabación de pantalla.
- Se consulta solo al mostrar la guía, después de cada `.leftMouseUp` durante la guía y al vencer la ocultación automática (para los menús abiertos). Nunca en reposo.

### 11.3 `AppDelegate`
- Crea `MenuBarTool(debugMode:)` como las demás, le conecta `toggleButtonFrame` y conecta `statusItemController.onToggleHiddenIcons` a `menuBarTool.toggle()`.
- La herramienta corre si y solo si `menuBar.enabled` y `general.showMenuBarIcon` están encendidos. Al arrancar, **después** de mostrar el ícono: si corresponde, `statusItemController.togglesHiddenIcons = true` y `menuBarTool.start()`; si no, lo registra ("Ocultar íconos desactivado en Ajustes" o "Ocultar íconos detenido: el ícono de Lurch está oculto").
- Al cambiar en Ajustes cualquiera de los dos interruptores, se vuelve a evaluar: arranca o detiene la herramienta y ajusta `togglesHiddenIcons`. Siempre, al detenerla, `togglesHiddenIcons = false`.
- `SettingsWindowController` recibe `onMenuBarEnabledChange`, `onMenuBarAutoHideChange` y una consulta `conflictingMenuBarManagerName: () -> String?`, como el resto de los callbacks.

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
    SeparatorItem.swift        el NSStatusItem separador (sección 3)
    MenuBarGuidePanel.swift    el panel guía y el aviso de la sección 7
    StatusBarWindows.swift     lectura de la lista de ventanas (sección 11.2)
Sources/CoreChecks/MenuBarChecks.swift
```
- `Package.swift`: targets `MenuBarCore` y `MenuBarTool`; `Lurch` depende de `MenuBarTool` y `CoreChecks` de `MenuBarCore`. `CoreChecks/main.swift` llama a `runMenuBarChecks()`.
- Cambian en `Sources/App/`: `AppDelegate.swift`, `AppSettings.swift`, `SettingsWindowController.swift` y `StatusItemController.swift`.

## 14. Pruebas

### 14.1 `CoreChecks` (`MenuBarChecks.swift`)
- `menuBarStrip`: Mac con notch (marco 1470 × 956, `visibleFrame.maxY` 924, `safeAreaTop` 32, grosor 22 → alto 32); pantalla sin notch (alto de `visibleFrame`); barra que se oculta sola (resta 0 → gana el mayor entre `safeAreaTop` y el grosor); pantalla secundaria con origen distinto de cero.
- `contains`: punto en cada borde, incluido `y == maxY`, y punto fuera por 0,5 pt.
- `appKitRect`: una ventana arriba de todo (`minY` 0) y otra en una pantalla secundaria.
- `notchRange`: los valores reales de la Mac del usuario (izquierda 0–646, derecha 825–1470 → 646…825), sin áreas (`nil`), áreas relativas en una pantalla con origen desplazado, y tramo no positivo (`nil`).
- `canCollapse`: separador a la izquierda (sí), pegado con 1 pt de tolerancia (sí), a la derecha (no), sin alguno de los marcos (no).
- `classify`: sin ítems; solo visibles; ocultos y visibles mezclados (rangos y conteos); un ítem con `midX` justo en el centro del separador cuenta como visible; ítems detrás del notch en las dos zonas; sin notch, `behindNotchCount` es 0.
- `CommandRevealTracker`: cada regla de 8.3, incluido ⌘ con ⇧ (no empieza), salir de la barra con ⌘ (sigue), soltar ⌘ arrastrando (espera y luego termina con `mouseUp`), volver a apretar ⌘ antes de soltar el botón (sigue) y `reset`.
- `AutoHidePolicy`: cada valor válido, valores inválidos (-1, 7, 3600 → 10) y cada motivo para posponer.

### 14.2 Lo que prueba el usuario (los agentes no pueden: simular clics y cambiar la barra real está prohibido en `AGENTS.md`)
1. Con Hidden Bar cerrado, encender la herramienta: aparece la línea a la izquierda del mayordomo y no se oculta nada.
2. Clic en el mayordomo: muestra y oculta. Clic derecho y ⌃-clic: abren el menú de siempre.
3. ⌘ con el mouse sobre la barra: se despliega, la línea se pinta y aparece la guía. Pasar dos íconos a la izquierda y soltar ⌘: desaparecen. Con ⌘, devolver uno: queda siempre visible.
4. ⌘Space y ⌘⇧V con el mouse fuera de la barra: no se despliega nada.
5. Con ⌘, pasar el mayordomo a la izquierda de la línea y soltar: no se oculta nada y aparece el aviso de la sección 7. Devolverlo: vuelve a ocultar.
6. Mostrar con un clic y esperar: se ocultan a los 10 s; no mientras el mouse está sobre la barra ni con el menú de un ícono abierto.
7. En el Mac con notch, con muchos íconos visibles: la guía dice cuántos no caben por el notch.
8. Apagar la herramienta: todo a la vista y el clic del mayordomo abre el menú. Ocultar el ícono de Lurch con la herramienta encendida: todo a la vista y la fila queda gris.
9. Salir de Lurch con íconos ocultos: vuelven a verse. Al abrir Lurch otra vez, el orden se conserva.
10. Con Hidden Bar abierto, los Ajustes avisan.
11. Monitor de Actividad: 0 % de CPU en reposo con la herramienta encendida.
