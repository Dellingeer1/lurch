import CoreGraphics
import Foundation
import WindowsCore

/// Pruebas unitarias de geometría pura para `WindowsCore` (sección 4 de docs/WINDOWS.md).
@MainActor
func runWindowsChecks() {
    // MARK: - 1. Mitades y cuartos exactos (ancho/alto impar y visibleFrame desplazado)

    do {
        // Dock a la izquierda (70 pt) y barra de menú arriba (25 pt); ancho impar 1469, alto impar 931.
        let visible = CGRect(x: 70, y: 0, width: 1469, height: 931)

        let left = WindowLayout.targetFrame(for: .leftHalf, in: visible)
        let right = WindowLayout.targetFrame(for: .rightHalf, in: visible)
        check(left == CGRect(x: 70, y: 0, width: 734, height: 931), "leftHalf con ancho impar 1469 debe medir floor(1469/2)=734")
        check(right == CGRect(x: 804, y: 0, width: 735, height: 931), "rightHalf con ancho impar 1469 debe cubrir el resto (735)")
        check(left.maxX == right.minX && right.maxX == visible.maxX, "leftHalf y rightHalf no deben dejar huecos ni solapes")
        check(left.intersection(right).isEmpty, "leftHalf y rightHalf no deben solaparse")

        let top = WindowLayout.targetFrame(for: .topHalf, in: visible)
        let bottom = WindowLayout.targetFrame(for: .bottomHalf, in: visible)
        check(top.minY > bottom.minY, "topHalf debe tener la y mayor en coordenadas de AppKit")
        check(bottom.maxY == top.minY && top.maxY == visible.maxY && bottom.minY == visible.minY, "topHalf y bottomHalf deben cubrir exactamente visibleFrame")
        check(top.height + bottom.height == visible.height && abs(top.height - bottom.height) <= 1, "topHalf y bottomHalf con alto impar 931 deben sumar el total con puntos enteros")
        check(top.intersection(bottom).isEmpty, "topHalf y bottomHalf no deben solaparse")

        let tl = WindowLayout.targetFrame(for: .topLeftQuarter, in: visible)
        let tr = WindowLayout.targetFrame(for: .topRightQuarter, in: visible)
        let bl = WindowLayout.targetFrame(for: .bottomLeftQuarter, in: visible)
        let br = WindowLayout.targetFrame(for: .bottomRightQuarter, in: visible)
        check(tl.maxX == tr.minX && bl.maxX == br.minX, "Cuartos izquierdos y derechos deben tocarse sin hueco")
        check(bl.maxY == tl.minY && br.maxY == tr.minY, "Cuartos inferiores y superiores deben tocarse sin hueco")
        let quarterArea = tl.width * tl.height + tr.width * tr.height + bl.width * bl.height + br.width * br.height
        check(quarterArea == visible.width * visible.height, "Los cuatro cuartos deben sumar el área exacta de visibleFrame")
        check(
            tl.intersection(tr).isEmpty && tl.intersection(bl).isEmpty && tr.intersection(br).isEmpty && bl.intersection(br).isEmpty,
            "Los cuatro cuartos no deben solaparse entre sí"
        )

        let maxFrame = WindowLayout.targetFrame(for: .maximize, in: visible)
        check(maxFrame == visible, "maximize debe devolver visibleFrame completo")
    }

    // MARK: - Escenario multi-monitor del usuario (Mac 1470×956 + monitor 2560×1440 a la derecha alineados abajo)

    let macScreen = ScreenInfo(
        id: 1,
        frame: CGRect(x: 0, y: 0, width: 1470, height: 956),
        visibleFrame: CGRect(x: 0, y: 0, width: 1470, height: 931)
    )
    let rightMonitor = ScreenInfo(
        id: 2,
        frame: CGRect(x: 1470, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 1470, y: 0, width: 2560, height: 1415)
    )
    let leftMonitor = ScreenInfo(
        id: 3,
        frame: CGRect(x: -1920, y: 120, width: 1920, height: 1080),
        visibleFrame: CGRect(x: -1920, y: 120, width: 1920, height: 1055)
    )
    let topMonitor = ScreenInfo(
        id: 4,
        frame: CGRect(x: 100, y: 956, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 100, y: 956, width: 1920, height: 1055)
    )
    let bottomMonitor = ScreenInfo(
        id: 5,
        frame: CGRect(x: 0, y: -1080, width: 1470, height: 1080),
        visibleFrame: CGRect(x: 0, y: -1080, width: 1470, height: 1055)
    )

    // MARK: - 2. Elección de pantalla por solape (y respaldo por centro más cercano)

    do {
        let twoScreens = [macScreen, rightMonitor]
        // 700 pt en Mac, 300 pt en monitor derecho → gana Mac
        let mostlyOnMac = CGRect(x: 770, y: 100, width: 1000, height: 600)
        check(
            WindowLayout.screen(for: mostlyOnMac, among: twoScreens)?.id == macScreen.id,
            "screen(for:) debe elegir la pantalla con mayor área de solape (Mac)"
        )

        // 200 pt en Mac, 800 pt en monitor derecho → gana monitor derecho
        let mostlyOnRight = CGRect(x: 1270, y: 100, width: 1000, height: 600)
        check(
            WindowLayout.screen(for: mostlyOnRight, among: twoScreens)?.id == rightMonitor.id,
            "screen(for:) debe elegir la pantalla con mayor área de solape (monitor derecho)"
        )

        // Ventana completamente fuera arriba del monitor derecho → la más cercana es el monitor derecho
        let offScreenNearRight = CGRect(x: 2000, y: 1600, width: 600, height: 400)
        check(
            WindowLayout.screen(for: offScreenNearRight, among: twoScreens)?.id == rightMonitor.id,
            "screen(for:) sin solape debe elegir la pantalla más cercana al centro de la ventana"
        )

        check(WindowLayout.screen(for: mostlyOnMac, among: []) == nil, "screen(for:) sin pantallas debe devolver nil")
    }

    // MARK: - 3. Vecinas en las cuatro direcciones (monitores desalineados, uno a cada lado y ninguno)

    do {
        let allFive = [macScreen, rightMonitor, leftMonitor, topMonitor, bottomMonitor]
        check(
            WindowLayout.neighbor(of: macScreen, direction: .right, among: allFive)?.id == rightMonitor.id,
            "neighbor(.right) del Mac debe encontrar el monitor derecho"
        )
        check(
            WindowLayout.neighbor(of: macScreen, direction: .left, among: allFive)?.id == leftMonitor.id,
            "neighbor(.left) del Mac debe encontrar el monitor izquierdo desalineado"
        )
        check(
            WindowLayout.neighbor(of: macScreen, direction: .up, among: allFive)?.id == topMonitor.id,
            "neighbor(.up) del Mac debe encontrar el monitor superior"
        )
        check(
            WindowLayout.neighbor(of: macScreen, direction: .down, among: allFive)?.id == bottomMonitor.id,
            "neighbor(.down) del Mac debe encontrar el monitor inferior"
        )
        check(
            WindowLayout.neighbor(of: rightMonitor, direction: .right, among: allFive) == nil,
            "neighbor(.right) del monitor más a la derecha debe ser nil"
        )
        check(
            WindowLayout.neighbor(of: leftMonitor, direction: .left, among: allFive) == nil,
            "neighbor(.left) del monitor más a la izquierda debe ser nil"
        )
        check(
            WindowLayout.neighbor(of: topMonitor, direction: .down, among: allFive)?.id == macScreen.id,
            "neighbor(.down) del monitor superior debe volver al Mac"
        )

        // Cuando hay dos pantallas a la derecha, gana la que tiene solape vertical y menor distancia horizontal.
        let farRight = ScreenInfo(
            id: 6,
            frame: CGRect(x: 4030, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 4030, y: 0, width: 1920, height: 1055)
        )
        let diagonalNoOverlap = ScreenInfo(
            id: 7,
            frame: CGRect(x: 1470, y: 1200, width: 1000, height: 800),
            visibleFrame: CGRect(x: 1470, y: 1200, width: 1000, height: 775)
        )
        check(
            WindowLayout.neighbor(of: macScreen, direction: .right, among: [macScreen, farRight, rightMonitor, diagonalNoOverlap])?.id == rightMonitor.id,
            "neighbor(.right) debe preferir solape vertical y menor distancia horizontal"
        )
        // Si ninguna candidata se solapa verticalmente, elige la de centro más cercano.
        check(
            WindowLayout.neighbor(of: macScreen, direction: .right, among: [macScreen, diagonalNoOverlap])?.id == diagonalNoOverlap.id,
            "neighbor(.right) sin solape vertical debe elegir la candidata de centro más cercano"
        )
    }

    // MARK: - 4. resolveDirectional: ejemplo del usuario (Mac 1470×956 + monitor 2560×1440, → → →)

    do {
        let screens = [macScreen, rightMonitor]
        let initialWindow = CGRect(x: 200, y: 150, width: 800, height: 600)

        // 1.ª vez ⌃⌥→: mitad derecha del Mac
        let step1 = WindowLayout.resolveDirectional(
            direction: .right,
            windowFrame: initialWindow,
            currentScreen: macScreen,
            screens: screens,
            lastPlacement: nil
        )
        check(step1.action == .rightHalf && step1.screen.id == macScreen.id, "Primer → debe dejar la ventana en mitad derecha del Mac")
        let frame1 = WindowLayout.targetFrame(for: step1.action, in: step1.screen.visibleFrame)
        let placement1 = WindowPlacement(action: step1.action, screenID: step1.screen.id, appliedFrame: frame1)

        // 2.ª vez ⌃⌥→: cruza a mitad izquierda del monitor derecho
        let step2 = WindowLayout.resolveDirectional(
            direction: .right,
            windowFrame: frame1,
            currentScreen: macScreen,
            screens: screens,
            lastPlacement: placement1
        )
        check(step2.action == .leftHalf && step2.screen.id == rightMonitor.id, "Segundo → debe cruzar a mitad izquierda del monitor derecho")
        let frame2 = WindowLayout.targetFrame(for: step2.action, in: step2.screen.visibleFrame)
        let placement2 = WindowPlacement(action: step2.action, screenID: step2.screen.id, appliedFrame: frame2)

        // 3.ª vez ⌃⌥→: pasa a mitad derecha del monitor derecho
        let step3 = WindowLayout.resolveDirectional(
            direction: .right,
            windowFrame: frame2,
            currentScreen: rightMonitor,
            screens: screens,
            lastPlacement: placement2
        )
        check(step3.action == .rightHalf && step3.screen.id == rightMonitor.id, "Tercer → debe mover a mitad derecha del monitor derecho")
        let frame3 = WindowLayout.targetFrame(for: step3.action, in: step3.screen.visibleFrame)
        let placement3 = WindowPlacement(action: step3.action, screenID: step3.screen.id, appliedFrame: frame3)

        // 4.ª vez ⌃⌥→: no hay vecina a la derecha → se queda en mitad derecha del monitor derecho
        let step4 = WindowLayout.resolveDirectional(
            direction: .right,
            windowFrame: frame3,
            currentScreen: rightMonitor,
            screens: screens,
            lastPlacement: placement3
        )
        check(step4.action == .rightHalf && step4.screen.id == rightMonitor.id, "Cuarto → sin pantalla vecina debe permanecer en mitad derecha del monitor")

        // De vuelta a la izquierda desde mitad izquierda del monitor → mitad derecha del Mac
        let backToMac = WindowLayout.resolveDirectional(
            direction: .left,
            windowFrame: frame2,
            currentScreen: rightMonitor,
            screens: screens,
            lastPlacement: placement2
        )
        check(backToMac.action == .rightHalf && backToMac.screen.id == macScreen.id, "← desde mitad izquierda del monitor debe cruzar a mitad derecha del Mac")
    }

    // MARK: - 5. Regla de "ya está": por lastPlacement (Terminal) y por tolerancia de 10 pt

    do {
        let screens = [macScreen, rightMonitor]
        let idealRight = WindowLayout.targetFrame(for: .rightHalf, in: macScreen.visibleFrame)

        // Terminal ajustó 7 pt de ancho y 14 pt de alto (fuera de 10 pt en un lado), pero coincide a ≤ 2 pt con lastPlacement.appliedFrame.
        let terminalAdjusted = CGRect(
            x: idealRight.minX,
            y: idealRight.minY + 14,
            width: idealRight.width - 7,
            height: idealRight.height - 14
        )
        let lastPlacement = WindowPlacement(
            action: .rightHalf,
            screenID: macScreen.id,
            appliedFrame: terminalAdjusted
        )
        let viaLastPlacement = WindowLayout.resolveDirectional(
            direction: .right,
            windowFrame: terminalAdjusted,
            currentScreen: macScreen,
            screens: screens,
            lastPlacement: lastPlacement
        )
        check(
            viaLastPlacement.action == .leftHalf && viaLastPlacement.screen.id == rightMonitor.id,
            "Con lastPlacement coincidente (≤ 2 pt), la ventana ajustada por Terminal debe cruzar a la vecina"
        )

        // Si el usuario movió Terminal 5 pt (> 2 pt de appliedFrame) y sigue fuera de 10 pt de targetFrame → reacomoda en la pantalla actual.
        let userMovedTerminal = terminalAdjusted.offsetBy(dx: -5, dy: 0)
        let afterManualMove = WindowLayout.resolveDirectional(
            direction: .right,
            windowFrame: userMovedTerminal,
            currentScreen: macScreen,
            screens: screens,
            lastPlacement: lastPlacement
        )
        check(
            afterManualMove.action == .rightHalf && afterManualMove.screen.id == macScreen.id,
            "Si el usuario movió la ventana fuera de 2 pt de lastPlacement y > 10 pt de targetFrame, no debe cruzar"
        )

        // Sin lastPlacement, pero a ≤ 10 pt en cada lado de targetFrame (Terminal ajustó 7 pt) → cruza por tolerancia.
        let withinTolerance = CGRect(
            x: idealRight.minX + 3,
            y: idealRight.minY + 7,
            width: idealRight.width - 10,
            height: idealRight.height - 10
        )
        let viaTolerance = WindowLayout.resolveDirectional(
            direction: .right,
            windowFrame: withinTolerance,
            currentScreen: macScreen,
            screens: screens,
            lastPlacement: nil
        )
        check(
            viaTolerance.action == .leftHalf && viaTolerance.screen.id == rightMonitor.id,
            "Sin lastPlacement pero dentro de ≤ 10 pt por lado debe considerarse ya en esa mitad y cruzar"
        )

        // Sin lastPlacement y a 11 pt en un lado → NO está en esa mitad → acomoda en pantalla actual.
        let outsideTolerance = CGRect(
            x: idealRight.minX + 11,
            y: idealRight.minY,
            width: idealRight.width - 11,
            height: idealRight.height
        )
        let notYetInHalf = WindowLayout.resolveDirectional(
            direction: .right,
            windowFrame: outsideTolerance,
            currentScreen: macScreen,
            screens: screens,
            lastPlacement: nil
        )
        check(
            notYetInHalf.action == .rightHalf && notYetInHalf.screen.id == macScreen.id,
            "Sin lastPlacement y a 11 pt de targetFrame debe acomodarse en la pantalla actual"
        )
    }

    // MARK: - 6. Zonas de arrastre: 4 bordes, 4 esquinas, fuera de zona y borde compartido

    do {
        let single = [macScreen]

        // 4 bordes
        check(WindowLayout.snapZone(cursor: CGPoint(x: 3, y: 500), screens: single)?.action == .leftHalf, "Borde izquierdo (≤ 5 pt) debe ser leftHalf")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 1468, y: 500), screens: single)?.action == .rightHalf, "Borde derecho (≤ 5 pt) debe ser rightHalf")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 700, y: 954), screens: single)?.action == .topHalf, "Borde superior (≤ 5 pt) debe ser topHalf")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 700, y: 2), screens: single)?.action == .bottomHalf, "Borde inferior (≤ 5 pt) debe ser bottomHalf")

        // Cursor exactamente en el borde físico maxX / maxY
        check(WindowLayout.snapZone(cursor: CGPoint(x: 1470, y: 500), screens: single)?.action == .rightHalf, "Cursor exacto en maxX debe ser rightHalf")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 700, y: 956), screens: single)?.action == .topHalf, "Cursor exacto en maxY debe ser topHalf")

        // 4 esquinas (ganan sobre borde tanto entrando por el lado horizontal como por el vertical)
        check(WindowLayout.snapZone(cursor: CGPoint(x: 2, y: 940), screens: single)?.action == .topLeftQuarter, "Esquina superior izquierda (≤5 izq, ≤20 arriba) debe ser topLeftQuarter")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 18, y: 953), screens: single)?.action == .topLeftQuarter, "Esquina superior izquierda (≤20 izq, ≤5 arriba) debe ser topLeftQuarter")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 1467, y: 940), screens: single)?.action == .topRightQuarter, "Esquina superior derecha debe ser topRightQuarter")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 15, y: 3), screens: single)?.action == .bottomLeftQuarter, "Esquina inferior izquierda debe ser bottomLeftQuarter")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 1466, y: 15), screens: single)?.action == .bottomRightQuarter, "Esquina inferior derecha debe ser bottomRightQuarter")

        // Fuera de zona (interior y a > 5 pt de ambos bordes de esquina)
        check(WindowLayout.snapZone(cursor: CGPoint(x: 500, y: 500), screens: single) == nil, "Centro de pantalla no debe activar ninguna zona")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 10, y: 10), screens: single) == nil, "Punto a 10 pt de ambos bordes (ninguno ≤ 5 pt) no debe activar zona")

        // Borde compartido entre Mac y monitor derecho: ni borde ni esquinas de ese borde cuentan
        let dual = [macScreen, rightMonitor]
        check(WindowLayout.snapZone(cursor: CGPoint(x: 1468, y: 500), screens: dual) == nil, "Borde derecho compartido del Mac no debe activar zona")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 1472, y: 500), screens: dual) == nil, "Borde izquierdo compartido del monitor no debe activar zona")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 1468, y: 15), screens: dual) == nil, "Esquina inferior derecha del borde compartido no debe contar")
        check(WindowLayout.snapZone(cursor: CGPoint(x: 1472, y: 15), screens: dual) == nil, "Esquina inferior izquierda del borde compartido no debe contar")
        check(
            WindowLayout.snapZone(cursor: CGPoint(x: 1460, y: 954), screens: dual)?.action == .topHalf,
            "En el borde superior junto a un borde derecho compartido no debe activarse esquina sino topHalf"
        )
        // Los bordes exteriores de ambas pantallas siguen activos
        let farRightZone = WindowLayout.snapZone(cursor: CGPoint(x: 4028, y: 700), screens: dual)
        check(farRightZone?.action == .rightHalf && farRightZone?.screen.id == rightMonitor.id, "Borde derecho exterior del monitor derecho debe seguir siendo rightHalf")
    }

    // MARK: - 7. Conversión de coordenadas AppKit ↔ Accesibilidad (incluyendo pantalla arriba de la principal)

    do {
        let primaryHeight = WindowLayout.primaryScreenHeight(from: [rightMonitor, macScreen, topMonitor])
        check(primaryHeight == 956, "primaryScreenHeight debe tomar la altura de la pantalla con origin == .zero")

        // Ventana en pantalla principal: arriba a la izquierda en AppKit (y = 956 - 25 - 600 = 331) → AX y = 25
        let onPrimary = CGRect(x: 100, y: 331, width: 800, height: 600)
        let onPrimaryAX = WindowLayout.toAccessibility(onPrimary, primaryScreenHeight: 956)
        check(onPrimaryAX == CGRect(x: 100, y: 25, width: 800, height: 600), "toAccessibility en pantalla principal debe dar y = 25")
        check(WindowLayout.fromAccessibility(onPrimaryAX, primaryScreenHeight: 956) == onPrimary, "fromAccessibility debe ser la inversa exacta en pantalla principal")

        // Ventana en la pantalla superior (AppKit y = 1536, height = 500, maxY = 2036) → AX y = 956 - 2036 = -1080 (negativa)
        let onTopScreen = CGRect(x: 100, y: 1536, width: 960, height: 500)
        let onTopAX = WindowLayout.toAccessibility(onTopScreen, primaryScreenHeight: 956)
        check(onTopAX == CGRect(x: 100, y: -1080, width: 960, height: 500), "toAccessibility en pantalla superior debe dar coordenada y negativa (-1080)")
        check(WindowLayout.fromAccessibility(onTopAX, primaryScreenHeight: 956) == onTopScreen, "Ida y vuelta con pantalla arriba de la principal debe ser exacta")

        // Punto de cursor en pantalla superior (AppKit y = 1500) → AX y = 956 - 1500 = -544
        let topPointAX = WindowLayout.toAccessibilityPoint(CGPoint(x: 250, y: 1500), primaryScreenHeight: 956)
        check(topPointAX == CGPoint(x: 250, y: -544), "toAccessibilityPoint debe invertir correctamente con y negativa arriba de la principal")
    }

    // MARK: - 8. WindowLayout.quarter (8 combinaciones perpendiculares + nil para iguales/opuestas)

    do {
        check(WindowLayout.quarter(.left, .up) == .topLeftQuarter, "quarter(.left, .up) debe ser topLeftQuarter")
        check(WindowLayout.quarter(.up, .left) == .topLeftQuarter, "quarter(.up, .left) debe ser topLeftQuarter")
        check(WindowLayout.quarter(.right, .up) == .topRightQuarter, "quarter(.right, .up) debe ser topRightQuarter")
        check(WindowLayout.quarter(.up, .right) == .topRightQuarter, "quarter(.up, .right) debe ser topRightQuarter")
        check(WindowLayout.quarter(.left, .down) == .bottomLeftQuarter, "quarter(.left, .down) debe ser bottomLeftQuarter")
        check(WindowLayout.quarter(.down, .left) == .bottomLeftQuarter, "quarter(.down, .left) debe ser bottomLeftQuarter")
        check(WindowLayout.quarter(.right, .down) == .bottomRightQuarter, "quarter(.right, .down) debe ser bottomRightQuarter")
        check(WindowLayout.quarter(.down, .right) == .bottomRightQuarter, "quarter(.down, .right) debe ser bottomRightQuarter")

        check(WindowLayout.quarter(.left, .left) == nil, "quarter(.left, .left) debe ser nil")
        check(WindowLayout.quarter(.right, .right) == nil, "quarter(.right, .right) debe ser nil")
        check(WindowLayout.quarter(.up, .up) == nil, "quarter(.up, .up) debe ser nil")
        check(WindowLayout.quarter(.down, .down) == nil, "quarter(.down, .down) debe ser nil")
        check(WindowLayout.quarter(.left, .right) == nil, "quarter(.left, .right) opuestas debe ser nil")
        check(WindowLayout.quarter(.right, .left) == nil, "quarter(.right, .left) opuestas debe ser nil")
        check(WindowLayout.quarter(.up, .down) == nil, "quarter(.up, .down) opuestas debe ser nil")
        check(WindowLayout.quarter(.down, .up) == nil, "quarter(.down, .up) opuestas debe ser nil")
    }

    // MARK: - 9. ArrowChordTracker (sección 2.1)

    do {
        // 1. Una flecha sola
        var tracker = ArrowChordTracker()
        check(
            tracker.press(.right, at: 10.0, screenIDBefore: 1) == .single,
            "Una flecha sola debe devolver .single"
        )

        // 2. Las cuatro combinaciones (en ambos órdenes) y pantalla de origen heredada de la primera flecha
        let combos: [(Direction, Direction, WindowAction)] = [
            (.right, .up, .topRightQuarter),
            (.up, .right, .topRightQuarter),
            (.left, .up, .topLeftQuarter),
            (.up, .left, .topLeftQuarter),
            (.right, .down, .bottomRightQuarter),
            (.down, .right, .bottomRightQuarter),
            (.left, .down, .bottomLeftQuarter),
            (.down, .left, .bottomLeftQuarter),
        ]
        for (first, second, expectedAction) in combos {
            var comboTracker = ArrowChordTracker()
            check(
                comboTracker.press(first, at: 100.0, screenIDBefore: 1) == .single,
                "Primera flecha \(first.rawValue) debe ser .single"
            )
            // Supongamos que la primera flecha movió la ventana a la pantalla 2: el cuarto debe anclarse a la 1.
            check(
                comboTracker.press(second, at: 100.2, screenIDBefore: 2) == .quarter(expectedAction, anchorScreenID: 1),
                "Combinación \(first.rawValue)+\(second.rawValue) debe dar \(expectedAction.rawValue) en pantalla origen 1"
            )
        }

        // 3. Repetición dentro de 1 s se ignora y actualiza la hora de la flecha
        var repeatTracker = ArrowChordTracker()
        check(repeatTracker.press(.right, at: 10.0, screenIDBefore: 1) == .single, "Primera pulsación → es .single")
        check(repeatTracker.press(.right, at: 10.5, screenIDBefore: 1) == .ignoreRepeat, "Repetición de → a los 0.5 s (< 1 s) debe ignorarse")
        check(repeatTracker.press(.right, at: 11.2, screenIDBefore: 1) == .ignoreRepeat, "Repetición encadenada a 0.7 s de la última señal debe seguir ignorándose")
        // La última señal de → fue en t=11.2, así que en t=16.0 (4.8 s después) sigue vigente (≤ 5 s) y combina con ↑.
        check(
            repeatTracker.press(.up, at: 16.0, screenIDBefore: 2) == .quarter(.topRightQuarter, anchorScreenID: 1),
            "La repetición ignorada debe refrescar la hora de la pareja para combinar dentro de 5 s"
        )

        // 4. Pulsación después de ≥ 1 s sin liberación cuenta como nueva (evita bloqueo por release perdido)
        var lostReleaseTracker = ArrowChordTracker()
        check(lostReleaseTracker.press(.left, at: 20.0, screenIDBefore: 1) == .single, "Primera pulsación ← es .single")
        check(lostReleaseTracker.press(.left, at: 21.0, screenIDBefore: 2) == .single, "Pulsación de ← tras 1.0 s sin release debe contar como nueva (.single)")

        // 5. Pareja vencida (> 5 s) no combina; exactamente a 5.0 s sí combina
        var expiryTracker = ArrowChordTracker()
        _ = expiryTracker.press(.left, at: 30.0, screenIDBefore: 1)
        check(
            expiryTracker.press(.up, at: 35.0, screenIDBefore: 2) == .quarter(.topLeftQuarter, anchorScreenID: 1),
            "Pareja con exactamente 5.0 s sigue vigente y combina"
        )
        var expiredTracker = ArrowChordTracker()
        _ = expiredTracker.press(.left, at: 30.0, screenIDBefore: 1)
        check(
            expiredTracker.press(.up, at: 35.1, screenIDBefore: 2) == .single,
            "Pareja vencida (> 5 s) no debe combinar y la nueva flecha actúa sola"
        )

        // 6. Dos candidatas perpendiculares (↑ y ↓): gana la más reciente
        var dualPartnerTracker = ArrowChordTracker()
        _ = dualPartnerTracker.press(.up, at: 40.0, screenIDBefore: 1)
        _ = dualPartnerTracker.press(.down, at: 40.3, screenIDBefore: 2)
        check(
            dualPartnerTracker.press(.right, at: 40.5, screenIDBefore: 3) == .quarter(.bottomRightQuarter, anchorScreenID: 2),
            "Con ↑ (40.0) y ↓ (40.3) apretadas, debe ganar la más reciente (↓ → bottomRightQuarter, pantalla 2)"
        )

        // 7. Flechas opuestas no combinan
        var oppositeTracker = ArrowChordTracker()
        check(oppositeTracker.press(.left, at: 50.0, screenIDBefore: 1) == .single, "← inicial es .single")
        check(oppositeTracker.press(.right, at: 50.1, screenIDBefore: 1) == .single, "→ con ← apretada (opuestas) no combina y actúa como .single")

        // 8. Pantalla de origen pasa de la primera flecha al cuarto y se conserva si luego encadena otra perpendicular
        var anchorTracker = ArrowChordTracker()
        _ = anchorTracker.press(.right, at: 60.0, screenIDBefore: 1)
        check(
            anchorTracker.press(.up, at: 60.1, screenIDBefore: 2) == .quarter(.topRightQuarter, anchorScreenID: 1),
            "El cuarto hereda la pantalla de origen 1 de la primera flecha"
        )
        anchorTracker.release(.right)
        check(
            anchorTracker.press(.left, at: 60.2, screenIDBefore: 1) == .quarter(.topLeftQuarter, anchorScreenID: 1),
            "La flecha ↑ del cuarto guarda la pantalla de origen de su pareja para una combinación siguiente"
        )

        // 9. release y reset
        var releaseTracker = ArrowChordTracker()
        _ = releaseTracker.press(.right, at: 70.0, screenIDBefore: 1)
        releaseTracker.release(.right)
        check(
            releaseTracker.press(.up, at: 70.1, screenIDBefore: 2) == .single,
            "Tras release(.right), pulsar ↑ no debe combinar"
        )
        check(
            releaseTracker.press(.right, at: 70.2, screenIDBefore: 2) == .quarter(.topRightQuarter, anchorScreenID: 2),
            "Tras liberar y volver a pulsar → mientras ↑ sigue apretada, combina con ↑"
        )
        releaseTracker.reset()
        check(
            releaseTracker.press(.down, at: 70.3, screenIDBefore: 3) == .single,
            "Tras reset(), ninguna flecha previa queda apretada"
        )
    }

    // MARK: - 10. WindowLayout.fitInside (ventanas con tamaño mínimo, sección 6)

    do {
        // Caso real de WhatsApp (mínimo 800×600) en pantalla con visibleFrame (0, 0, 1470×923).
        let visible = CGRect(x: 0, y: 0, width: 1470, height: 923)

        // Cuarto inferior derecho: pedido (735, 0, 735×462) → real (735, -138, 800×600) → (670, 0, 800×600)
        check(
            WindowLayout.fitInside(CGRect(x: 735, y: -138, width: 800, height: 600), visibleFrame: visible)
                == CGRect(x: 670, y: 0, width: 800, height: 600),
            "fitInside en cuarto inferior derecho (800×600 en 1470×923) debe dar (670, 0, 800×600)"
        )

        // Cuarto superior derecho: pedido (735, 462, 735×461) → real (735, 323, 800×600) → (670, 323, 800×600)
        check(
            WindowLayout.fitInside(CGRect(x: 735, y: 323, width: 800, height: 600), visibleFrame: visible)
                == CGRect(x: 670, y: 323, width: 800, height: 600),
            "fitInside en cuarto superior derecho (800×600 en 1470×923) debe dar (670, 323, 800×600)"
        )

        // Cuarto inferior izquierdo: pedido (0, 0, 735×462) → real (0, -138, 800×600) → (0, 0, 800×600)
        check(
            WindowLayout.fitInside(CGRect(x: 0, y: -138, width: 800, height: 600), visibleFrame: visible)
                == CGRect(x: 0, y: 0, width: 800, height: 600),
            "fitInside en cuarto inferior izquierdo (800×600 en 1470×923) debe dar (0, 0, 800×600)"
        )

        // Cuarto superior izquierdo: pedido (0, 462, 735×461) → real (0, 323, 800×600) → ya cabe, no se mueve
        check(
            WindowLayout.fitInside(CGRect(x: 0, y: 323, width: 800, height: 600), visibleFrame: visible)
                == CGRect(x: 0, y: 323, width: 800, height: 600),
            "fitInside en cuarto superior izquierdo (800×600 en 1470×923) ya cabe y no debe moverse"
        )

        // Mitad derecha: pedido (735, 0, 735×923) → real (735, 0, 800×923) → (670, 0, 800×923)
        check(
            WindowLayout.fitInside(CGRect(x: 735, y: 0, width: 800, height: 923), visibleFrame: visible)
                == CGRect(x: 670, y: 0, width: 800, height: 923),
            "fitInside en mitad derecha (800×923 en 1470×923) debe dar (670, 0, 800×923)"
        )

        // Mitad inferior: pedido (0, 0, 1470×462) → real (0, -138, 1470×600) → (0, 0, 1470×600)
        check(
            WindowLayout.fitInside(CGRect(x: 0, y: -138, width: 1470, height: 600), visibleFrame: visible)
                == CGRect(x: 0, y: 0, width: 1470, height: 600),
            "fitInside en mitad inferior (1470×600 en 1470×923) debe dar (0, 0, 1470×600)"
        )

        // Marco que ya cabe dentro de la zona no se mueve
        let alreadyInside = CGRect(x: 120, y: 150, width: 800, height: 600)
        check(
            WindowLayout.fitInside(alreadyInside, visibleFrame: visible) == alreadyInside,
            "fitInside no debe mover un marco que ya cabe dentro de visibleFrame"
        )

        // Marco más grande que visibleFrame en ambos ejes: minX = visibleFrame.minX y maxY = visibleFrame.maxY
        let shiftedVisible = CGRect(x: 70, y: 0, width: 1400, height: 923)
        let oversized = CGRect(x: 200, y: -50, width: 1600, height: 1100)
        let fittedOversized = WindowLayout.fitInside(oversized, visibleFrame: shiftedVisible)
        check(
            fittedOversized == CGRect(x: 70, y: -177, width: 1600, height: 1100),
            "fitInside con marco más grande en ambos ejes debe alinear a minX y maxY sin cambiar tamaño"
        )
        check(
            fittedOversized.minX == shiftedVisible.minX && fittedOversized.maxY == shiftedVisible.maxY,
            "fitInside con marco más grande debe dejar barra de título en maxY y borde izquierdo en minX"
        )
    }
}
