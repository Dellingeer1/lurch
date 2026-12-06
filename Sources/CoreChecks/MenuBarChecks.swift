import CoreGraphics
import Foundation
import MenuBarCore

@MainActor
func runMenuBarChecks() {
    do {
        let macNotch = MenuBarGeometry.menuBarStrip(
            screenFrame: CGRect(x: 0, y: 0, width: 1470, height: 956),
            visibleFrame: CGRect(x: 0, y: 0, width: 1470, height: 924),
            safeAreaTop: 32,
            statusBarThickness: 22
        )
        check(
            macNotch == CGRect(x: 0, y: 924, width: 1470, height: 32),
            "menuBarStrip en Mac con notch debe tener alto 32 y terminar en maxY 956"
        )

        let noNotch = MenuBarGeometry.menuBarStrip(
            screenFrame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1415),
            safeAreaTop: 0,
            statusBarThickness: 22
        )
        check(
            noNotch == CGRect(x: 0, y: 1415, width: 2560, height: 25),
            "menuBarStrip sin notch debe usar el alto calculado desde visibleFrame (25)"
        )

        let autoHideWithNotch = MenuBarGeometry.menuBarStrip(
            screenFrame: CGRect(x: 0, y: 0, width: 1470, height: 956),
            visibleFrame: CGRect(x: 0, y: 0, width: 1470, height: 956),
            safeAreaTop: 32,
            statusBarThickness: 22
        )
        check(
            autoHideWithNotch == CGRect(x: 0, y: 924, width: 1470, height: 32),
            "menuBarStrip con barra autoocultable y notch debe elegir safeAreaTop (32)"
        )

        let autoHideNoNotch = MenuBarGeometry.menuBarStrip(
            screenFrame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            safeAreaTop: 0,
            statusBarThickness: 22
        )
        check(
            autoHideNoNotch == CGRect(x: 0, y: 1418, width: 2560, height: 22),
            "menuBarStrip con barra autoocultable sin notch debe elegir statusBarThickness (22)"
        )

        let secondaryScreen = MenuBarGeometry.menuBarStrip(
            screenFrame: CGRect(x: 1470, y: 200, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1470, y: 200, width: 2560, height: 1415),
            safeAreaTop: 0,
            statusBarThickness: 22
        )
        check(
            secondaryScreen == CGRect(x: 1470, y: 1615, width: 2560, height: 25),
            "menuBarStrip en pantalla secundaria con origen desplazado debe respetar minX y maxY"
        )
    }

    do {
        let strip = CGRect(x: 0, y: 924, width: 1470, height: 32)
        check(MenuBarGeometry.contains(strip, CGPoint(x: 500, y: 940)), "contains debe ser true para punto interior")
        check(MenuBarGeometry.contains(strip, CGPoint(x: 0, y: 940)), "contains debe incluir el borde izquierdo minX")
        check(MenuBarGeometry.contains(strip, CGPoint(x: 1470, y: 940)), "contains debe incluir el borde derecho maxX")
        check(MenuBarGeometry.contains(strip, CGPoint(x: 500, y: 924)), "contains debe incluir el borde inferior minY")
        check(MenuBarGeometry.contains(strip, CGPoint(x: 500, y: 956)), "contains debe incluir el borde superior maxY")
        check(MenuBarGeometry.contains(strip, CGPoint(x: 0, y: 924)), "contains debe incluir la esquina inferior izquierda")
        check(MenuBarGeometry.contains(strip, CGPoint(x: 1470, y: 956)), "contains debe incluir la esquina superior derecha")

        check(!MenuBarGeometry.contains(strip, CGPoint(x: -0.5, y: 940)), "contains debe ser false a 0.5 pt a la izquierda")
        check(!MenuBarGeometry.contains(strip, CGPoint(x: 1470.5, y: 940)), "contains debe ser false a 0.5 pt a la derecha")
        check(!MenuBarGeometry.contains(strip, CGPoint(x: 500, y: 923.5)), "contains debe ser false a 0.5 pt debajo")
        check(!MenuBarGeometry.contains(strip, CGPoint(x: 500, y: 956.5)), "contains debe ser false a 0.5 pt arriba")
        check(!MenuBarGeometry.contains(.zero, CGPoint(x: 0, y: 0)), "contains debe ser false para rectángulo vacío")
    }

    do {
        let primaryTop = MenuBarGeometry.appKitRect(
            fromWindowServerBounds: CGRect(x: 1200, y: 0, width: 28, height: 32),
            primaryScreenHeight: 956
        )
        check(
            primaryTop == CGRect(x: 1200, y: 924, width: 28, height: 32),
            "appKitRect para ventana arriba de todo (minY 0) debe quedar pegada a primaryScreenHeight"
        )

        let secondaryTop = MenuBarGeometry.appKitRect(
            fromWindowServerBounds: CGRect(x: 3800, y: -484, width: 24, height: 25),
            primaryScreenHeight: 956
        )
        check(
            secondaryTop == CGRect(x: 3800, y: 1415, width: 24, height: 25),
            "appKitRect en pantalla secundaria más alta debe convertir correctamente y negativa"
        )

        let secondaryBelow = MenuBarGeometry.appKitRect(
            fromWindowServerBounds: CGRect(x: 1600, y: 956, width: 400, height: 200),
            primaryScreenHeight: 956
        )
        check(
            secondaryBelow == CGRect(x: 1600, y: -200, width: 400, height: 200),
            "appKitRect debajo de la pantalla principal debe producir y negativa en AppKit"
        )
    }

    do {
        let macFrame = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let leftArea = CGRect(x: 0, y: 924, width: 646, height: 32)
        let rightArea = CGRect(x: 825, y: 924, width: 645, height: 32)
        check(
            MenuBarGeometry.notchRange(screenFrame: macFrame, topLeftArea: leftArea, topRightArea: rightArea) == 646...825,
            "notchRange con los valores reales de la Mac debe devolver 646...825"
        )

        check(
            MenuBarGeometry.notchRange(screenFrame: macFrame, topLeftArea: nil, topRightArea: nil) == nil,
            "notchRange sin áreas debe devolver nil"
        )
        check(
            MenuBarGeometry.notchRange(screenFrame: macFrame, topLeftArea: leftArea, topRightArea: nil) == nil,
            "notchRange sin área derecha debe devolver nil"
        )
        check(
            MenuBarGeometry.notchRange(screenFrame: macFrame, topLeftArea: nil, topRightArea: rightArea) == nil,
            "notchRange sin área izquierda debe devolver nil"
        )

        let shiftedFrame = CGRect(x: 1470, y: 100, width: 1470, height: 956)
        check(
            MenuBarGeometry.notchRange(screenFrame: shiftedFrame, topLeftArea: leftArea, topRightArea: rightArea) == 2116...2295,
            "notchRange con áreas relativas en pantalla desplazada debe sumar screenFrame.origin"
        )

        let slightlyShiftedFrame = CGRect(x: 100, y: 0, width: 1470, height: 956)
        check(
            MenuBarGeometry.notchRange(screenFrame: slightlyShiftedFrame, topLeftArea: leftArea, topRightArea: rightArea) == 746...925,
            "notchRange con desplazamiento pequeño debe desplazar ambas áreas relativas juntas"
        )

        let globalLeft = CGRect(x: 1470, y: 1024, width: 646, height: 32)
        let globalRight = CGRect(x: 2295, y: 1024, width: 645, height: 32)
        check(
            MenuBarGeometry.notchRange(screenFrame: shiftedFrame, topLeftArea: globalLeft, topRightArea: globalRight) == 2116...2295,
            "notchRange con áreas ya en coordenadas globales no debe volver a desplazarlas"
        )

        let touchingLeft = CGRect(x: 0, y: 924, width: 735, height: 32)
        let touchingRight = CGRect(x: 735, y: 924, width: 735, height: 32)
        check(
            MenuBarGeometry.notchRange(screenFrame: macFrame, topLeftArea: touchingLeft, topRightArea: touchingRight) == nil,
            "notchRange con tramo de ancho 0 debe devolver nil"
        )

        let overlappingLeft = CGRect(x: 0, y: 924, width: 800, height: 32)
        let overlappingRight = CGRect(x: 750, y: 924, width: 720, height: 32)
        check(
            MenuBarGeometry.notchRange(screenFrame: macFrame, topLeftArea: overlappingLeft, topRightArea: overlappingRight) == nil,
            "notchRange con tramo negativo debe devolver nil"
        )
    }

    do {
        let toggle = CGRect(x: 1300, y: 924, width: 24, height: 32)
        let sepLeft = CGRect(x: 1200, y: 924, width: 12, height: 32)
        let sepTouching = CGRect(x: 1288, y: 924, width: 12, height: 32)
        let sepWithinTolerance = CGRect(x: 1289, y: 924, width: 12, height: 32)
        let sepPastTolerance = CGRect(x: 1289.5, y: 924, width: 12, height: 32)
        let sepRight = CGRect(x: 1340, y: 924, width: 12, height: 32)

        check(MenuBarGeometry.canCollapse(separator: sepLeft, toggle: toggle), "canCollapse debe ser true con separador a la izquierda")
        check(MenuBarGeometry.canCollapse(separator: sepTouching, toggle: toggle), "canCollapse debe ser true con separador pegado")
        check(MenuBarGeometry.canCollapse(separator: sepWithinTolerance, toggle: toggle), "canCollapse debe ser true con 1 pt de tolerancia")
        check(!MenuBarGeometry.canCollapse(separator: sepPastTolerance, toggle: toggle), "canCollapse debe ser false si supera 1 pt de tolerancia")
        check(!MenuBarGeometry.canCollapse(separator: sepRight, toggle: toggle), "canCollapse debe ser false con separador a la derecha")
        check(!MenuBarGeometry.canCollapse(separator: nil, toggle: toggle), "canCollapse debe ser false sin marco del separador")
        check(!MenuBarGeometry.canCollapse(separator: sepLeft, toggle: nil), "canCollapse debe ser false sin marco del botón")
        check(!MenuBarGeometry.canCollapse(separator: nil, toggle: nil), "canCollapse debe ser false sin ningún marco")
    }

    do {
        let separator = CGRect(x: 1100, y: 924, width: 12, height: 32)

        let empty = MenuBarZones.classify(itemFrames: [], separator: separator, notch: 646...825)
        check(
            empty == MenuBarZones(
                hiddenSpan: nil,
                visibleSpan: 1112...1112,
                hiddenCount: 0,
                visibleCount: 0,
                behindNotchCount: 0
            ),
            "classify sin ítems debe devolver hiddenSpan nil, visibleSpan colapsado y conteos en 0"
        )

        let onlyVisibleItems = [
            CGRect(x: 1200, y: 924, width: 24, height: 32),
            CGRect(x: 1300, y: 924, width: 30, height: 32),
        ]
        let onlyVisible = MenuBarZones.classify(itemFrames: onlyVisibleItems, separator: separator, notch: 646...825)
        check(
            onlyVisible == MenuBarZones(
                hiddenSpan: nil,
                visibleSpan: 1112...1330,
                hiddenCount: 0,
                visibleCount: 2,
                behindNotchCount: 0
            ),
            "classify solo con visibles debe dejar hiddenSpan nil y calcular visibleSpan hasta el mayor maxX"
        )

        let mixedItems = [
            CGRect(x: 1250, y: 924, width: 20, height: 32),
            CGRect(x: 900, y: 924, width: 28, height: 32),
            CGRect(x: 1400, y: 924, width: 24, height: 32),
            CGRect(x: 1020, y: 924, width: 24, height: 32),
        ]
        let mixed = MenuBarZones.classify(itemFrames: mixedItems, separator: separator, notch: 646...825)
        check(
            mixed == MenuBarZones(
                hiddenSpan: 900...1100,
                visibleSpan: 1112...1424,
                hiddenCount: 2,
                visibleCount: 2,
                behindNotchCount: 0
            ),
            "classify con ocultos y visibles mezclados debe calcular ambos rangos y conteos"
        )

        let centerAlignedItem = CGRect(x: 1094, y: 924, width: 24, height: 32)
        let centerClassified = MenuBarZones.classify(itemFrames: [centerAlignedItem], separator: separator, notch: nil)
        check(
            centerClassified.hiddenCount == 0 && centerClassified.visibleCount == 1,
            "classify debe contar como visible un ítem con midX igual a separator.midX"
        )

        let leftSeparator = CGRect(x: 760, y: 924, width: 12, height: 32)
        let notchItems = [
            CGRect(x: 700, y: 924, width: 20, height: 32),
            CGRect(x: 815, y: 924, width: 20, height: 32),
            CGRect(x: 820, y: 924, width: 20, height: 32),
        ]
        let withNotch = MenuBarZones.classify(itemFrames: notchItems, separator: leftSeparator, notch: 646...825)
        check(
            withNotch.hiddenCount == 1 && withNotch.visibleCount == 2 && withNotch.behindNotchCount == 2,
            "classify debe contar ítems detrás del notch en ambas zonas (midX <= notch.upperBound) y también en su zona"
        )

        let withoutNotch = MenuBarZones.classify(itemFrames: notchItems, separator: leftSeparator, notch: nil)
        check(
            withoutNotch.behindNotchCount == 0 && withoutNotch.hiddenCount == 1 && withoutNotch.visibleCount == 2,
            "classify sin notch debe devolver behindNotchCount 0"
        )
    }

    do {
        var tracker = CommandRevealTracker()
        check(!tracker.isRevealing, "CommandRevealTracker debe iniciar con isRevealing en false")

        check(
            tracker.update(commandOnly: false, cursorInMenuBar: true, leftButtonDown: false) == .none,
            "Sin ⌘ solo (por ejemplo ⌘⇧) sobre la barra no debe empezar la guía"
        )
        check(!tracker.isRevealing, "isRevealing debe seguir en false si no es ⌘ solo")

        check(
            tracker.update(commandOnly: true, cursorInMenuBar: false, leftButtonDown: false) == .none,
            "⌘ solo fuera de la barra no debe empezar la guía"
        )
        check(!tracker.isRevealing, "isRevealing debe seguir en false fuera de la barra")

        check(
            tracker.update(commandOnly: true, cursorInMenuBar: true, leftButtonDown: false) == .reveal,
            "⌘ solo con cursor en la barra debe devolver .reveal"
        )
        check(tracker.isRevealing, "isRevealing debe pasar a true tras .reveal")

        check(
            tracker.update(commandOnly: true, cursorInMenuBar: false, leftButtonDown: false) == .none,
            "Salir de la barra manteniendo ⌘ debe mantener la guía con .none"
        )
        check(tracker.isRevealing, "isRevealing debe seguir en true al salir de la barra con ⌘")

        check(
            tracker.mouseUp(commandOnly: true) == .none,
            "mouseUp sin espera pendiente debe devolver .none"
        )

        check(
            tracker.update(commandOnly: false, cursorInMenuBar: false, leftButtonDown: false) == .conceal,
            "Soltar ⌘ sin botón apretado debe devolver .conceal"
        )
        check(!tracker.isRevealing, "isRevealing debe pasar a false tras .conceal")

        check(
            tracker.update(commandOnly: true, cursorInMenuBar: true, leftButtonDown: false) == .reveal,
            "Debe poder volver a revelar después de ocultar"
        )
        check(
            tracker.update(commandOnly: false, cursorInMenuBar: true, leftButtonDown: true) == .waitForMouseUp,
            "Soltar ⌘ con botón izquierdo apretado debe devolver .waitForMouseUp"
        )
        check(tracker.isRevealing, "isRevealing debe seguir en true mientras espera mouseUp")

        check(
            tracker.mouseUp(commandOnly: false) == .conceal,
            "mouseUp sin ⌘ con espera pendiente debe devolver .conceal"
        )
        check(!tracker.isRevealing, "isRevealing debe pasar a false tras completar la espera en mouseUp")
        check(
            tracker.mouseUp(commandOnly: false) == .none,
            "Un segundo mouseUp ya sin espera pendiente debe devolver .none"
        )

        check(
            tracker.update(commandOnly: true, cursorInMenuBar: true, leftButtonDown: false) == .reveal,
            "Debe revelar antes de probar reactivar ⌘ durante arrastre"
        )
        check(
            tracker.update(commandOnly: false, cursorInMenuBar: true, leftButtonDown: true) == .waitForMouseUp,
            "Soltar ⌘ arrastrando debe quedar esperando mouseUp"
        )
        check(
            tracker.mouseUp(commandOnly: true) == .none,
            "Si vuelve a haber ⌘ solo al soltar el botón, mouseUp debe devolver .none y seguir revelando"
        )
        check(tracker.isRevealing, "isRevealing debe seguir en true si volvió ⌘ antes de mouseUp")
        check(
            tracker.mouseUp(commandOnly: false) == .none,
            "La espera debe quedar borrada tras mouseUp con ⌘ solo"
        )

        check(
            tracker.update(commandOnly: false, cursorInMenuBar: true, leftButtonDown: true) == .waitForMouseUp,
            "Soltar ⌘ arrastrando otra vez debe devolver .waitForMouseUp"
        )
        check(
            tracker.update(commandOnly: true, cursorInMenuBar: false, leftButtonDown: true) == .none,
            "Volver a apretar ⌘ antes de soltar el botón debe mantener la guía con .none"
        )
        check(tracker.isRevealing, "isRevealing debe mantenerse en true al volver a apretar ⌘")
        check(
            tracker.mouseUp(commandOnly: true) == .none,
            "mouseUp con ⌘ vuelto a apretar debe devolver .none"
        )

        check(
            tracker.update(commandOnly: false, cursorInMenuBar: true, leftButtonDown: true) == .waitForMouseUp,
            "Prepara estado revelando y esperando antes de reset"
        )
        tracker.reset()
        check(!tracker.isRevealing, "reset debe dejar isRevealing en false")
        check(
            tracker.mouseUp(commandOnly: false) == .none,
            "reset debe borrar cualquier espera pendiente"
        )
    }

    do {
        check(AutoHidePolicy.validSeconds == [5, 10, 30, 60, 0], "validSeconds debe ser [5, 10, 30, 60, 0]")
        check(AutoHidePolicy.defaultSeconds == 10, "defaultSeconds debe ser 10")
        check(AutoHidePolicy.postponeSeconds == 2, "postponeSeconds debe ser 2")

        for valid in AutoHidePolicy.validSeconds {
            check(
                AutoHidePolicy.normalizedSeconds(valid) == valid,
                "normalizedSeconds debe conservar el valor válido \(valid)"
            )
        }
        for invalid in [-1, 7, 3600] {
            check(
                AutoHidePolicy.normalizedSeconds(invalid) == 10,
                "normalizedSeconds debe normalizar el valor inválido \(invalid) a 10"
            )
        }

        check(
            AutoHidePolicy.decide(cursorInMenuBar: false, revealing: false, leftButtonDown: false, menuOpen: false) == .collapse,
            "decide sin motivos para posponer debe devolver .collapse"
        )
        check(
            AutoHidePolicy.decide(cursorInMenuBar: true, revealing: false, leftButtonDown: false, menuOpen: false) == .postpone,
            "decide con cursorInMenuBar debe devolver .postpone"
        )
        check(
            AutoHidePolicy.decide(cursorInMenuBar: false, revealing: true, leftButtonDown: false, menuOpen: false) == .postpone,
            "decide con revealing debe devolver .postpone"
        )
        check(
            AutoHidePolicy.decide(cursorInMenuBar: false, revealing: false, leftButtonDown: true, menuOpen: false) == .postpone,
            "decide con leftButtonDown debe devolver .postpone"
        )
        check(
            AutoHidePolicy.decide(cursorInMenuBar: false, revealing: false, leftButtonDown: false, menuOpen: true) == .postpone,
            "decide con menuOpen debe devolver .postpone"
        )
        check(
            AutoHidePolicy.decide(cursorInMenuBar: true, revealing: true, leftButtonDown: true, menuOpen: true) == .postpone,
            "decide con varios motivos activos debe devolver .postpone"
        )
    }
}
