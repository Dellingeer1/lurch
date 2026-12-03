# Herramienta de ventanas — especificación

Reemplaza a **Rectangle**, que el usuario ya desinstaló. Ordena la ventana activa con atajos ⌃⌥ y acomoda ventanas al arrastrarlas a un borde o una esquina de la pantalla. Vive en `Sources/Tools/Windows/` (arquitectura en `docs/SPEC.md`, sección 14). Prioridades, en orden: que funcione en cualquier app, que no gaste nada mientras no se usa y que el código sea simple.

## 1. Decisiones fijas

| Tema | Decisión |
|---|---|
| Mover y redimensionar | API de Accesibilidad (`AXUIElement`: `kAXPositionAttribute` y `kAXSizeAttribute`), lo mismo que usa Rectangle. Funciona en cualquier app, tenga o no el menú Ventana |
| Atajos | Carbon `RegisterEventHotKey` con el `HotKey` de `SharedKit`, **no exclusivo** como ⌘Space. Ids 20–39 |
| Arrastre | `NSEvent.addGlobalMonitorForEvents` para `.leftMouseDown`, `.leftMouseDragged` y `.leftMouseUp`. Sin timers ni sondeos: solo reacciona a eventos |
| Permiso | Accesibilidad (Configuración del Sistema → Privacidad y seguridad → Accesibilidad). Sobrevive a las recompilaciones porque la firma es estable ("Dellingeer") |
| Márgenes | Sin márgenes entre ventanas ni con los bordes (como Rectangle de fábrica y como el usuario tiene macOS: `EnableTiledWindowMargins = 0`) |
| Mosaico nativo de macOS | El usuario lo tiene apagado (`EnableTilingByEdgeDrag = 0`, `EnableTopTilingByEdgeDrag = 0` y `EnableTilingOptionAccelerator = 0`). No lo tocamos. Si alguna vez se activa, los dos acomodarían a la vez: queda documentado en el README |
| Zona útil | `NSScreen.visibleFrame`: nunca tapa la barra de menú ni el Dock |

## 2. Atajos

| Atajo | Acción |
|---|---|
| ⌃⌥← | Mitad izquierda. Si la ventana **ya está** en la mitad izquierda de su pantalla y hay otra pantalla a la izquierda, pasa a la **mitad derecha** de esa pantalla (el borde que toca). Si no hay pantalla a la izquierda, no hace nada |
| ⌃⌥→ | Mitad derecha. Si ya está ahí y hay una pantalla a la derecha, pasa a su **mitad izquierda** |
| ⌃⌥↑ | Mitad superior. Si ya está ahí y hay una pantalla arriba, pasa a su **mitad inferior** |
| ⌃⌥↓ | Mitad inferior. Si ya está ahí y hay una pantalla abajo, pasa a su **mitad superior** |
| ⌃⌥↩ | Maximizar: ocupa toda la zona útil de la pantalla donde está la ventana. No es la pantalla completa nativa de macOS (no crea otro escritorio). Si la ventana se acaba de pasar a otra pantalla, se maximiza en esa |
| ⌃⌥⌫ | Volver al tamaño y la posición que tenía antes de que la acomodáramos (sección 5) |
| ⌃⌥→ + ↑ | Cuarto superior derecho: se mantiene una flecha apretada y se pulsa la perpendicular, en cualquier orden (↑ y luego → da lo mismo) |
| ⌃⌥← + ↑ | Cuarto superior izquierdo |
| ⌃⌥→ + ↓ | Cuarto inferior derecho |
| ⌃⌥← + ↓ | Cuarto inferior izquierdo |

Ejemplo del usuario, con un monitor externo a la derecha del Mac: ⌃⌥→ deja la ventana en la mitad derecha del Mac. Otro ⌃⌥→ la pasa a la mitad izquierda del monitor, y otro más, a la mitad derecha del monitor. ⌃⌥↩ la maximiza en el monitor.

