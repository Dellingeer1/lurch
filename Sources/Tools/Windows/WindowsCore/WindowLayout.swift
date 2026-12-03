import CoreGraphics
import Foundation

/// Acciones geométricas de acomodo de ventana (sección 4 de docs/WINDOWS.md).
public enum WindowAction: String, Sendable, Equatable, Hashable, CaseIterable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case maximize
    case topLeftQuarter
    case topRightQuarter
    case bottomLeftQuarter
    case bottomRightQuarter
}

/// Direcciones cardinales para atajos direccionales y búsqueda de pantalla vecina.
public enum Direction: String, Sendable, Equatable, Hashable, CaseIterable {
    case left
    case right
    case up
    case down

    /// Mitad correspondiente a esta dirección en la pantalla actual.
    public var halfAction: WindowAction {
        switch self {
        case .left:
            return .leftHalf
        case .right:
            return .rightHalf
        case .up:
            return .topHalf
        case .down:
            return .bottomHalf
        }
    }

    /// Mitad opuesta (el borde compartido al cruzar a la pantalla vecina).
    public var oppositeHalfAction: WindowAction {
        switch self {
        case .left:
            return .rightHalf
        case .right:
            return .leftHalf
        case .up:
            return .bottomHalf
        case .down:
            return .topHalf
        }
    }
}

/// Información geométrica de una pantalla en coordenadas de AppKit (origen abajo a la izquierda de la pantalla principal, `y` hacia arriba).
public struct ScreenInfo: Sendable, Equatable, Hashable {
    public let id: UInt32
    public let frame: CGRect
    public let visibleFrame: CGRect

    public init(id: UInt32, frame: CGRect, visibleFrame: CGRect) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// Registro del último acomodo aplicado a una ventana (para la regla de "ya está" y la restauración).
public struct WindowPlacement: Sendable, Equatable {
    public let action: WindowAction
    public let screenID: UInt32
    public let appliedFrame: CGRect

    public init(action: WindowAction, screenID: UInt32, appliedFrame: CGRect) {
        self.action = action
        self.screenID = screenID
        self.appliedFrame = appliedFrame
    }
}

/// Cálculos puros de geometría de ventanas, pantallas, zonas de arrastre y conversión de coordenadas (sección 4 de docs/WINDOWS.md).
public enum WindowLayout {
    /// Tolerancia en puntos para comparar con el último marco aplicado (p. ej. redondeo de Terminal).
    public static let lastPlacementTolerance: CGFloat = 2.0
    /// Tolerancia en puntos por lado para considerar que una ventana ya ocupa una mitad.
    public static let targetFrameTolerance: CGFloat = 10.0
    /// Tolerancia en puntos para detectar bordes compartidos entre pantallas adyacentes.
    public static let sharedEdgeTolerance: CGFloat = 1.0
    /// Distancia máxima al borde físico de pantalla para activar una zona de borde.
    public static let snapEdgeThreshold: CGFloat = 5.0
    /// Distancia máxima al borde perpendicular para activar una zona de esquina.
    public static let snapCornerThreshold: CGFloat = 20.0

    /// Devuelve el cuarto correspondiente a dos direcciones perpendiculares en cualquier orden,
    /// o `nil` si son iguales u opuestas (sección 2.1 de docs/WINDOWS.md).
    public static func quarter(_ a: Direction, _ b: Direction) -> WindowAction? {
        switch (a, b) {
        case (.left, .up), (.up, .left):
            return .topLeftQuarter
        case (.right, .up), (.up, .right):
            return .topRightQuarter
        case (.left, .down), (.down, .left):
            return .bottomLeftQuarter
        case (.right, .down), (.down, .right):
            return .bottomRightQuarter
        default:
            return nil
        }
    }

