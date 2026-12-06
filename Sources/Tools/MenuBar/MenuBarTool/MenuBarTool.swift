import AppKit
import MenuBarCore
import os
import SharedKit

@MainActor
public final class MenuBarTool {
    private static let conflictingManagers: [(bundleID: String, name: String)] = [
        ("com.dwarvesv.minimalbar", "Hidden Bar"),
        ("com.jordanbaird.Ice", "Ice"),
        ("com.surteesstudios.Bartender", "Bartender"),
    ]
    private static let initialCollapseDelayMilliseconds = 500
    private static let initialCollapseRetryDelaySeconds = 2
    private static let guideRefreshDelayMilliseconds = 150
    private static let blockedWarningDurationSeconds = 4
    private static let blockedWarningMessage = "Mueve el ícono de Lurch (con ⌘) a la derecha de la línea para poder ocultar."

    public var toggleButtonFrame: (() -> NSRect?)?
    public var autoHideSeconds: Int = AutoHidePolicy.defaultSeconds {
        didSet {
            let normalized = AutoHidePolicy.normalizedSeconds(autoHideSeconds)
            if autoHideSeconds != normalized {
                autoHideSeconds = normalized
                return
            }
            if isStarted, isExpanded, !revealTracker.isRevealing, autoHideTask != nil {
                scheduleAutoHide()
            }
        }
    }
    public private(set) var isExpanded: Bool = true

    private let logger = Logger(subsystem: logSubsystem, category: "menubar")
    private let debugMode: Bool
    private let separator = SeparatorItem()
    private var guidePanel: MenuBarGuidePanel?
    private var revealTracker = CommandRevealTracker()

    private var isStarted = false
    private var wasCollapsedBeforeReveal = false

    private var flagsGlobalMonitor: Any?
    private var flagsLocalMonitor: Any?
    private var moveGlobalMonitor: Any?
    private var moveLocalMonitor: Any?
    private var mouseUpGlobalMonitor: Any?
    private var mouseUpLocalMonitor: Any?

    private var initialCollapseTask: Task<Void, Never>?
    private var autoHideTask: Task<Void, Never>?
    private var guideRefreshTask: Task<Void, Never>?
    private var warningHideTask: Task<Void, Never>?

    public init(debugMode: Bool = false) {
        self.debugMode = debugMode
    }

    public static func runningConflictingManagerName() -> String? {
        for manager in conflictingManagers {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: manager.bundleID).isEmpty {
                return manager.name
            }
        }
        return nil
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true

        separator.show()
        isExpanded = true

        installFlagsMonitor()

        if !AccessibilityPermission.isTrusted {
            logger.info("Sin permiso de Accesibilidad: la guía con ⌘ no funciona")
        }
        if let managerName = Self.runningConflictingManagerName() {
            logger.info("\(managerName, privacy: .public) está abierto: los dos gestores se estorban")
        }