- Los atajos actúan sobre la **ventana enfocada de la app activa** (`NSWorkspace.shared.frontmostApplication` → `AXUIElementCreateApplication(pid)` → `kAXFocusedWindowAttribute`).
- No hacen nada si:
  - la app activa es Spotlight Light;
  - no hay ventana enfocada;
  - la ventana está en pantalla completa nativa (`AXFullScreen` = true);
  - su rol no es `AXWindow`;
  - su subrol es `AXSystemDialog` o `AXFloatingWindow`.

  En todos esos casos solo se registra en el log, sin sonido ni alerta.
- Repetir el atajo **no** recorre ½ → ⅔ → ⅓. El usuario no lo pidió: la repetición solo sirve para pasar a otra pantalla.

### 2.1 Cuartos con dos flechas

- La primera flecha actúa al instante como siempre (mitad o paso a otra pantalla). Si mientras sigue apretada se pulsa una flecha **perpendicular**, la ventana pasa al cuarto de esa combinación.
- El cuarto se calcula en la pantalla donde estaba la ventana **antes** de la primera flecha. Así, si la primera flecha la pasó a otro monitor, el cuarto la deja en el monitor original, que es donde el usuario quería la esquina.
- Para saber qué flechas siguen apretadas, `HotKey` (en `SharedKit`) avisa también cuando se suelta el atajo (`kEventHotKeyReleased`, callback opcional `onRelease`; ⌘Space y F18 no lo usan).
- **Lógica pura en `WindowsCore`:** `ArrowChordTracker`, con `press(_ direction:, at time:, screenIDBefore:) -> Decision`, `release(_:)` y `reset()`. `Decision` es `.ignoreRepeat`, `.single` o `.quarter(WindowAction, anchorScreenID: UInt32?)`.
  - **Repetición:** una pulsación de una flecha que ya figura apretada y se vio hace menos de 1 s se ignora (por si Carbon repite el atajo al mantenerlo) y solo actualiza su hora. Si se vio hace 1 s o más, cuenta como pulsación nueva; así una liberación perdida nunca bloquea la flecha.
  - **Combinación:** la flecha perpendicular cuenta como apretada si su última señal (pulsación o repetición) fue hace ≤ 5 s. Si hay dos candidatas (↑ y ↓), gana la más reciente. Las flechas opuestas (← con →) no combinan: la segunda actúa sola.
  - La flecha nueva guarda como pantalla de origen la que recibió: en `.quarter`, la de su pareja, y en `.single`, la de la ventana antes de actuar.
  - `release` borra esa flecha y `reset` todo. `WindowsTool.stop()` llama a `reset`.
- `WindowLayout.quarter(_ a: Direction, _ b: Direction) -> WindowAction?`: el cuarto de dos direcciones perpendiculares, en cualquier orden, o `nil` si son iguales u opuestas.
- La acción de cuarto se registra para ⌃⌥⌫ igual que las demás. Como la primera flecha ya registró la ventana, ⌃⌥⌫ vuelve al tamaño anterior a la primera flecha.

## 3. Arrastrar a los bordes

Mientras el usuario arrastra una ventana por su barra de título:

| Dónde suelta el cursor | Resultado |
|---|---|
| Borde izquierdo | Mitad izquierda |
| Borde derecho | Mitad derecha |
| Borde superior (contra la barra de menú) | Mitad superior |
| Borde inferior | Mitad inferior |
| Esquina superior izquierda | Cuarto superior izquierdo |
| Esquina superior derecha | Cuarto superior derecho |
| Esquina inferior izquierda | Cuarto inferior izquierdo |
| Esquina inferior derecha | Cuarto inferior derecho |

- **Zonas**, medidas sobre `NSScreen.frame` (el marco completo, no `visibleFrame`, porque el cursor llega hasta el borde físico):
  - **Borde:** el cursor está a ≤ 5 pt de ese borde.
  - **Esquina:** el cursor está a ≤ 5 pt de un borde y a ≤ 20 pt del borde perpendicular. Si se cumplen los dos casos, gana la esquina.