    /// Calcula el marco destino en coordenadas de AppKit dentro de `visibleFrame`.
    /// Las mitades se redondean a puntos enteros sin huecos ni solapes:
    /// izquierda = `floor(ancho / 2)`, derecha = resto; superior = `floor(alto / 2)`, inferior = resto.
    public static func targetFrame(for action: WindowAction, in visibleFrame: CGRect) -> CGRect {
        let minX = visibleFrame.minX
        let minY = visibleFrame.minY
        let width = visibleFrame.width
        let height = visibleFrame.height

        let leftWidth = floor(width / 2.0)
        let rightWidth = width - leftWidth
        let topHeight = floor(height / 2.0)
        let bottomHeight = height - topHeight

        switch action {
        case .leftHalf:
            return CGRect(x: minX, y: minY, width: leftWidth, height: height)
        case .rightHalf:
            return CGRect(x: minX + leftWidth, y: minY, width: rightWidth, height: height)
        case .topHalf:
            return CGRect(x: minX, y: minY + bottomHeight, width: width, height: topHeight)
        case .bottomHalf:
            return CGRect(x: minX, y: minY, width: width, height: bottomHeight)
        case .maximize:
            return visibleFrame
        case .topLeftQuarter:
            return CGRect(x: minX, y: minY + bottomHeight, width: leftWidth, height: topHeight)
        case .topRightQuarter:
            return CGRect(x: minX + leftWidth, y: minY + bottomHeight, width: rightWidth, height: topHeight)
        case .bottomLeftQuarter:
            return CGRect(x: minX, y: minY, width: leftWidth, height: bottomHeight)
        case .bottomRightQuarter:
            return CGRect(x: minX + leftWidth, y: minY, width: rightWidth, height: bottomHeight)
        }
    }

    /// Devuelve la pantalla con la que más se solapa `windowFrame`; si no se solapa con ninguna, la más cercana a su centro.
    public static func screen(for windowFrame: CGRect, among screens: [ScreenInfo]) -> ScreenInfo? {
        guard !screens.isEmpty else { return nil }

        var bestOverlapScreen: ScreenInfo?
        var bestOverlapArea: CGFloat = 0

        for screen in screens {
            let intersection = windowFrame.intersection(screen.frame)
            if !intersection.isNull {
                let area = intersection.width * intersection.height
                if area > bestOverlapArea {
                    bestOverlapArea = area
                    bestOverlapScreen = screen
                }
            }
        }

        if let bestOverlapScreen {
            return bestOverlapScreen
        }

        let center = CGPoint(x: windowFrame.midX, y: windowFrame.midY)
        return screens.min { lhs, rhs in
            squaredDistance(from: center, to: lhs.frame) < squaredDistance(from: center, to: rhs.frame)
        }
    }

    /// Devuelve la pantalla vecina de `screen` en `direction`.
    /// Gana la candidata con solape perpendicular y menor distancia en el eje; si ninguna se solapa, la de centro más cercano.
    public static func neighbor(
        of screen: ScreenInfo,
        direction: Direction,
        among screens: [ScreenInfo]
    ) -> ScreenInfo? {
        let tolerance = sharedEdgeTolerance
        let candidates = screens.filter { candidate in
            guard candidate.id != screen.id else { return false }
            switch direction {
            case .right:
                return candidate.frame.minX >= screen.frame.maxX - tolerance
            case .left:
                return candidate.frame.maxX <= screen.frame.minX + tolerance
            case .up:
                return candidate.frame.minY >= screen.frame.maxY - tolerance
            case .down:
                return candidate.frame.maxY <= screen.frame.minY + tolerance
            }
        }

        guard !candidates.isEmpty else { return nil }

        let screenCenter = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        let overlapping = candidates.filter { hasPerpendicularOverlap(screen.frame, $0.frame, direction: direction) }

        if !overlapping.isEmpty {
            return overlapping.min { lhs, rhs in
                let distL = axisDistance(from: screen.frame, to: lhs.frame, direction: direction)
                let distR = axisDistance(from: screen.frame, to: rhs.frame, direction: direction)
                if abs(distL - distR) > 0.001 {
                    return distL < distR
                }
                return squaredCenterDistance(screenCenter, lhs.frame) < squaredCenterDistance(screenCenter, rhs.frame)
            }
        }

        return candidates.min { lhs, rhs in
            squaredCenterDistance(screenCenter, lhs.frame) < squaredCenterDistance(screenCenter, rhs.frame)
        }
    }

