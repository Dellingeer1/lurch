import ApplicationServices
import CoreGraphics
import WindowsCore

/// Registro en memoria de los últimos acomodos y marcos originales para restaurar con ⌃⌥⌫ (sección 5 de docs/WINDOWS.md).
@MainActor
final class PlacementRegistry {
    private static let maxRecords = 50

    private struct Record {
        let windowElement: AXUIElement
        let pid: pid_t
        let restoreFrame: CGRect
        var lastPlacement: WindowPlacement
    }

    private var records: [Record] = []

    /// Devuelve el último acomodo registrado para la ventana, si existe.
    func lastPlacement(for windowElement: AXUIElement, pid: pid_t) -> WindowPlacement? {
        guard let index = indexOf(windowElement: windowElement, pid: pid) else {
            return nil
        }
        return records[index].lastPlacement
    }

    /// Registra un acomodo nuevo conservando el `restoreFrame` original si la ventana seguía en `lastPlacement` (≤ 2 pt).
    func recordPlacement(
        windowElement: AXUIElement,
        pid: pid_t,
        frameBefore: CGRect,
        action: WindowAction,
        screenID: UInt32,
        appliedFrame: CGRect
    ) {
        let newPlacement = WindowPlacement(
            action: action,
            screenID: screenID,
            appliedFrame: appliedFrame
        )

        let restoreFrame: CGRect
        if let existingIndex = indexOf(windowElement: windowElement, pid: pid) {
            let existing = records.remove(at: existingIndex)
            if WindowLayout.framesMatch(
                frameBefore,
                existing.lastPlacement.appliedFrame,
                tolerance: WindowLayout.lastPlacementTolerance
            ) {
                restoreFrame = existing.restoreFrame
            } else {
                restoreFrame = frameBefore
            }
        } else {
            restoreFrame = frameBefore
        }

        records.append(
            Record(
                windowElement: windowElement,
                pid: pid,
                restoreFrame: restoreFrame,
                lastPlacement: newPlacement
            )
        )

        if records.count > Self.maxRecords {
            records.removeFirst(records.count - Self.maxRecords)
        }
    }

    /// Extrae y borra el `restoreFrame` guardado para restaurar la ventana con ⌃⌥⌫.
    func popRestoreFrame(for windowElement: AXUIElement, pid: pid_t) -> CGRect? {
        guard let index = indexOf(windowElement: windowElement, pid: pid) else {
            return nil
        }
        return records.remove(at: index).restoreFrame
    }

    /// Limpia todos los registros en memoria.
    func removeAll() {
        records.removeAll()
    }

    private func indexOf(windowElement: AXUIElement, pid: pid_t) -> Int? {
        records.firstIndex { record in
            record.pid == pid && CFEqual(record.windowElement, windowElement)
        }
    }
}
