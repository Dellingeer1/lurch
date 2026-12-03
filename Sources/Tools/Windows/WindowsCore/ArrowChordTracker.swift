import Foundation

/// Rastrea flechas mantenidas para combinar dos flechas perpendiculares en cuartos (sección 2.1 de docs/WINDOWS.md).
public struct ArrowChordTracker: Sendable, Equatable {
    /// Una repetición de la misma flecha dentro de este intervalo se ignora (auto-repeat de Carbon).
    public static let repeatIgnoreInterval: TimeInterval = 1.0
    /// Ventana máxima desde la última señal de la pareja perpendicular para combinar en un cuarto.
    public static let partnerActiveWindow: TimeInterval = 5.0

    public enum Decision: Sendable, Equatable {
        case ignoreRepeat
        case single
        case quarter(WindowAction, anchorScreenID: UInt32?)
    }

    private struct HeldArrow: Sendable, Equatable {
        var lastSeenTime: TimeInterval
        var anchorScreenID: UInt32?
    }

    private var held: [Direction: HeldArrow] = [:]

    public init() {}

    /// Procesa la pulsación de una flecha en el instante `time`, recibiendo la pantalla de la ventana antes de actuar.
    public mutating func press(
        _ direction: Direction,
        at time: TimeInterval,
        screenIDBefore: UInt32?
    ) -> Decision {
        // Repetición de una flecha ya apretada hace < 1 s: ignorar y refrescar su hora.
        if var existing = held[direction], time - existing.lastSeenTime < Self.repeatIgnoreInterval {
            existing.lastSeenTime = time
            held[direction] = existing
            return .ignoreRepeat
        }

        // Buscar la pareja perpendicular vigente (última señal hace ≤ 5 s); si hay dos, gana la más reciente.
        var bestPartner: (direction: Direction, arrow: HeldArrow, action: WindowAction)?
        for (otherDirection, otherArrow) in held {
            guard let action = WindowLayout.quarter(otherDirection, direction) else {
                continue
            }
            guard time - otherArrow.lastSeenTime <= Self.partnerActiveWindow else {
                continue
            }
            if let currentBest = bestPartner {
                if otherArrow.lastSeenTime > currentBest.arrow.lastSeenTime {
                    bestPartner = (otherDirection, otherArrow, action)
                }
            } else {
                bestPartner = (otherDirection, otherArrow, action)
            }
        }

        if let partner = bestPartner {
            let anchor = partner.arrow.anchorScreenID
            held[direction] = HeldArrow(lastSeenTime: time, anchorScreenID: anchor)
            return .quarter(partner.action, anchorScreenID: anchor)
        }

        held[direction] = HeldArrow(lastSeenTime: time, anchorScreenID: screenIDBefore)
        return .single
    }

    /// Registra la liberación de una flecha.
    public mutating func release(_ direction: Direction) {
        held.removeValue(forKey: direction)
    }

    /// Limpia todo el estado acumulado.
    public mutating func reset() {
        held.removeAll()
    }
}
