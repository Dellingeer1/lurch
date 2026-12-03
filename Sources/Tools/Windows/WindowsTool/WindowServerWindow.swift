import AppKit
import CoreGraphics
import SharedKit
import WindowsCore

/// Consultas al servidor de ventanas (`CGWindowListCopyWindowInfo`) para detectar arrastres sin preguntar a las apps (sección 3 de docs/WINDOWS.md).
@MainActor
struct WindowServerWindow {
    let windowNumber: Int
    let pid: pid_t
    /// Límites en coordenadas del servidor de ventanas (origen arriba-izquierda, iguales a Accesibilidad).
    let bounds: CGRect
    let appName: String

    /// Devuelve la primera ventana visible en pantalla (de adelante hacia atrás) con `layer == 0`, `alpha > 0`,
    /// dueño distinto de Spotlight Light y límites que contengan `appKitPoint`.
    static func topWindow(
        atAppKitPoint appKitPoint: CGPoint,
        primaryScreenHeight: CGFloat
    ) -> WindowServerWindow? {
        let serverPoint = WindowLayout.toAccessibilityPoint(
            appKitPoint,
            primaryScreenHeight: primaryScreenHeight
        )
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier ?? logSubsystem

        let layerKey = kCGWindowLayer as String
        let alphaKey = kCGWindowAlpha as String
        let ownerPIDKey = kCGWindowOwnerPID as String
        let ownerNameKey = kCGWindowOwnerName as String
        let boundsKey = kCGWindowBounds as String
        let numberKey = kCGWindowNumber as String

        for entry in rawList {
            guard let layer = (entry[layerKey] as? NSNumber)?.intValue, layer == 0 else {
                continue
            }
            guard let alpha = (entry[alphaKey] as? NSNumber)?.doubleValue, alpha > 0 else {
                continue
            }
            guard let pid = (entry[ownerPIDKey] as? NSNumber)?.int32Value, pid != 0 else {
                continue
            }
            if pid == ownPID {
                continue
            }
            if let runningApp = NSRunningApplication(processIdentifier: pid),
               runningApp.bundleIdentifier == ownBundleID {
                continue
            }
            guard let number = (entry[numberKey] as? NSNumber)?.intValue,
                  let boundsDict = entry[boundsKey] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.contains(serverPoint) else {
                continue
            }

            let appName = (entry[ownerNameKey] as? String)
                ?? NSRunningApplication(processIdentifier: pid)?.localizedName
                ?? "pid \(pid)"

            return WindowServerWindow(
                windowNumber: number,
                pid: pid,
                bounds: bounds,
                appName: appName
            )
        }

        return nil
    }

    /// Consulta únicamente los límites actuales de `windowNumber` (en coordenadas arriba-izquierda).
    static func currentBounds(forWindowNumber windowNumber: Int) -> CGRect? {
        guard let rawList = CGWindowListCopyWindowInfo(
            .optionIncludingWindow,
            CGWindowID(windowNumber)
        ) as? [[String: Any]],
              let entry = rawList.first,
              let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
            return nil
        }
        return bounds
    }
}
