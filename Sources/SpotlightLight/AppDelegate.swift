import AppKit
import Carbon.HIToolbox
import os
import ServiceManagement
import SpotlightLightCore

/// Coordina el ciclo de vida de la app, los atajos globales, la búsqueda, el login item y la visibilidad del panel.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let logger = Logger(subsystem: "local.spotlight-light", category: "app")

    private let showOnLaunch: Bool
    private let debugMode: Bool
    private let unregisterLoginItem: Bool
    private let launchQuery: String?

    private var searchHotKey: HotKey?
    private var appsGridHotKey: HotKey?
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
        self.unregisterLoginItem = arguments.contains("--unregister-login-item")
        self.launchQuery = Self.parseQueryArgument(from: arguments)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if unregisterLoginItem {
            handleUnregisterLoginItem()
            NSApp.terminate(nil)
            return
        }

        if hasAnotherRunningInstance() {
            logger.info("Ya existe otra instancia de Spotlight Light en ejecución; cerrando duplicado")
            NSApp.terminate(nil)
            return
        }

        if debugMode {
            logger.info("Modo --debug activo")
        }

        registerLoginItemIfEligible()

        configureBindings()
        searchController.startUpImportAndKnownItems()
        if !showOnLaunch {
            searchController.refreshAppCatalog()
        }

        let searchHotKey = HotKey(
            keyCode: UInt32(kVK_Space),
            modifiers: UInt32(cmdKey),
            id: 1
        ) { [weak self] in
            self?.togglePanel()
        }
        let status = searchHotKey.register()
        if status == noErr {
            self.searchHotKey = searchHotKey
            logger.info("Atajo ⌘Space registrado")
        } else if showOnLaunch {
            logger.error("No se pudo registrar ⌘Space (OSStatus \(status)); continuando por --show")
        } else {
            logger.error("No se pudo registrar ⌘Space (OSStatus \(status)); mostrando alerta y cerrando")
            showHotKeyConflictAlert()
            NSApp.terminate(nil)
            return
        }

        // Segundo atajo: F18 sin modificadores para abrir la cuadrícula de apps (sección 12).
        let appsGridHotKey = HotKey(
            keyCode: UInt32(kVK_F18),
            modifiers: 0,
            id: 2
        ) { [weak self] in
            self?.openAppsGrid()
        }
        let appsStatus = appsGridHotKey.register()
        if appsStatus == noErr {
            self.appsGridHotKey = appsGridHotKey
            logger.info("Atajo F18 registrado (abre Apps.app)")
        } else {
            logger.error("No se pudo registrar F18 (OSStatus \(appsStatus))")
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
        searchHotKey?.unregister()
        appsGridHotKey?.unregister()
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

        let initialHeight = initialQuery.isEmpty
            ? Theme.gridPanelHeight
            : Theme.panelHeight(forResultCount: 0)
        searchViewController.resetForPresentation(initialQuery: initialQuery)
        panel.positionOnActiveScreen(height: initialHeight)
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
        searchController.onAppGridChange = { [weak self] content in
            self?.searchViewController.updateAppGrid(content)
        }

        searchViewController.onQueryChange = { [weak self] query in
            self?.searchController.updateQuery(query)
        }
        searchViewController.onHeightChange = { [weak self] height in
            self?.panel.updateHeight(height, animated: true)
        }
        searchViewController.onImmediateHeightChange = { [weak self] height in
            self?.panel.updateHeight(height, animated: false)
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
        let url = URL(fileURLWithPath: candidate.path)
        if candidate.isApp || url.pathExtension.lowercased() == "app" {
            openApplication(at: url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    private func openApplication(at url: URL) {
        // Abrir apps con openApplication y addsToRecentItems=false (sección 10.1).
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [logger] _, error in
            if let error {
                logger.error(
                    "No se pudo abrir la app \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)"
                )
            }
        }
    }

    private func openAppsGrid() {
        let appsURL = URL(fileURLWithPath: "/System/Applications/Apps.app")
        guard FileManager.default.fileExists(atPath: appsURL.path) else {
            logger.error("No se encontró \(appsURL.path, privacy: .public); omitiendo atajo F18")
            return
        }
        openApplication(at: appsURL)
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

    // MARK: - Inicio al iniciar sesión (sección 10.4)

    private func registerLoginItemIfEligible() {
        let bundlePath = Bundle.main.bundleURL.standardizedFileURL.path
        let service = SMAppService.mainApp
        let initialStatus = Self.describeLoginItemStatus(service.status)

        guard Self.isEligibleForLoginItem(bundlePath: bundlePath) else {
            logger.info(
                "Login item no registrado: la app no corre desde ~/Applications ni /Applications (ruta: \(bundlePath, privacy: .public), estado: \(initialStatus, privacy: .public))"
            )
            return
        }

        if service.status == .enabled {
            logger.info("Login item ya registrado (estado: \(initialStatus, privacy: .public))")
            return
        }

        do {
            try service.register()
            let updatedStatus = Self.describeLoginItemStatus(service.status)
            logger.info("Login item registrado correctamente (estado: \(updatedStatus, privacy: .public))")
        } catch {
            let currentStatus = Self.describeLoginItemStatus(service.status)
            logger.error(
                "Error al registrar login item (estado: \(currentStatus, privacy: .public)): \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private func handleUnregisterLoginItem() {
        let service = SMAppService.mainApp
        let beforeStatus = Self.describeLoginItemStatus(service.status)
        do {
            try service.unregister()
            let afterStatus = Self.describeLoginItemStatus(service.status)
            logger.info(
                "Login item desregistrado (--unregister-login-item): antes=\(beforeStatus, privacy: .public), después=\(afterStatus, privacy: .public)"
            )
        } catch {
            let afterStatus = Self.describeLoginItemStatus(service.status)
            logger.error(
                "Error al desregistrar login item (--unregister-login-item, antes=\(beforeStatus, privacy: .public), después=\(afterStatus, privacy: .public)): \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private static func isEligibleForLoginItem(
        bundlePath: String,
        homeDirectory: String = NSHomeDirectory()
    ) -> Bool {
        guard bundlePath.lowercased().hasSuffix(".app") else { return false }
        let userAppsPrefix = URL(fileURLWithPath: homeDirectory, isDirectory: true)
            .appendingPathComponent("Applications")
            .standardizedFileURL.path + "/"
        return bundlePath.hasPrefix("/Applications/") || bundlePath.hasPrefix(userAppsPrefix)
    }

    private static func describeLoginItemStatus(_ status: SMAppService.Status) -> String {
        switch status {
        case .notRegistered:
            return "notRegistered"
        case .enabled:
            return "enabled"
        case .requiresApproval:
            return "requiresApproval"
        case .notFound:
            return "notFound"
        @unknown default:
            return "unknown(\(status.rawValue))"
        }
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
