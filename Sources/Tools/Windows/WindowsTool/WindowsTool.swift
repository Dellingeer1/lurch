import AppKit
import Carbon.HIToolbox
import os
import SharedKit
import WindowsCore

/// Herramienta de gestión de ventanas: atajos ⌃⌥ (ids 20–25), cuartos con dos flechas, arrastre a bordes/esquinas y restauración (docs/WINDOWS.md).
@MainActor
public final class WindowsTool {
    private let logger = Logger(subsystem: logSubsystem, category: "windows")
    private let debugMode: Bool

    private var hotKeys: [HotKey] = []
    private var chordTracker = ArrowChordTracker()
    private let registry = PlacementRegistry()
    private let previewPanel = SnapPreviewPanel()
    private lazy var dragSnapper = DragSnapper(
        previewPanel: previewPanel,
        logger: logger,
        debugMode: debugMode
    )

    public init(debugMode: Bool = false) {
        self.debugMode = debugMode
    }

    /// Registra los 6 atajos Carbon, instala el monitor de arrastre y comprueba/solicita Accesibilidad una vez.
    public func start() {
        stop()

        if AccessibilityPermission.isTrusted {
            logger.info("Permiso de Accesibilidad: concedido")
        } else {
            AccessibilityPermission.requestIfNeeded()
            logger.info("Permiso de Accesibilidad: pendiente (solicitado al sistema)")
        }

        registerHotKeys()

        dragSnapper.onSnap = { [weak self] window, action, screen, initialFrame in
            self?.handleDragSnap(
                window: window,
                action: action,
                screen: screen,
                initialFrame: initialFrame
            )
        }
        dragSnapper.start()
    }

    /// Quita los atajos Carbon, el monitor de arrastre, la vista previa, el rastreador de acordes y los registros en memoria.
    public func stop() {
        dragSnapper.stop()
        previewPanel.hide()
        chordTracker.reset()
        for hotKey in hotKeys {
            hotKey.unregister()
        }
        hotKeys.removeAll()
        registry.removeAll()
    }

    // MARK: - Registro de atajos (ids 20–25)

    private func registerHotKeys() {
        let modifiers = UInt32(controlKey | optionKey)
        let definitions: [(
            id: UInt32,
            keyCode: Int,
            label: String,
            onPress: @MainActor () -> Void,
            onRelease: (@MainActor () -> Void)?
        )] = [
            (
                20,
                kVK_LeftArrow,
                "⌃⌥←",
                { [weak self] in self?.handleDirectional(.left) },
                { [weak self] in self?.chordTracker.release(.left) }
            ),
            (
                21,
                kVK_RightArrow,
                "⌃⌥→",
                { [weak self] in self?.handleDirectional(.right) },
                { [weak self] in self?.chordTracker.release(.right) }
            ),
            (
                22,
                kVK_UpArrow,
                "⌃⌥↑",
                { [weak self] in self?.handleDirectional(.up) },
                { [weak self] in self?.chordTracker.release(.up) }
            ),
            (
                23,
                kVK_DownArrow,
                "⌃⌥↓",
                { [weak self] in self?.handleDirectional(.down) },
                { [weak self] in self?.chordTracker.release(.down) }
            ),
            (
                24,
                kVK_Return,
                "⌃⌥↩",
                { [weak self] in self?.handleMaximize() },
                nil
            ),
            (
                25,
                kVK_Delete,
                "⌃⌥⌫",
                { [weak self] in self?.handleRestore() },
                nil
            ),
        ]

        var registered: [HotKey] = []
        registered.reserveCapacity(definitions.count)

        for definition in definitions {
            let hotKey = HotKey(
                keyCode: UInt32(definition.keyCode),
                modifiers: modifiers,
                id: definition.id,
                onPress: definition.onPress,
                onRelease: definition.onRelease
            )
            let status = hotKey.register()
            if status == noErr {
                registered.append(hotKey)
            } else {
                logger.error(
                    "No se pudo registrar el atajo \(definition.label, privacy: .public) (id \(definition.id), OSStatus \(status))"
                )
            }
        }

        hotKeys = registered
        logger.info("Atajos de ventanas registrados (\(registered.count)/\(definitions.count))")
    }

