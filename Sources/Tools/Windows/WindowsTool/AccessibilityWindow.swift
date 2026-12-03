import AppKit
import ApplicationServices
import os
import SharedKit
import WindowsCore

/// Resultado de la resolución única de Accesibilidad al confirmar un movimiento por arrastre (sección 3 de docs/WINDOWS.md).
@MainActor
enum AXDragResolution {
    case byPosition(AccessibilityWindow)
    case byWindowList(AccessibilityWindow)
    case invalid(reason: String)
    case notFound
}

/// Envoltorio de una ventana de macOS vía API de Accesibilidad (`AXUIElement`), secciones 2, 3 y 6 de docs/WINDOWS.md.
@MainActor
struct AccessibilityWindow {
    private static let messagingTimeout: Float = 0.5
    private static let maxParentDepth = 32
    private static let dragSizeMatchTolerance: CGFloat = 2.0

    private enum AXKey {
        static let focusedWindow = "AXFocusedWindow"
        static let windows = "AXWindows"
        static let position = "AXPosition"
        static let size = "AXSize"
        static let role = "AXRole"
        static let subrole = "AXSubrole"
        static let fullScreen = "AXFullScreen"
        static let enhancedUserInterface = "AXEnhancedUserInterface"
        static let window = "AXWindow"
        static let parent = "AXParent"

        static let windowRole = "AXWindow"
        static let systemDialogSubrole = "AXSystemDialog"
        static let floatingWindowSubrole = "AXFloatingWindow"
    }

    let element: AXUIElement
    let appElement: AXUIElement
    let pid: pid_t
    let appName: String

    /// Snapshot actual de pantallas en coordenadas de AppKit.
    static func currentScreens() -> [ScreenInfo] {
        NSScreen.screens.compactMap { screen in
            guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            return ScreenInfo(
                id: screenNumber.uint32Value,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame
            )
        }
    }

    /// Obtiene la ventana enfocada de la app activa aplicando las exclusiones de la sección 2.
    static func focusedWindow(logger: Logger) -> AccessibilityWindow? {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            logger.info("Sin app activa; omitiendo acción de ventana")
            return nil
        }

        if isOwnApplication(pid: frontApp.processIdentifier, bundleIdentifier: frontApp.bundleIdentifier) {
            logger.info("La app activa es Spotlight Light; omitiendo acción de ventana")
            return nil
        }