- **Bordes compartidos entre pantallas:** si al otro lado del borde hay otra pantalla pegada (con un margen de 1 pt de tolerancia), ese borde **no** es zona: el cursor pasa a la otra pantalla sin acomodar nada. Las esquinas de ese borde tampoco cuentan.
- **Vista previa:** mientras el cursor está en una zona, se ve el rectángulo donde quedará la ventana, con la forma exacta del resultado (por ejemplo, la mitad izquierda de la zona útil). Al salir de la zona, desaparece. Al soltar en una zona, la ventana se acomoda ahí. Al soltar fuera, no pasa nada.
- **Cómo se sabe que es un arrastre de ventana** (y no una selección de texto, un cambio de tamaño o un ícono del escritorio). Para detectar el movimiento se consulta al **servidor de ventanas** (`CGWindowListCopyWindowInfo`) y no a Accesibilidad. El servidor es el que mueve la ventana durante el arrastre, así que su posición siempre está al día. Además, la consulta no le pregunta nada a la app, que podría estar ocupada o colgada. Accesibilidad se usa una sola vez por arrastre, cuando ya se sabe que es un movimiento.
  1. En `.leftMouseDown` solo se guarda la posición: ninguna consulta, para no gastar nada en cada clic del sistema.
  2. **Primer `.leftMouseDragged`:**
     - Se piden las ventanas en pantalla (`[.optionOnScreenOnly, .excludeDesktopElements]`, que vienen de la de más adelante a la de más atrás).
     - Se toma la primera que cumpla todo esto: `kCGWindowLayer == 0`, `kCGWindowAlpha > 0`, dueño distinto de Spotlight Light, y `kCGWindowBounds` contiene el punto donde empezó el clic. Ese punto se pasa a coordenadas de arriba a la izquierda, las mismas de Accesibilidad.
     - Se guardan su número (`kCGWindowNumber`), su pid y sus límites iniciales. Si no hay ninguna, se ignora el resto del arrastre.
  3. **Arrastres siguientes**, como mucho una vez cada 50 ms: se leen solo los límites de esa ventana (`CGWindowListCopyWindowInfo(.optionIncludingWindow, número)`) hasta confirmar uno de dos casos.
     - **Es un movimiento:** la posición cambió más de 2 pt y el tamaño no cambió (≤ 0,5 pt). Se pasa al paso 4.
     - **No es un movimiento:** se ignora el resto del arrastre si pasa cualquiera de estas cosas:
       - el cursor ya se movió más de 30 pt desde el inicio y la ventana sigue en su lugar;
       - el tamaño cambió;
       - la ventana desapareció de la lista.
  4. **Una sola resolución de Accesibilidad:**
     - Primero se prueba `AXUIElementCopyElementAtPosition` en el cursor actual, subiendo hasta el `AXWindow` como en la sección 2. Sirve si es del mismo pid y su tamaño coincide (≤ 2 pt) con el del servidor.
     - Si no, entre las `kAXWindowsAttribute` de esa app se elige la de igual tamaño (≤ 2 pt) y posición más cercana a la del servidor.
     - Después se validan los requisitos de la sección 2: no es Spotlight Light, el rol es `AXWindow`, el subrol no es `AXSystemDialog` ni `AXFloatingWindow`, y no está en pantalla completa.
     - Si no hay ventana o no cumple, se ignora el resto del arrastre. Si cumple, desde ahí solo se compara el cursor con las zonas, sin más consultas hasta soltar.
  5. Un `.leftMouseDown` nuevo reinicia todo.