    // MARK: - Acciones por atajo

    private func handleDirectional(_ direction: Direction) {
        guard ensurePermissionForHotKey() else { return }

        let startTime = CFAbsoluteTimeGetCurrent()
        guard let window = AccessibilityWindow.focusedWindow(logger: logger) else { return }

        let screens = AccessibilityWindow.currentScreens()
        guard let primaryHeight = WindowLayout.primaryScreenHeight(from: screens),
              let currentFrame = window.readFrame(primaryScreenHeight: primaryHeight),
              let currentScreen = WindowLayout.screen(for: currentFrame, among: screens) else {
            logger.info("No se pudo leer el marco o la pantalla de \(window.appName, privacy: .public)")
            return
        }

        let decision = chordTracker.press(
            direction,
            at: startTime,
            screenIDBefore: currentScreen.id
        )

        let targetAction: WindowAction
        let targetScreen: ScreenInfo

        switch decision {
        case .ignoreRepeat:
            if debugMode {
                logger.info("Acorde \(direction.rawValue, privacy: .public): repetición ignorada")
            }
            return

        case .single:
            if debugMode {
                logger.info("Acorde \(direction.rawValue, privacy: .public): flecha sola")
            }
            let lastPlacement = registry.lastPlacement(for: window.element, pid: window.pid)
            let resolved = WindowLayout.resolveDirectional(
                direction: direction,
                windowFrame: currentFrame,
                currentScreen: currentScreen,
                screens: screens,
                lastPlacement: lastPlacement
            )
            targetAction = resolved.action
            targetScreen = resolved.screen

        case .quarter(let quarterAction, let anchorScreenID):
            targetAction = quarterAction
            targetScreen = anchorScreenID.flatMap { id in
                screens.first(where: { $0.id == id })
            } ?? currentScreen
            if debugMode {
                logger.info(
                    "Acorde \(direction.rawValue, privacy: .public): cuarto \(quarterAction.rawValue, privacy: .public) (pantalla origen \(targetScreen.id))"
                )
            }
        }

        let targetFrame = WindowLayout.targetFrame(for: targetAction, in: targetScreen.visibleFrame)
        let actualFrame = window.applyFrame(
            targetFrame,
            fittingIn: targetScreen.visibleFrame,
            primaryScreenHeight: primaryHeight
        ) ?? targetFrame

        registry.recordPlacement(
            windowElement: window.element,
            pid: window.pid,
            frameBefore: currentFrame,
            action: targetAction,
            screenID: targetScreen.id,
            appliedFrame: actualFrame
        )

        logDebugAction(
            appName: window.appName,
            action: targetAction.rawValue,
            screenID: targetScreen.id,
            requestedFrame: targetFrame,
            actualFrame: actualFrame,
            startTime: startTime
        )
    }

    private func handleMaximize() {
        guard ensurePermissionForHotKey() else { return }

        let startTime = CFAbsoluteTimeGetCurrent()
        guard let window = AccessibilityWindow.focusedWindow(logger: logger) else { return }

        let screens = AccessibilityWindow.currentScreens()
        guard let primaryHeight = WindowLayout.primaryScreenHeight(from: screens),
              let currentFrame = window.readFrame(primaryScreenHeight: primaryHeight),
              let currentScreen = WindowLayout.screen(for: currentFrame, among: screens) else {
            logger.info("No se pudo leer el marco o la pantalla de \(window.appName, privacy: .public)")
            return
        }

        let targetFrame = WindowLayout.targetFrame(for: .maximize, in: currentScreen.visibleFrame)
        let actualFrame = window.applyFrame(
            targetFrame,
            fittingIn: currentScreen.visibleFrame,
            primaryScreenHeight: primaryHeight
        ) ?? targetFrame

        registry.recordPlacement(
            windowElement: window.element,
            pid: window.pid,
            frameBefore: currentFrame,
            action: .maximize,
            screenID: currentScreen.id,
            appliedFrame: actualFrame
        )

        logDebugAction(
            appName: window.appName,
            action: WindowAction.maximize.rawValue,
            screenID: currentScreen.id,
            requestedFrame: targetFrame,
            actualFrame: actualFrame,
            startTime: startTime
        )
    }