    /// Resuelve un atajo direccional: acomoda en la mitad indicada o cruza a la mitad opuesta de la pantalla vecina
    /// si la ventana ya ocupa esa mitad (por `lastPlacement` ≤ 2 pt o por tolerancia ≤ 10 pt por lado).
    public static func resolveDirectional(
        direction: Direction,
        windowFrame: CGRect,
        currentScreen: ScreenInfo,
        screens: [ScreenInfo],
        lastPlacement: WindowPlacement?
    ) -> (action: WindowAction, screen: ScreenInfo) {
        let halfAction = direction.halfAction
        let expectedFrame = targetFrame(for: halfAction, in: currentScreen.visibleFrame)

        let matchesLastPlacement: Bool
        if let lastPlacement,
           lastPlacement.action == halfAction,
           lastPlacement.screenID == currentScreen.id {
            matchesLastPlacement = framesMatch(
                windowFrame,
                lastPlacement.appliedFrame,
                tolerance: lastPlacementTolerance
            )
        } else {
            matchesLastPlacement = false
        }

        let matchesTargetFrame = framesMatch(
            windowFrame,
            expectedFrame,
            tolerance: targetFrameTolerance
        )

        if matchesLastPlacement || matchesTargetFrame {
            if let neighborScreen = neighbor(of: currentScreen, direction: direction, among: screens) {
                return (direction.oppositeHalfAction, neighborScreen)
            }
            return (halfAction, currentScreen)
        }

        return (halfAction, currentScreen)
    }

    /// Determina la zona de arrastre bajo `cursor` (en coordenadas de AppKit).
    /// Bordes a ≤ 5 pt, esquinas a ≤ 5 pt de un borde y ≤ 20 pt del perpendicular (gana la esquina).
    /// Los bordes compartidos con otra pantalla (≤ 1 pt) y sus esquinas no cuentan como zonas.
    public static func snapZone(
        cursor: CGPoint,
        screens: [ScreenInfo]
    ) -> (action: WindowAction, screen: ScreenInfo)? {
        guard let screen = screenContaining(point: cursor, among: screens) else {
            return nil
        }

        let frame = screen.frame
        let distLeft = cursor.x - frame.minX
        let distRight = frame.maxX - cursor.x
        let distBottom = cursor.y - frame.minY
        let distTop = frame.maxY - cursor.y

        let leftShared = isEdgeShared(of: screen, direction: .left, among: screens)
        let rightShared = isEdgeShared(of: screen, direction: .right, among: screens)
        let bottomShared = isEdgeShared(of: screen, direction: .down, among: screens)
        let topShared = isEdgeShared(of: screen, direction: .up, among: screens)

        let edge = snapEdgeThreshold
        let corner = snapCornerThreshold

        // Esquinas primero (ganan sobre bordes). Ninguno de los dos bordes de la esquina puede ser compartido.
        if !topShared, !leftShared,
           (distTop <= edge && distLeft <= corner) || (distLeft <= edge && distTop <= corner) {
            return (.topLeftQuarter, screen)
        }
        if !topShared, !rightShared,
           (distTop <= edge && distRight <= corner) || (distRight <= edge && distTop <= corner) {
            return (.topRightQuarter, screen)
        }
        if !bottomShared, !leftShared,
           (distBottom <= edge && distLeft <= corner) || (distLeft <= edge && distBottom <= corner) {
            return (.bottomLeftQuarter, screen)
        }
        if !bottomShared, !rightShared,
           (distBottom <= edge && distRight <= corner) || (distRight <= edge && distBottom <= corner) {
            return (.bottomRightQuarter, screen)
        }

        // Bordes no compartidos.
        if !leftShared, distLeft <= edge {
            return (.leftHalf, screen)
        }
        if !rightShared, distRight <= edge {
            return (.rightHalf, screen)
        }
        if !topShared, distTop <= edge {
            return (.topHalf, screen)
        }
        if !bottomShared, distBottom <= edge {
            return (.bottomHalf, screen)
        }

        return nil
    }

    /// Compara dos rectángulos comprobando que los cuatro lados difieran como mucho en `tolerance` pt.
    public static func framesMatch(_ a: CGRect, _ b: CGRect, tolerance: CGFloat) -> Bool {
        abs(a.minX - b.minX) <= tolerance &&
        abs(a.minY - b.minY) <= tolerance &&
        abs(a.maxX - b.maxX) <= tolerance &&
        abs(a.maxY - b.maxY) <= tolerance
    }

