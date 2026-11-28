import AppKit
import os
import SpotlightLightCore

/// Coordina el ciclo de vida de la app, el atajo global, la búsqueda y la visibilidad del panel.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let logger = Logger(subsystem: "local.spotlight-light", category: "app")

    private let showOnLaunch: Bool
    private let debugMode: Bool
    private let launchQuery: String?

    private var hotKey: HotKey?
    private lazy var searchController = SearchController(debugMode: debugMode)
    private let searchViewController = SearchViewController()
    private lazy var panel: SearchPanel = {
        let panel = SearchPanel()
        panel.contentViewController = searchViewController
        panel.delegate = self
        panel.onKeyDown = { [weak self] event in
            self?.searchViewController.handleKeyDown(event) ?? false
        }
        return panel
    }()
    private var globalClickMonitor: Any?
    private var lastPanelShowTime: CFAbsoluteTime = 0

    override init() {
        let arguments = CommandLine.arguments
        self.showOnLaunch = arguments.contains("--show")
        self.debugMode = arguments.contains("--debug")
        self.launchQuery = Self.parseQueryArgument(from: arguments)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if hasAnotherRunningInstance() {
            logger.info("Ya existe otra instancia de Spotlight Light en ejecución; cerrando duplicado")
            NSApp.terminate(nil)
            return
        }

        if debugMode {
            logger.info("Modo --debug activo")
        }

        configureBindings()
        searchController.startUpImportAndKnownItems()
        if !showOnLaunch {
            searchController.refreshAppCatalog()
        }

        let hotKey = HotKey { [weak self] in
            self?.togglePanel()
        }
        let status = hotKey.register()
        if status == noErr {
            self.hotKey = hotKey
            logger.info("Atajo ⌘Space registrado")
        } else if showOnLaunch {
            logger.error("No se pudo registrar ⌘Space (OSStatus \(status)); continuando por --show")
        } else {
            logger.error("No se pudo registrar ⌘Space (OSStatus \(status)); mostrando alerta y cerrando")
            showHotKeyConflictAlert()
            NSApp.terminate(nil)
            return
        }

        if showOnLaunch {
            showPanel(initialQuery: launchQuery ?? "")
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeGlobalClickMonitor()
        searchController.cancelSearch()
        hotKey?.unregister()
    }

    func windowDidResignKey(_ notification: Notification) {
        // Ignorar resignKey espurio emitido por macOS al asentarse el arranque LSUIElement.
        guard CFAbsoluteTimeGetCurrent() - lastPanelShowTime >= 0.25 else { return }
        hidePanel(reason: "windowDidResignKey")
    }

    func togglePanel() {
        if panel.isVisible {
            hidePanel(reason: "toggle")
        } else {
            showPanel()
        }
    }

    func showPanel(initialQuery: String = "") {
        searchController.cancelSearch()
        searchController.refreshAppCatalog()

        searchViewController.resetForPresentation(initialQuery: initialQuery)
        panel.positionOnActiveScreen(height: Theme.panelHeight(forResultCount: 0))
        // Panel non-activating: se muestra sobre cualquier espacio y toma el foco de teclado
        // sin activar la app, para devolver el foco automáticamente a la app anterior al ocultarse.
        lastPanelShowTime = CFAbsoluteTimeGetCurrent()
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        searchViewController.focusSearchField()
        installGlobalClickMonitor()

        if !initialQuery.isEmpty {
            searchController.updateQuery(initialQuery)
        }

        if debugMode {
            logger.info("Panel mostrado (isKeyWindow=\(self.panel.isKeyWindow), appActive=\(NSApp.isActive))")
        }
    }

    func hidePanel(reason: String = "manual") {
        removeGlobalClickMonitor()
        searchController.cancelSearch()
        searchViewController.cancelPendingTasks()
        guard panel.isVisible else { return }
        if debugMode {
            logger.info("Panel ocultado (\(reason, privacy: .public))")
        }
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
    }

    private func configureBindings() {
        searchController.onResults = { [weak self] results, preserveSelection, isFinal in
            self?.searchViewController.updateResults(
                results,
                preserveSelection: preserveSelection,
                isFinal: isFinal
            )
        }

        searchViewController.onQueryChange = { [weak self] query in
            self?.searchController.updateQuery(query)
        }
        searchViewController.onHeightChange = { [weak self] height in
            self?.panel.updateHeight(height)
        }
        searchViewController.onEscape = { [weak self] in
            self?.hidePanel()
        }
        searchViewController.onQuit = { [weak self] in
            self?.quitApp()
        }
        searchViewController.onOpen = { [weak self] candidate in
            self?.openCandidate(candidate)
        }
        searchViewController.onRevealInFinder = { [weak self] candidate in
            self?.revealCandidateInFinder(candidate)
        }
        searchViewController.onCopyPath = { [weak self] candidate in
            self?.copyCandidatePath(candidate)
        }
    }

    private func openCandidate(_ candidate: SearchCandidate) {
        searchController.recordSelection(for: candidate)
        hidePanel()
        NSWorkspace.shared.open(URL(fileURLWithPath: candidate.path))
    }

    private func revealCandidateInFinder(_ candidate: SearchCandidate) {
        searchController.recordSelection(for: candidate)
        hidePanel()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: candidate.path)])
    }

    private func copyCandidatePath(_ candidate: SearchCandidate) {
        searchController.recordSelection(for: candidate)
        hidePanel()
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(candidate.path, forType: .string)
    }

    private func quitApp() {
        logger.info("Cerrando Spotlight Light por ⌘Q")
        NSApp.terminate(nil)
    }

    private func hasAnotherRunningInstance() -> Bool {
        let bundleID = Bundle.main.bundleIdentifier ?? "local.spotlight-light"
        let currentPID = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.processIdentifier != currentPID }
    }

    private func showHotKeyConflictAlert() {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "No se pudo registrar ⌘Space"
        alert.informativeText = "⌘Space está ocupado por otra app, probablemente Alfred. Quítaselo en Alfred → Preferencias → General → Alfred Hotkey y vuelve a abrir Spotlight Light"
        alert.addButton(withTitle: "Aceptar")
        alert.runModal()
    }

    private func installGlobalClickMonitor() {
        removeGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hidePanel(reason: "globalClick")
            }
        }
    }

    private func removeGlobalClickMonitor() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
    }

    private static func parseQueryArgument(from arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "--query"), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }
}
