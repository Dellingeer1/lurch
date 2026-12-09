import AppKit
import Carbon.HIToolbox
import os
import SearchCore
import SharedKit

/// Herramienta de búsqueda y cuadrícula de apps: panel flotante, atajo ⌘Space, acciones y monitor de clics.
@MainActor
public final class SearchTool: NSObject, NSWindowDelegate {
    private static let hotKeyID: UInt32 = 10

    public var onOpenSettings: (() -> Void)?

    private let logger = Logger(subsystem: logSubsystem, category: "search")

    private let showOnLaunch: Bool
    private let debugMode: Bool
    private let launchQuery: String?

    private var isStarted = false
    private var hasPerformedInitialSetup = false
    private var hasHandledInitialLaunchShow = false
    private var hasCreatedPanel = false
    private var searchHotKey: HotKey?
    private lazy var searchController = SearchController(debugMode: debugMode)
    private let searchViewController = SearchViewController()
    private lazy var panel: FloatingPanel = {
        hasCreatedPanel = true
        let panel = FloatingPanel(
            width: Theme.panelWidth,
            initialHeight: Theme.panelHeight(forResultCount: 0)
        )
        panel.contentViewController = searchViewController
        panel.delegate = self
        panel.onKeyDown = { [weak self] event in
            self?.searchViewController.handleKeyDown(event) ?? false
        }
        return panel
    }()
    private var globalClickMonitor: Any?
    private var lastPanelShowTime: CFAbsoluteTime = 0

    public init(
        showOnLaunch: Bool = false,
        debugMode: Bool = false,
        launchQuery: String? = nil
    ) {
        self.showOnLaunch = showOnLaunch
        self.debugMode = debugMode
        self.launchQuery = launchQuery
        super.init()
    }

    /// Inicia la herramienta: enlaza vistas y controlador, carga el catálogo y registra ⌘Space.
    public func start() {
        guard !isStarted else { return }
        isStarted = true

        if !hasPerformedInitialSetup {
            hasPerformedInitialSetup = true
            configureBindings()
            searchController.startUpImportAndKnownItems()
        }

        let shouldShowNow = showOnLaunch && !hasHandledInitialLaunchShow
        if !shouldShowNow {
            searchController.refreshAppCatalog()
        }

        if searchHotKey == nil {
            let searchHotKey = HotKey(
                keyCode: UInt32(kVK_Space),
                modifiers: UInt32(cmdKey),
                id: Self.hotKeyID
            ) { [weak self] in
                self?.togglePanel()
            }
            let status = searchHotKey.register()
            if status == noErr {
                self.searchHotKey = searchHotKey
                logger.info("Atajo ⌘Space registrado")
            } else if shouldShowNow {
                logger.error("No se pudo registrar ⌘Space (OSStatus \(status)); continuando por --show")
            } else {
                // Sección 3: un fallo al registrar el atajo muestra la alerta pero nunca cierra la app.
                logger.error("No se pudo registrar ⌘Space (OSStatus \(status)); mostrando alerta y continuando sin atajo")
                showHotKeyConflictAlert()
            }
        }

        if shouldShowNow {
            hasHandledInitialLaunchShow = true
            showPanel(initialQuery: launchQuery ?? "")
        }
    }

    /// Detiene la herramienta: quita monitores, cancela búsquedas y libera el atajo ⌘Space.
    public func stop() {
        guard isStarted else { return }
        isStarted = false
        hidePanel(reason: "stop")
        searchHotKey?.unregister()
        searchHotKey = nil
    }

    public func windowDidResignKey(_ notification: Notification) {
        // Ignorar resignKey espurio emitido por macOS al asentarse el arranque LSUIElement.
        guard CFAbsoluteTimeGetCurrent() - lastPanelShowTime >= 0.25 else { return }
        hidePanel(reason: "windowDidResignKey")
    }

    /// Muestra el panel en la pantalla donde está el cursor, con la cuadrícula o con `initialQuery`.
    public func showPanel(initialQuery: String = "") {
        guard isStarted else { return }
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

    private func togglePanel() {
        guard isStarted else { return }
        if hasCreatedPanel, panel.isVisible {
            hidePanel(reason: "toggle")
        } else {
            showPanel()
        }
    }

    private func hidePanel(reason: String = "manual") {
        removeGlobalClickMonitor()
        searchController.cancelSearch()
        searchViewController.cancelPendingTasks()
        guard hasCreatedPanel, panel.isVisible else { return }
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
        searchViewController.onOpen = { [weak self] candidate in
            self?.openCandidate(candidate)
        }
        searchViewController.onRevealInFinder = { [weak self] candidate in
            self?.revealCandidateInFinder(candidate)
        }
        searchViewController.onCopyPath = { [weak self] candidate in
            self?.copyCandidatePath(candidate)
        }
        searchViewController.onOpenSettings = { [weak self] in
            self?.hidePanel(reason: "settings")
            self?.onOpenSettings?()
        }
    }

    private func openCandidate(_ candidate: SearchCandidate) {
        if let webSearch = candidate.webSearch {
            openWebSearch(webSearch)
            return
        }
        searchController.recordSelection(for: candidate)
        hidePanel()
        let url = URL(fileURLWithPath: candidate.path)
        if candidate.isApp || url.pathExtension.lowercased() == "app" {
            openApplication(at: url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    private func openWebSearch(_ webSearch: WebSearchRequest) {
        hidePanel()
        if debugMode {
            logger.info(
                "Búsqueda web: \(webSearch.provider.rawValue, privacy: .public) (\(webSearch.query.count) caracteres)"
            )
        }
        if !NSWorkspace.shared.open(webSearch.url) {
            logger.error(
                "No se pudo abrir la búsqueda web en el navegador (\(webSearch.provider.rawValue, privacy: .public))"
            )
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

    private func revealCandidateInFinder(_ candidate: SearchCandidate) {
        if let webSearch = candidate.webSearch {
            openWebSearch(webSearch)
            return
        }
        searchController.recordSelection(for: candidate)
        hidePanel()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: candidate.path)])
    }

    private func copyCandidatePath(_ candidate: SearchCandidate) {
        if let webSearch = candidate.webSearch {
            hidePanel()
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(webSearch.url.absoluteString, forType: .string)
            return
        }
        searchController.recordSelection(for: candidate)
        hidePanel()
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(candidate.path, forType: .string)
    }

    private func showHotKeyConflictAlert() {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "No se pudo registrar ⌘Space"
        alert.informativeText = "⌘Space está ocupado por otra app, probablemente Alfred. Quítaselo en Alfred → Preferencias → General → Alfred Hotkey y vuelve a abrir Lurch"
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
}