    private func handleRestore() {
        guard ensurePermissionForHotKey() else { return }

        let startTime = CFAbsoluteTimeGetCurrent()
        guard let window = AccessibilityWindow.focusedWindow(logger: logger) else { return }

        guard let restoreFrame = registry.popRestoreFrame(for: window.element, pid: window.pid) else {
            logger.info("Sin tamaño previo guardado para \(window.appName, privacy: .public); omitiendo restauración")
            return
        }

        let screens = AccessibilityWindow.currentScreens()
        guard let primaryHeight = WindowLayout.primaryScreenHeight(from: screens) else { return }

        let actualFrame = window.applyFrame(restoreFrame, primaryScreenHeight: primaryHeight) ?? restoreFrame
        let screenID = WindowLayout.screen(for: actualFrame, among: screens)?.id ?? 0

        logDebugAction(
            appName: window.appName,
            action: "restore",
            screenID: screenID,
            requestedFrame: restoreFrame,
            actualFrame: actualFrame,
            startTime: startTime
        )
    }

    // MARK: - Acción por arrastre

    private func handleDragSnap(
        window: AccessibilityWindow,
        action: WindowAction,
        screen: ScreenInfo,
        initialFrame: CGRect
    ) {
        let startTime = CFAbsoluteTimeGetCurrent()
        let screens = AccessibilityWindow.currentScreens()
        guard let primaryHeight = WindowLayout.primaryScreenHeight(from: screens) else { return }

        let targetFrame = WindowLayout.targetFrame(for: action, in: screen.visibleFrame)
        let actualFrame = window.applyFrame(
            targetFrame,
            fittingIn: screen.visibleFrame,
            primaryScreenHeight: primaryHeight
        ) ?? targetFrame

        registry.recordPlacement(
            windowElement: window.element,
            pid: window.pid,
            frameBefore: initialFrame,
            action: action,
            screenID: screen.id,
            appliedFrame: actualFrame
        )

        logDebugAction(
            appName: window.appName,
            action: "\(action.rawValue) (arrastre)",
            screenID: screen.id,
            requestedFrame: targetFrame,
            actualFrame: actualFrame,
            startTime: startTime
        )
    }

    // MARK: - Auxiliares

    private func ensurePermissionForHotKey() -> Bool {
        if AccessibilityPermission.isTrusted {
            return true
        }
        AccessibilityPermission.requestIfNeeded()
        logger.info("Atajo ignorado: falta permiso de Accesibilidad (solicitado al sistema)")
        return false
    }

    private func logDebugAction(
        appName: String,
        action: String,
        screenID: UInt32,
        requestedFrame: CGRect,
        actualFrame: CGRect,
        startTime: CFAbsoluteTime
    ) {
        guard debugMode else { return }
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
        let formattedMs = String(format: "%.1f", elapsedMs)
        let reqText = Self.formatRect(requestedFrame)
        let actText = Self.formatRect(actualFrame)
        logger.info(
            "Ventana [\(appName, privacy: .public)] acción=\(action, privacy: .public) pantalla=\(screenID) pedido=\(reqText, privacy: .public) real=\(actText, privacy: .public) (\(formattedMs, privacy: .public) ms)"
        )
    }

    private static func formatRect(_ rect: CGRect) -> String {
        String(
            format: "(%.0f, %.0f, %.0f×%.0f)",
            rect.origin.x,
            rect.origin.y,
            rect.size.width,
            rect.size.height
        )
    }
}