    /// Desplaza `frame` lo mínimo posible, sin cambiar su tamaño, para que quede dentro de `visibleFrame` (sección 6 de docs/WINDOWS.md).
    /// Si es más ancho que `visibleFrame`, se alinea a la izquierda (`minX`); si es más alto, se alinea arriba (`maxY`).
    public static func fitInside(_ frame: CGRect, visibleFrame: CGRect) -> CGRect {
        let fittedX: CGFloat
        if frame.width >= visibleFrame.width {
            fittedX = visibleFrame.minX
        } else if frame.minX < visibleFrame.minX {
            fittedX = visibleFrame.minX
        } else if frame.maxX > visibleFrame.maxX {
            fittedX = visibleFrame.maxX - frame.width
        } else {
            fittedX = frame.minX
        }

        let fittedY: CGFloat
        if frame.height >= visibleFrame.height {
            fittedY = visibleFrame.maxY - frame.height
        } else if frame.maxY > visibleFrame.maxY {
            fittedY = visibleFrame.maxY - frame.height
        } else if frame.minY < visibleFrame.minY {
            fittedY = visibleFrame.minY
        } else {
            fittedY = frame.minY
        }

        return CGRect(origin: CGPoint(x: fittedX, y: fittedY), size: frame.size)
    }

    /// Devuelve la altura de la pantalla principal (`frame.origin == .zero`).
    public static func primaryScreenHeight(from screens: [ScreenInfo]) -> CGFloat? {
        screens.first(where: { $0.frame.origin == .zero })?.frame.height ?? screens.first?.frame.height
    }

    /// Convierte un rectángulo de AppKit (origen abajo-izquierda, `y` hacia arriba)
    /// a coordenadas de Accesibilidad (origen arriba-izquierda de la pantalla principal, `y` hacia abajo).
    public static func toAccessibility(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX,
            y: primaryScreenHeight - (rect.minY + rect.height),
            width: rect.width,
            height: rect.height
        )
    }

    /// Convierte un rectángulo de coordenadas de Accesibilidad a coordenadas de AppKit.
    public static func fromAccessibility(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX,
            y: primaryScreenHeight - (rect.minY + rect.height),
            width: rect.width,
            height: rect.height
        )
    }

    /// Convierte un punto de AppKit a coordenadas de Accesibilidad.
    public static func toAccessibilityPoint(_ point: CGPoint, primaryScreenHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryScreenHeight - point.y)
    }

    // MARK: - Auxiliares privados

    private static func screenContaining(point: CGPoint, among screens: [ScreenInfo]) -> ScreenInfo? {
        if let direct = screens.first(where: { $0.frame.contains(point) }) {
            return direct
        }
        // El cursor en el borde físico derecho/superior puede quedar exactamente en `maxX` o `maxY`.
        return screens.first { screen in
            point.x >= screen.frame.minX &&
            point.x <= screen.frame.maxX &&
            point.y >= screen.frame.minY &&
            point.y <= screen.frame.maxY
        }
    }

    private static func isEdgeShared(
        of screen: ScreenInfo,
        direction: Direction,
        among screens: [ScreenInfo]
    ) -> Bool {
        let tolerance = sharedEdgeTolerance
        return screens.contains { other in
            guard other.id != screen.id else { return false }
            guard hasPerpendicularOverlap(screen.frame, other.frame, direction: direction) else {
                return false
            }
            switch direction {
            case .left:
                return abs(other.frame.maxX - screen.frame.minX) <= tolerance
            case .right:
                return abs(other.frame.minX - screen.frame.maxX) <= tolerance
            case .up:
                return abs(other.frame.minY - screen.frame.maxY) <= tolerance
            case .down:
                return abs(other.frame.maxY - screen.frame.minY) <= tolerance
            }
        }
    }

    private static func hasPerpendicularOverlap(_ a: CGRect, _ b: CGRect, direction: Direction) -> Bool {
        switch direction {
        case .left, .right:
            return min(a.maxY, b.maxY) > max(a.minY, b.minY)
        case .up, .down:
            return min(a.maxX, b.maxX) > max(a.minX, b.minX)
        }
    }

    private static func axisDistance(from a: CGRect, to b: CGRect, direction: Direction) -> CGFloat {
        switch direction {
        case .right:
            return max(0, b.minX - a.maxX)
        case .left:
            return max(0, a.minX - b.maxX)
        case .up:
            return max(0, b.minY - a.maxY)
        case .down:
            return max(0, a.minY - b.maxY)
        }
    }

    private static func squaredDistance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let clampedX = min(max(point.x, rect.minX), rect.maxX)
        let clampedY = min(max(point.y, rect.minY), rect.maxY)
        let dx = point.x - clampedX
        let dy = point.y - clampedY
        return dx * dx + dy * dy
    }

    private static func squaredCenterDistance(_ point: CGPoint, _ rect: CGRect) -> CGFloat {
        let dx = point.x - rect.midX
        let dy = point.y - rect.midY
        return dx * dx + dy * dy
    }
}
