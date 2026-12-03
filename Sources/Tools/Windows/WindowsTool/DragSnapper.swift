import AppKit
import CoreGraphics
import os
import SharedKit
import WindowsCore

/// Detecta el arrastre de ventanas a bordes o esquinas usando el servidor de ventanas (`CGWindowListCopyWindowInfo`)
/// y una sola resolución de Accesibilidad al confirmar el movimiento (sección 3 de docs/WINDOWS.md).
@MainActor
final class DragSnapper {
    private static let probeIntervalSeconds: CFAbsoluteTime = 0.05
    private static let moveConfirmDistance: CGFloat = 2.0
    private static let sizeUnchangedTolerance: CGFloat = 0.5
    private static let maxNonMoveCursorDistance: CGFloat = 30.0

    private enum State {
        case idle
        case mouseDown(startLocation: CGPoint)
        case probing(
            startLocation: CGPoint,
            serverWindow: WindowServerWindow,
            lastProbeTime: CFAbsoluteTime
        )
        case movingWindow(
            window: AccessibilityWindow,
            windowNumber: Int,
            initialAppKitFrame: CGRect,
            activeZone: (action: WindowAction, screen: ScreenInfo)?
        )
        case ignored(reason: String)

        var debugSummary: String {
            switch self {
            case .idle:
                return "inactivo"
            case .mouseDown:
                return "mouseDown (sin arrastre)"
            case .probing:
                return "sondeo sin movimiento confirmado"
            case .movingWindow(_, _, _, let zone):
                return zone != nil ? "movimiento en zona" : "movimiento fuera de zona"
            case .ignored(let reason):
                return "ignorado (\(reason))"
            }
        }
    }

    var onSnap: ((AccessibilityWindow, WindowAction, ScreenInfo, CGRect) -> Void)?

    private let previewPanel: SnapPreviewPanel
    private let logger: Logger
    private let debugMode: Bool
    private var monitor: Any?
    private var state: State = .idle
    private var dragEventCount = 0

    init(previewPanel: SnapPreviewPanel, logger: Logger, debugMode: Bool) {
        self.previewPanel = previewPanel
        self.logger = logger
        self.debugMode = debugMode
    }