        let pid = frontApp.processIdentifier
        let appName = frontApp.localizedName ?? "pid \(pid)"
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)

        guard let windowElement = copyAXElementAttribute(AXKey.focusedWindow, of: appElement) else {
            logger.info("Sin ventana enfocada en \(appName, privacy: .public); omitiendo acción")
            return nil
        }
        AXUIElementSetMessagingTimeout(windowElement, messagingTimeout)

        if let invalidReason = validationFailureReason(for: windowElement) {
            logger.info("Ventana de \(appName, privacy: .public) ignorada: \(invalidReason, privacy: .public)")
            return nil
        }

        return AccessibilityWindow(
            element: windowElement,
            appElement: appElement,
            pid: pid,
            appName: appName
        )
    }

    /// Resuelve una sola vez el `AXUIElement` correspondiente a una ventana cuyo movimiento ya confirmó el servidor (sección 3, paso 4).
    /// 1) Prueba `AXUIElementCopyElementAtPosition` en el cursor actual (mismo pid y tamaño ≤ 2 pt del servidor).
    /// 2) Si no coincide, busca en `kAXWindowsAttribute` de la app la de igual tamaño (≤ 2 pt) y posición más cercana.
    /// 3) Valida rol, subrol, pantalla completa y que no sea Spotlight Light.
    static func resolveForDrag(
        pid: pid_t,
        serverBounds: CGRect,
        cursorAppKitPoint: CGPoint,
        primaryScreenHeight: CGFloat,
        appName: String
    ) -> AXDragResolution {
        let runningApp = NSRunningApplication(processIdentifier: pid)
        if isOwnApplication(pid: pid, bundleIdentifier: runningApp?.bundleIdentifier) {
            return .invalid(reason: "pertenece a Spotlight Light")
        }

        let resolvedAppName = runningApp?.localizedName ?? appName
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)

        // Intento 1: AXUIElementCopyElementAtPosition en el cursor actual.
        let axPoint = WindowLayout.toAccessibilityPoint(cursorAppKitPoint, primaryScreenHeight: primaryScreenHeight)
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, messagingTimeout)

        var hitRef: AXUIElement?
        if AXUIElementCopyElementAtPosition(systemWide, Float(axPoint.x), Float(axPoint.y), &hitRef) == .success,
           let hitElement = hitRef,
           let candidateWindow = resolveEnclosingWindow(from: hitElement) {
            var hitPID: pid_t = 0
            if AXUIElementGetPid(candidateWindow, &hitPID) == .success, hitPID == pid {
                AXUIElementSetMessagingTimeout(candidateWindow, messagingTimeout)
                if let size = copySizeAttribute(AXKey.size, of: candidateWindow),
                   sizesMatch(size, serverBounds.size, tolerance: dragSizeMatchTolerance) {
                    if let reason = validationFailureReason(for: candidateWindow) {
                        return .invalid(reason: reason)
                    }
                    let window = AccessibilityWindow(
                        element: candidateWindow,
                        appElement: appElement,
                        pid: pid,
                        appName: resolvedAppName
                    )
                    return .byPosition(window)
                }
            }
        }

        // Intento 2: lista kAXWindowsAttribute de la app, igual tamaño (≤ 2 pt) y posición más cercana.
        let appWindows = copyAXElementArrayAttribute(AXKey.windows, of: appElement)
        var bestMatch: (element: AXUIElement, distance: CGFloat)?

        for candidate in appWindows {
            AXUIElementSetMessagingTimeout(candidate, messagingTimeout)
            guard let size = copySizeAttribute(AXKey.size, of: candidate),
                  sizesMatch(size, serverBounds.size, tolerance: dragSizeMatchTolerance),
                  let position = copyPointAttribute(AXKey.position, of: candidate) else {
                continue
            }
            let distance = hypot(position.x - serverBounds.origin.x, position.y - serverBounds.origin.y)
            if let currentBest = bestMatch {
                if distance < currentBest.distance {
                    bestMatch = (candidate, distance)
                }
            } else {
                bestMatch = (candidate, distance)
            }
        }

        guard let matchedElement = bestMatch?.element else {
            return .notFound
        }

        if let reason = validationFailureReason(for: matchedElement) {
            return .invalid(reason: reason)
        }

        let window = AccessibilityWindow(
            element: matchedElement,
            appElement: appElement,
            pid: pid,
            appName: resolvedAppName
        )
        return .byWindowList(window)
    }

    /// Lee el marco actual de la ventana en coordenadas de AppKit.
    func readFrame(primaryScreenHeight: CGFloat) -> CGRect? {
        guard let position = Self.copyPointAttribute(AXKey.position, of: element),
              let size = Self.copySizeAttribute(AXKey.size, of: element) else {
            return nil
        }
        let axRect = CGRect(origin: position, size: size)
        return WindowLayout.fromAccessibility(axRect, primaryScreenHeight: primaryScreenHeight)
    }

    /// Aplica un marco destino en coordenadas de AppKit según la sección 6:
    /// desactiva temporalmente `AXEnhancedUserInterface`, aplica tamaño → posición → tamaño, lee el marco real
    /// y, si se indica `visibleFrame` y el marco real sobresale (> 1 pt), lo desplaza dentro con una sola llamada a posición.
    func applyFrame(
        _ targetAppKitFrame: CGRect,
        fittingIn visibleFrame: CGRect? = nil,
        primaryScreenHeight: CGFloat
    ) -> CGRect? {
        let axRect = WindowLayout.toAccessibility(targetAppKitFrame, primaryScreenHeight: primaryScreenHeight)

        let hadEnhancedUI = Self.copyBoolAttribute(AXKey.enhancedUserInterface, of: appElement) == true
        if hadEnhancedUI {
            _ = AXUIElementSetAttributeValue(appElement, AXKey.enhancedUserInterface as CFString, kCFBooleanFalse)
        }
        defer {
            if hadEnhancedUI {
                _ = AXUIElementSetAttributeValue(appElement, AXKey.enhancedUserInterface as CFString, kCFBooleanTrue)
            }
        }

        _ = setSizeAttribute(axRect.size, on: element)
        _ = setPointAttribute(axRect.origin, on: element)
        _ = setSizeAttribute(axRect.size, on: element)

        guard let actualFrame = readFrame(primaryScreenHeight: primaryScreenHeight) else {
            return nil
        }

        if let visibleFrame {
            let fitted = WindowLayout.fitInside(actualFrame, visibleFrame: visibleFrame)
            let needsPositionFix = abs(fitted.origin.x - actualFrame.origin.x) > 1.0
                || abs(fitted.origin.y - actualFrame.origin.y) > 1.0
            if needsPositionFix {
                let fittedAX = WindowLayout.toAccessibility(fitted, primaryScreenHeight: primaryScreenHeight)
                _ = setPointAttribute(fittedAX.origin, on: element)
                return readFrame(primaryScreenHeight: primaryScreenHeight) ?? fitted
            }
        }

        return actualFrame
    }

    // MARK: - Auxiliares privados

    private static func isOwnApplication(pid: pid_t, bundleIdentifier: String?) -> Bool {
        if pid == ProcessInfo.processInfo.processIdentifier {
            return true
        }
        if let bundleIdentifier, bundleIdentifier == (Bundle.main.bundleIdentifier ?? logSubsystem) {
            return true
        }
        return false
    }

    private static func sizesMatch(_ lhs: CGSize, _ rhs: CGSize, tolerance: CGFloat) -> Bool {
        abs(lhs.width - rhs.width) <= tolerance && abs(lhs.height - rhs.height) <= tolerance
    }

    private static func resolveEnclosingWindow(from hitElement: AXUIElement) -> AXUIElement? {
        if copyStringAttribute(AXKey.role, of: hitElement) == AXKey.windowRole {
            return hitElement
        }
        if let directWindow = copyAXElementAttribute(AXKey.window, of: hitElement),
           copyStringAttribute(AXKey.role, of: directWindow) == AXKey.windowRole {
            return directWindow
        }

        var current = hitElement
        for _ in 0..<maxParentDepth {
            guard let parent = copyAXElementAttribute(AXKey.parent, of: current) else {
                return nil
            }
            if copyStringAttribute(AXKey.role, of: parent) == AXKey.windowRole {
                return parent
            }
            current = parent
        }
        return nil
    }

    private static func validationFailureReason(for windowElement: AXUIElement) -> String? {
        let role = copyStringAttribute(AXKey.role, of: windowElement)
        guard role == AXKey.windowRole else {
            return "rol \(role ?? "nil")"
        }

        if let subrole = copyStringAttribute(AXKey.subrole, of: windowElement),
           subrole == AXKey.systemDialogSubrole || subrole == AXKey.floatingWindowSubrole {
            return "subrol \(subrole)"
        }

        if copyBoolAttribute(AXKey.fullScreen, of: windowElement) == true {
            return "pantalla completa nativa"
        }

        return nil
    }

    private static func copyAXElementAttribute(_ attribute: String, of element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func copyAXElementArrayAttribute(_ attribute: String, of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let array = value as? [AnyObject] else {
            return []
        }
        let axTypeID = AXUIElementGetTypeID()
        return array.compactMap { item in
            guard CFGetTypeID(item) == axTypeID else { return nil }
            return unsafeDowncast(item, to: AXUIElement.self)
        }
    }

    private static func copyStringAttribute(_ attribute: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private static func copyBoolAttribute(_ attribute: String, of element: AXUIElement) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let number = value as? NSNumber else {
            return nil
        }
        return number.boolValue
    }

    private static func copyPointAttribute(_ attribute: String, of element: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var point = CGPoint.zero
        guard AXValueGetValue(axValue, .cgPoint, &point) else {
            return nil
        }
        return point
    }

    private static func copySizeAttribute(_ attribute: String, of element: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        let axValue = unsafeDowncast(value, to: AXValue.self)
        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else {
            return nil
        }
        return size
    }

    private func setPointAttribute(_ point: CGPoint, on element: AXUIElement) -> Bool {
        var mutablePoint = point
        guard let axValue = AXValueCreate(.cgPoint, &mutablePoint) else {
            return false
        }
        return AXUIElementSetAttributeValue(element, AXKey.position as CFString, axValue) == .success
    }

    private func setSizeAttribute(_ size: CGSize, on element: AXUIElement) -> Bool {
        var mutableSize = size
        guard let axValue = AXValueCreate(.cgSize, &mutableSize) else {
            return false
        }
        return AXUIElementSetAttributeValue(element, AXKey.size as CFString, axValue) == .success
    }
}