- **Diagnóstico con `--debug`** (categoría `windows`):
  - **Durante el arrastre**, se registra cada cambio de estado, no cada evento:
    - ventana encontrada (app, número de ventana) o no encontrada;
    - movimiento confirmado, o arrastre ignorado con el motivo;
    - resultado de la resolución de Accesibilidad (por posición, por lista o sin coincidencia);
    - zona en la que entra o de la que sale.
  - **Al soltar**, una línea de resumen con:
    - cuántos `.leftMouseDragged` llegaron;
    - el estado final;
    - la acción aplicada, si hubo.
  - Sin `--debug` no se registra nada por arrastre. Al arrancar siempre se registra si el monitor global se instaló (`addGlobalMonitorForEvents` devolvió un valor) o, como error, si falló.
- **Vista previa (ventana de vista previa):**
  - Es un `NSPanel` sin bordes, `nonactivatingPanel`, que ignora el mouse (`ignoresMouseEvents`), transparente, sin sombra y en todos los escritorios. Se crea una sola vez y se reutiliza.
  - **Aspecto:** rectángulo con esquinas continuas de 12 pt, relleno blanco al 22 %, borde blanco de 1 pt al 70 % y, debajo, un segundo borde negro al 18 % de 1 pt para que se vea sobre fondos claros. Debe leerse bien sobre fondos claros y oscuros.
  - **Posición en la pila de ventanas:** justo debajo de la ventana arrastrada (`order(.below, relativeTo:)` con el número de ventana del paso 2), para que la ventana se vea encima de la vista previa. Leer el número, el pid y los límites no requiere permiso de grabación de pantalla.
  - **Animaciones:** aparece con un fundido de 100 ms. Si el cursor pasa de una zona a otra, el rectángulo se desliza al nuevo marco en 100 ms con ease-out. Al soltar o al salir de la zona, se oculta al instante.

## 4. Geometría (`WindowsCore`, pura y probada)

Todo lo que se puede calcular sin tocar ventanas vive en `WindowsCore`, sin AppKit, con `CGRect` en el **sistema de coordenadas de AppKit** (origen abajo a la izquierda de la pantalla principal, y hacia arriba):
- `enum WindowAction { leftHalf, rightHalf, topHalf, bottomHalf, maximize, topLeftQuarter, topRightQuarter, bottomLeftQuarter, bottomRightQuarter }` (la restauración no es una acción de geometría).
- `struct ScreenInfo { id, frame, visibleFrame }`: el `id` es el `NSScreenNumber`.
- `WindowLayout.targetFrame(for: WindowAction, in visibleFrame: CGRect) -> CGRect`:
  - Las mitades se redondean a puntos enteros: la izquierda tiene `floor(ancho/2)` y la derecha el resto, para que entre las dos cubran todo sin huecos ni solapes. Lo mismo para arriba y abajo, y para los cuartos.
  - "Superior" es la mitad de arriba en pantalla. En AppKit, esa mitad tiene la `y` mayor.
- `WindowLayout.screen(for windowFrame: CGRect, among: [ScreenInfo]) -> ScreenInfo?`: la pantalla con la que más se solapa el marco. Si no se solapa con ninguna, la más cercana a su centro.
- `WindowLayout.neighbor(of: ScreenInfo, direction: Direction, among: [ScreenInfo]) -> ScreenInfo?`: la pantalla vecina en esa dirección (`left`, `right`, `up` o `down`).
  - Para `right`: candidatas con `frame.minX >= actual.frame.maxX - 1`. Gana la que tenga solape vertical con la actual y la menor distancia horizontal; si ninguna se solapa, la de centro más cercano. Las otras direcciones son simétricas.
- `WindowLayout.resolveDirectional(direction:, windowFrame:, currentScreen:, screens:, lastPlacement:) -> (action, screen)`: la lógica de la sección 2. Si la ventana "ya está" en la mitad de esa dirección y hay vecina, devuelve la mitad opuesta en la vecina. Si ya está y no hay vecina, devuelve la misma mitad en la misma pantalla (no hace nada visible). Si no, devuelve la mitad en la pantalla actual.
- **Cuándo una ventana "ya está" en una mitad.** Basta con que se cumpla una de estas dos:
  - (a) `lastPlacement` (lo último que le hicimos a esa ventana) fue esa mitad, y su marco actual está a ≤ 2 pt del marco que quedó después de acomodarla. Esto sirve para apps que ajustan el tamaño a su gusto, como Terminal, que redondea al tamaño de un carácter.
  - (b) Su marco actual está a ≤ 10 pt (en cada lado) de `targetFrame` de esa mitad en su pantalla.