        scheduleInitialCollapse(
            delay: .milliseconds(Self.initialCollapseDelayMilliseconds),
            retryIfMissingFrames: true
        )
    }

    public func stop() {
        guard isStarted else { return }
        isStarted = false

        cancelAllTasks()
        removeAllMonitors()

        revealTracker.reset()
        wasCollapsedBeforeReveal = false
        guidePanel?.hide()
        separator.hide()
        isExpanded = true
    }

    public func toggle() {
        guard isStarted else { return }
        if isExpanded {
            collapse()
        } else {
            expand(scheduleAutoHide: true)
        }
    }

    private func expand(scheduleAutoHide: Bool) {
        initialCollapseTask?.cancel()
        initialCollapseTask = nil
        cancelWarning()

        separator.expand()
        if !isExpanded {
            isExpanded = true
            logger.info("Íconos a la vista")
        }

        if scheduleAutoHide {
            self.scheduleAutoHide()
        } else {
            cancelAutoHide()
        }
    }

    private func collapse(retryInitialIfMissingFrames: Bool = false) {
        initialCollapseTask?.cancel()
        initialCollapseTask = nil
        cancelAutoHide()

        let separatorFrame = separator.frameOnScreen
        let toggleFrame = toggleButtonFrame?()

        guard MenuBarGeometry.canCollapse(separator: separatorFrame, toggle: toggleFrame) else {
            separator.expand()
            isExpanded = true
            if let separatorFrame, toggleFrame != nil {
                logger.info("No se ocultan íconos: el ícono de Lurch quedó a la izquierda de la línea")
                showCollapseBlockedWarning(separatorFrame: separatorFrame)
            } else {
                if debugMode {
                    logger.info("No se ocultan íconos: sin marco del separador o del ícono de Lurch")
                }
                if retryInitialIfMissingFrames {
                    scheduleInitialCollapse(
                        delay: .seconds(Self.initialCollapseRetryDelaySeconds),
                        retryIfMissingFrames: false
                    )
                }
            }
            return
        }

        cancelWarning()
        separator.collapse()
        if isExpanded {
            isExpanded = false
            logger.info("Íconos ocultos")
        }
    }

    private func scheduleInitialCollapse(delay: Duration, retryIfMissingFrames: Bool) {
        initialCollapseTask?.cancel()
        initialCollapseTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.isStarted else { return }
            self.initialCollapseTask = nil
            guard !self.revealTracker.isRevealing else { return }
            self.collapse(retryInitialIfMissingFrames: retryIfMissingFrames)
        }
    }

    private func scheduleAutoHide(delaySeconds: Int? = nil) {
        cancelAutoHide()
        let seconds = delaySeconds ?? autoHideSeconds
        guard isStarted, seconds > 0 else { return }

        autoHideTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(seconds))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.isStarted, self.isExpanded else { return }
            self.autoHideTask = nil
            self.handleAutoHideExpired()
        }
    }

    private func cancelAutoHide() {
        autoHideTask?.cancel()
        autoHideTask = nil
    }

    private func handleAutoHideExpired() {
        let cursorInMenuBar = isCursorInMenuBar()
        let revealing = revealTracker.isRevealing
        let leftButtonDown = Self.isLeftMouseButtonDown()
        let menuOpen = (cursorInMenuBar || revealing || leftButtonDown)
            ? false
            : StatusBarWindows.hasOpenPopupMenu()

        let decision = AutoHidePolicy.decide(
            cursorInMenuBar: cursorInMenuBar,
            revealing: revealing,
            leftButtonDown: leftButtonDown,
            menuOpen: menuOpen
        )
        switch decision {
        case .postpone:
            scheduleAutoHide(delaySeconds: AutoHidePolicy.postponeSeconds)
        case .collapse:
            collapse()
        }
    }

    private func showCollapseBlockedWarning(separatorFrame: CGRect) {
        let center = CGPoint(x: separatorFrame.midX, y: separatorFrame.midY)
        guard let screen = Self.screenContaining(center) ?? NSScreen.main ?? NSScreen.screens.first else {
            return
        }
        let strip = Self.menuBarStrip(for: screen)
        ensureGuidePanel().showMessage(
            Self.blockedWarningMessage,
            underSeparator: separatorFrame,
            menuBarStrip: strip,
            screenFrame: screen.frame
        )

        warningHideTask?.cancel()
        warningHideTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(Self.blockedWarningDurationSeconds))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.warningHideTask = nil
            if !self.revealTracker.isRevealing {
                self.guidePanel?.hide()
            }
        }
    }

    private func cancelWarning() {
        if warningHideTask != nil {
            warningHideTask?.cancel()
            warningHideTask = nil
            if !revealTracker.isRevealing {
                guidePanel?.hide()
            }
        }
    }

    private func beginReveal() {
        removeMouseMoveMonitor()
        initialCollapseTask?.cancel()
        initialCollapseTask = nil
        warningHideTask?.cancel()
        warningHideTask = nil

        wasCollapsedBeforeReveal = !isExpanded
        expand(scheduleAutoHide: false)
        separator.setHighlighted(true)
        installMouseUpMonitor()
        scheduleGuideRefresh()
    }

    private func endReveal() {
        guideRefreshTask?.cancel()
        guideRefreshTask = nil
        removeMouseUpMonitor()
        removeMouseMoveMonitor()

        guidePanel?.hide()
        separator.setHighlighted(false)

        let shouldCollapse = wasCollapsedBeforeReveal
        wasCollapsedBeforeReveal = false

        if shouldCollapse {
            collapse()
        } else {
            scheduleAutoHide()
        }
    }

    private func scheduleGuideRefresh() {
        guideRefreshTask?.cancel()
        guideRefreshTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(Self.guideRefreshDelayMilliseconds))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.isStarted, self.revealTracker.isRevealing else {
                return
            }
            self.guideRefreshTask = nil
            self.refreshGuidePanel()
        }
    }

    private func refreshGuidePanel() {
        guard let separatorFrame = separator.frameOnScreen else { return }
        let cursor = NSEvent.mouseLocation
        guard let screen = Self.screenContaining(cursor)
            ?? Self.screenContaining(CGPoint(x: separatorFrame.midX, y: separatorFrame.midY))
            ?? NSScreen.main
            ?? NSScreen.screens.first else {
            return
        }

        let strip = Self.menuBarStrip(for: screen)
        let notch = MenuBarGeometry.notchRange(
            screenFrame: screen.frame,
            topLeftArea: screen.auxiliaryTopLeftArea,
            topRightArea: screen.auxiliaryTopRightArea
        )
        let itemFrames = StatusBarWindows.itemFrames(
            inMenuBarStrip: strip,
            excludingWindowNumber: separator.windowNumber,
            excludingSeparatorFrame: separatorFrame
        )
        let zones = MenuBarZones.classify(
            itemFrames: itemFrames,
            separator: separatorFrame,
            notch: notch
        )

        ensureGuidePanel().showGuide(
            zones: zones,
            separatorFrame: separatorFrame,
            menuBarStrip: strip,
            screenFrame: screen.frame
        )
    }

    private func ensureGuidePanel() -> MenuBarGuidePanel {
        if let guidePanel {
            return guidePanel
        }
        let panel = MenuBarGuidePanel()
        guidePanel = panel
        return panel
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        let commandOnly = Self.isCommandOnly(event.modifierFlags)
        let cursorInMenuBar = commandOnly ? isCursorInMenuBar() : false
        let leftButtonDown = Self.isLeftMouseButtonDown()

        let action = revealTracker.update(
            commandOnly: commandOnly,
            cursorInMenuBar: cursorInMenuBar,
            leftButtonDown: leftButtonDown
        )

        switch action {
        case .reveal:
            beginReveal()
        case .conceal:
            endReveal()
        case .waitForMouseUp:
            break
        case .none:
            if commandOnly && !revealTracker.isRevealing {
                installMouseMoveMonitor()
            } else {
                removeMouseMoveMonitor()
            }
        }
    }

    private func handleMouseMoved(_ event: NSEvent) {
        let commandOnly = Self.isCommandOnly(event.modifierFlags)
        let cursorInMenuBar = commandOnly ? isCursorInMenuBar() : false
        let leftButtonDown = Self.isLeftMouseButtonDown()

        let action = revealTracker.update(
            commandOnly: commandOnly,
            cursorInMenuBar: cursorInMenuBar,
            leftButtonDown: leftButtonDown
        )

        switch action {
        case .reveal:
            beginReveal()
        case .conceal:
            endReveal()
        case .waitForMouseUp, .none:
            if !commandOnly || revealTracker.isRevealing {
                removeMouseMoveMonitor()
            }
        }
    }

    private func handleMouseUp(_ event: NSEvent) {
        let commandOnly = Self.isCommandOnly(event.modifierFlags)
        let action = revealTracker.mouseUp(commandOnly: commandOnly)
        if action == .conceal {
            endReveal()
        } else if revealTracker.isRevealing {
            scheduleGuideRefresh()
        }
    }

    private func installFlagsMonitor() {
        removeFlagsMonitor()
        flagsGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleFlagsChanged(event)
            }
        }
        flagsLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleFlagsChanged(event)
            }
            return event
        }
    }

    private func removeFlagsMonitor() {
        if let flagsGlobalMonitor {
            NSEvent.removeMonitor(flagsGlobalMonitor)
            self.flagsGlobalMonitor = nil
        }
        if let flagsLocalMonitor {
            NSEvent.removeMonitor(flagsLocalMonitor)
            self.flagsLocalMonitor = nil
        }
    }

    private func installMouseMoveMonitor() {
        guard moveGlobalMonitor == nil, moveLocalMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        moveGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouseMoved(event)
            }
        }
        moveLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouseMoved(event)
            }
            return event
        }
    }

    private func removeMouseMoveMonitor() {
        if let moveGlobalMonitor {
            NSEvent.removeMonitor(moveGlobalMonitor)
            self.moveGlobalMonitor = nil
        }
        if let moveLocalMonitor {
            NSEvent.removeMonitor(moveLocalMonitor)
            self.moveLocalMonitor = nil
        }
    }

    private func installMouseUpMonitor() {
        guard mouseUpGlobalMonitor == nil, mouseUpLocalMonitor == nil else { return }
        mouseUpGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouseUp(event)
            }
        }
        mouseUpLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouseUp(event)
            }
            return event
        }
    }

    private func removeMouseUpMonitor() {
        if let mouseUpGlobalMonitor {
            NSEvent.removeMonitor(mouseUpGlobalMonitor)
            self.mouseUpGlobalMonitor = nil
        }
        if let mouseUpLocalMonitor {
            NSEvent.removeMonitor(mouseUpLocalMonitor)
            self.mouseUpLocalMonitor = nil
        }
    }

    private func removeAllMonitors() {
        removeFlagsMonitor()
        removeMouseMoveMonitor()
        removeMouseUpMonitor()
    }

    private func cancelAllTasks() {
        initialCollapseTask?.cancel()
        initialCollapseTask = nil
        autoHideTask?.cancel()
        autoHideTask = nil
        guideRefreshTask?.cancel()
        guideRefreshTask = nil
        warningHideTask?.cancel()
        warningHideTask = nil
    }

    private func isCursorInMenuBar() -> Bool {
        let cursor = NSEvent.mouseLocation
        guard let screen = Self.screenContaining(cursor) else {
            return false
        }
        let strip = Self.menuBarStrip(for: screen)
        return MenuBarGeometry.contains(strip, cursor)
    }

    private static func screenContaining(_ point: CGPoint) -> NSScreen? {
        NSScreen.screens.first(where: { $0.frame.contains(point) })
            ?? NSScreen.screens.first(where: { MenuBarGeometry.contains($0.frame, point) })
    }

    private static func menuBarStrip(for screen: NSScreen) -> CGRect {
        MenuBarGeometry.menuBarStrip(
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            safeAreaTop: screen.safeAreaInsets.top,
            statusBarThickness: NSStatusBar.system.thickness
        )
    }

    private static func isCommandOnly(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags.intersection([.command, .shift, .option, .control]) == .command
    }

    private static func isLeftMouseButtonDown() -> Bool {
        (NSEvent.pressedMouseButtons & 1) != 0
    }
}