    /// Instala el monitor global de eventos de mouse (`.leftMouseDown`, `.leftMouseDragged`, `.leftMouseUp`).
    func start() {
        stop()
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handle(event)
            }
        }
        if monitor != nil {
            logger.info("Monitor de arrastre instalado")
        } else {
            logger.error("No se pudo instalar el monitor global de arrastre")
        }
    }

    /// Quita el monitor global y oculta cualquier vista previa activa.
    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        state = .idle
        dragEventCount = 0
        previewPanel.hide()
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            handleMouseDown()
        case .leftMouseDragged:
            handleMouseDragged()
        case .leftMouseUp:
            handleMouseUp()
        default:
            break
        }
    }

    private func handleMouseDown() {
        // Paso 1: solo guardar la posición y reiniciar el contador; cero consultas (sección 3 y 8).
        previewPanel.hide()
        dragEventCount = 0
        state = .mouseDown(startLocation: NSEvent.mouseLocation)
    }

    private func handleMouseDragged() {
        dragEventCount += 1

        // El arrastre sin permiso de Accesibilidad se ignora en silencio, sin diálogo (sección 7).
        guard AccessibilityPermission.isTrusted else {
            if case .ignored = state {
                return
            }
            state = .ignored(reason: "sin permiso de Accesibilidad")
            return
        }

        switch state {
        case .idle, .ignored:
            return

        case .mouseDown(let startLocation):
            // Paso 2: consultar al servidor de ventanas sin llamar a Accesibilidad.
            let screens = AccessibilityWindow.currentScreens()
            guard let primaryHeight = WindowLayout.primaryScreenHeight(from: screens),
                  let serverWindow = WindowServerWindow.topWindow(
                    atAppKitPoint: startLocation,
                    primaryScreenHeight: primaryHeight
                  ) else {
                ignoreDrag(reason: "ventana no encontrada en servidor")
                return
            }

            if debugMode {
                logger.info(
                    "Arrastre: ventana encontrada (\(serverWindow.appName, privacy: .public), #\(serverWindow.windowNumber))"
                )
            }

            state = .probing(
                startLocation: startLocation,
                serverWindow: serverWindow,
                lastProbeTime: CFAbsoluteTimeGetCurrent()
            )

        case .probing(let startLocation, let serverWindow, let lastProbeTime):
            // Paso 3: leer solo los límites de esa ventana como mucho cada 50 ms.
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastProbeTime >= Self.probeIntervalSeconds else {
                return
            }

            guard let currentBounds = WindowServerWindow.currentBounds(forWindowNumber: serverWindow.windowNumber) else {
                ignoreDrag(reason: "ventana desapareció de la lista")
                return
            }

            let sizeChanged = abs(currentBounds.width - serverWindow.bounds.width) > Self.sizeUnchangedTolerance
                || abs(currentBounds.height - serverWindow.bounds.height) > Self.sizeUnchangedTolerance
            if sizeChanged {
                ignoreDrag(reason: "cambio de tamaño")
                return
            }

            let movedDistance = hypot(
                currentBounds.origin.x - serverWindow.bounds.origin.x,
                currentBounds.origin.y - serverWindow.bounds.origin.y
            )
            if movedDistance > Self.moveConfirmDistance {
                if debugMode {
                    logger.info(
                        "Arrastre: movimiento confirmado (\(serverWindow.appName, privacy: .public), #\(serverWindow.windowNumber))"
                    )
                }

                // Paso 4: una sola resolución de Accesibilidad al confirmar el movimiento.
                let screens = AccessibilityWindow.currentScreens()
                guard let primaryHeight = WindowLayout.primaryScreenHeight(from: screens) else {
                    ignoreDrag(reason: "sin pantalla principal")
                    return
                }

                let cursor = NSEvent.mouseLocation
                let resolution = AccessibilityWindow.resolveForDrag(
                    pid: serverWindow.pid,
                    serverBounds: currentBounds,
                    cursorAppKitPoint: cursor,
                    primaryScreenHeight: primaryHeight,
                    appName: serverWindow.appName
                )

                let resolvedWindow: AccessibilityWindow
                switch resolution {
                case .byPosition(let window):
                    if debugMode {
                        logger.info("Arrastre: resolución AX por posición (\(window.appName, privacy: .public))")
                    }
                    resolvedWindow = window
                case .byWindowList(let window):
                    if debugMode {
                        logger.info("Arrastre: resolución AX por lista (\(window.appName, privacy: .public))")
                    }
                    resolvedWindow = window
                case .invalid(let reason):
                    if debugMode {
                        logger.info("Arrastre: resolución AX descartada (\(reason, privacy: .public))")
                    }
                    ignoreDrag(reason: "ventana AX inválida (\(reason))", logTransition: false)
                    return
                case .notFound:
                    if debugMode {
                        logger.info(
                            "Arrastre: resolución AX sin coincidencia (\(serverWindow.appName, privacy: .public), #\(serverWindow.windowNumber))"
                        )
                    }
                    ignoreDrag(reason: "resolución AX sin coincidencia", logTransition: false)
                    return
                }

                let initialAppKitFrame = WindowLayout.fromAccessibility(
                    serverWindow.bounds,
                    primaryScreenHeight: primaryHeight
                )
                state = .movingWindow(
                    window: resolvedWindow,
                    windowNumber: serverWindow.windowNumber,
                    initialAppKitFrame: initialAppKitFrame,
                    activeZone: nil
                )
                updateSnapPreview(cursor: cursor, screens: screens)
                return
            }

            let cursor = NSEvent.mouseLocation
            let cursorDistance = hypot(cursor.x - startLocation.x, cursor.y - startLocation.y)
            if cursorDistance > Self.maxNonMoveCursorDistance {
                ignoreDrag(reason: "cursor > 30 pt sin movimiento de ventana")
                return
            }

            state = .probing(
                startLocation: startLocation,
                serverWindow: serverWindow,
                lastProbeTime: now
            )

        case .movingWindow:
            // Una vez resuelta la ventana, no hay más consultas al servidor ni a AX hasta soltar.
            let screens = AccessibilityWindow.currentScreens()
            updateSnapPreview(cursor: NSEvent.mouseLocation, screens: screens)
        }
    }

    private func handleMouseUp() {
        let previousState = state
        let draggedEvents = dragEventCount
        state = .idle
        dragEventCount = 0
        previewPanel.hide()

        if case .idle = previousState {
            return
        }

        var appliedAction: String?
        if case let .movingWindow(window, _, initialAppKitFrame, .some((action, screen))) = previousState {
            onSnap?(window, action, screen, initialAppKitFrame)
            appliedAction = "\(action.rawValue) (pantalla \(screen.id))"
        }

        if debugMode {
            let finalState = previousState.debugSummary
            let actionText = appliedAction ?? "ninguna"
            logger.info(
                "Arrastre finalizado: dragged=\(draggedEvents), estado=\(finalState, privacy: .public), acción=\(actionText, privacy: .public)"
            )
        }
    }

    private func ignoreDrag(reason: String, logTransition: Bool = true) {
        state = .ignored(reason: reason)
        if debugMode && logTransition {
            logger.info("Arrastre ignorado: \(reason, privacy: .public)")
        }
    }

    private func updateSnapPreview(cursor: CGPoint, screens: [ScreenInfo]) {
        guard case let .movingWindow(window, windowNumber, initialAppKitFrame, previousZone) = state else {
            return
        }

        let newZone = WindowLayout.snapZone(cursor: cursor, screens: screens)

        if let newZone {
            let changed = previousZone?.action != newZone.action || previousZone?.screen.id != newZone.screen.id
            if changed {
                state = .movingWindow(
                    window: window,
                    windowNumber: windowNumber,
                    initialAppKitFrame: initialAppKitFrame,
                    activeZone: newZone
                )
                if debugMode {
                    logger.info(
                        "Arrastre: entra en zona \(newZone.action.rawValue, privacy: .public) (pantalla \(newZone.screen.id))"
                    )
                }
                let targetFrame = WindowLayout.targetFrame(for: newZone.action, in: newZone.screen.visibleFrame)
                previewPanel.show(frame: targetFrame, belowWindowNumber: windowNumber)
            }
        } else if let previousZone {
            state = .movingWindow(
                window: window,
                windowNumber: windowNumber,
                initialAppKitFrame: initialAppKitFrame,
                activeZone: nil
            )
            if debugMode {
                logger.info(
                    "Arrastre: sale de zona \(previousZone.action.rawValue, privacy: .public) (pantalla \(previousZone.screen.id))"
                )
            }
            previewPanel.hide()
        }
    }
}