- `WindowLayout.snapZone(cursor: CGPoint, screens: [ScreenInfo]) -> (WindowAction, ScreenInfo)?`: la lógica de zonas de la sección 3, con bordes de 5 pt, esquinas de 20 pt y bordes compartidos que no cuentan.
- **Conversión de coordenadas:** `WindowLayout.toAccessibility(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect` y su inversa `fromAccessibility`. Accesibilidad usa el origen arriba a la izquierda de la pantalla principal, con `y` hacia abajo: `axY = alturaPrincipal - (rect.minY + rect.height)`. La pantalla principal es la que tiene `frame.origin == .zero`.
- **Checks en `CoreChecks/WindowsChecks.swift`:**
  - Mitades y cuartos exactos, con anchos impares (por ejemplo, 1469) sin huecos ni solapes, y con `visibleFrame` desplazado (Dock a la izquierda y barra de menú).
  - Elección de pantalla por solape.
  - Vecinas en las cuatro direcciones, con monitores desalineados en altura, uno a cada lado y ninguno.
  - `resolveDirectional` con el ejemplo del usuario (Mac 1470×956 y monitor 2560×1440 a la derecha, alineados abajo): → dos veces y luego →.
  - "Ya está" por `lastPlacement` (Terminal ajustó 7 pt) y por tolerancia.
  - Zonas: los cuatro bordes, las cuatro esquinas, fuera de zona y borde compartido entre dos pantallas.
  - La conversión de coordenadas de ida y vuelta, también con una pantalla arriba de la principal (coordenadas negativas en Accesibilidad).
  - `quarter` con las 8 combinaciones perpendiculares (en los dos órdenes) y `nil` para iguales u opuestas.
  - `ArrowChordTracker`:
    - una flecha sola;
    - las cuatro combinaciones;
    - la repetición dentro de 1 s se ignora;
    - una pulsación después de 1 s sin liberación cuenta como nueva;
    - la pareja vencida (más de 5 s) no combina;
    - las opuestas no combinan;
    - la pantalla de origen pasa de la primera flecha al cuarto;
    - `release` y `reset`.

## 5. Volver al tamaño anterior (⌃⌥⌫)

- `WindowsTool` guarda en memoria una lista de **registros**, como mucho 50 (al superar ese número se descarta el más antiguo). Cada uno tiene:
  - el elemento de la ventana (`AXUIElement`), comparado con `CFEqual`, y el pid;
  - `restoreFrame`: el marco que tenía antes de que la acomodáramos;
  - `lastPlacement`: la acción, el id de la pantalla y el marco real leído después de acomodarla.
- **Al acomodar** una ventana (con atajo o arrastre):
  - si no tiene registro, o su marco actual ya no coincide (a ≤ 2 pt) con el de `lastPlacement` (el usuario la movió a mano), se guarda su marco actual como `restoreFrame`;
  - si coincide, se conserva el `restoreFrame` que tenía. Así, ⌃⌥⌫ vuelve al tamaño anterior a la **primera** acomodada, no al de la penúltima.
- **⌃⌥⌫:** si la ventana enfocada tiene `restoreFrame`, vuelve a ese marco y se borra su registro. Si no tiene, no hace nada.
- Los registros solo viven en memoria: al reiniciar la app se pierden.

## 6. Aplicar un marco (`WindowsTool`)

- **Orden de las llamadas:** primero el tamaño, después la posición y al final el tamaño otra vez (lo que hace Rectangle). Si se cambia la posición primero, al pasar a una pantalla más chica macOS recorta la ventana con el tamaño viejo y la deja mal puesta.
- **Animaciones lentas de la app:** si la app tiene `AXEnhancedUserInterface` = true (algunas lo activan para VoiceOver, y con eso cada cambio se anima y se vuelve lento), se pone en false mientras se aplica el marco y después se devuelve a true.
- **Timeout:** `AXUIElementSetMessagingTimeout` de 0,5 s en cada elemento de app, para que una app colgada no congele Spotlight Light.
- **Después de aplicar,** se lee el marco real (las apps pueden tener tamaño mínimo, máximo o redondeado) y se guarda en `lastPlacement`.
- **Ventanas que no se achican** (por ejemplo, WhatsApp tiene un mínimo de 800×600):
  - **Problema:** si el marco real queda fuera de la zona útil de la pantalla destino (WhatsApp en el cuarto inferior derecho quedaba en `(735, -138, 800×600)`, cortada abajo y a la derecha), se mueve **sin cambiar su tamaño** para que quede dentro, con una sola llamada más a `kAXPositionAttribute`. Después se vuelve a leer el marco real.
  - **Cálculo:** `WindowLayout.fitInside(_ frame: CGRect, visibleFrame: CGRect) -> CGRect` desplaza el marco lo mínimo para que quede dentro.
    - Si es más ancho que la zona, se alinea a la izquierda.
    - Si es más alto, se alinea arriba (`maxY` = `visibleFrame.maxY`), para que la barra de título quede visible.
    - Como la ventana crece hacia la derecha y hacia abajo desde su esquina superior izquierda, el desplazamiento mínimo la deja pegada al lado del destino. Por ejemplo, en la mitad derecha queda pegada al borde derecho.
  - **Pruebas:** checks en `CoreChecks` para los cuatro cuartos y las mitades derecha e inferior con 800×600 en 1470×923, para un marco que ya cabe (no se mueve) y para uno más grande que la zona.
- Todo en el hilo principal: son unos pocos milisegundos, y la vista previa también vive ahí.

## 7. Permiso de Accesibilidad

- `SharedKit` tiene `AccessibilityPermission`:
  - `isTrusted`, que llama a `AXIsProcessTrusted()`;
  - `requestIfNeeded()`, que llama a `AXIsProcessTrustedWithOptions` con `kAXTrustedCheckOptionPrompt` = true y muestra el diálogo del sistema que lleva a Configuración del Sistema.
- **Al arrancar:** si no hay permiso, se llama a `requestIfNeeded()` **una vez** y se registra en el log. Los atajos y el monitor de arrastre se instalan igual.
- **Al usar un atajo sin permiso:** se llama a `requestIfNeeded()` (macOS no repite el diálogo si ya está abierto) y no se hace nada más. **El arrastre sin permiso** se ignora en silencio: no se muestra ningún diálogo en cada clic.
- El permiso se consulta en cada uso, no se guarda en caché: al darlo, funciona sin reiniciar la app.

## 8. Rendimiento

- En reposo: 0 % de CPU, sin timers ni sondeos. El monitor global solo recibe eventos de mouse.
- En cada clic del sistema: solo se guarda un punto, sin ninguna consulta.
- En un arrastre: una lista de ventanas al empezar, después los límites de una sola ventana como mucho cada 50 ms hasta saber si es un movimiento, y una sola resolución de Accesibilidad. Desde ahí, solo se compara el cursor con las zonas.
- Atajo → ventana acomodada: menos de 50 ms en apps normales.

## 9. Pruebas

- **Automáticas** (`CoreChecks`): toda la geometría de la sección 4.
- **Prohibido en pruebas automáticas:** mover o redimensionar ventanas reales, simular teclas o clics, lanzar apps y abrir Configuración del Sistema. Las pruebas de verdad las hace el usuario.
- **Verificación en el log** (categoría `windows`): al arrancar, "Atajos de ventanas registrados (6/6)" y el estado del permiso de Accesibilidad. Con `--debug`, cada acción registra la app, la acción, la pantalla, el marco pedido, el marco que quedó y los ms que tardó.
