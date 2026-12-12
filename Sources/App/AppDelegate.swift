import AppKit
import Carbon.HIToolbox
import ClipboardTool
import MenuBarTool
import os
import SearchTool
import SharedKit
import UpdatesTool
import WindowsTool

/// Coordina el ciclo de vida de la app, instancia única, argumentos, login item, F18, Ajustes y el arranque de herramientas.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let appsGridHotKeyID: UInt32 = 2

    private let logger = Logger(subsystem: logSubsystem, category: "app")
    private let updatesLogger = Logger(subsystem: logSubsystem, category: "updates")
    private let settings = AppSettings()

    private let showOnLaunch: Bool
    private let debugMode: Bool
    private let unregisterLoginItem: Bool
    private let launchQuery: String?
    private let openSettingsOnLaunch: Bool
    private let showClipboardOnLaunch: Bool
    private let clipboardDataDirectory: URL?
    private let updateFeedURL: URL?
    private let installUpdateOnLaunch: Bool
    private let testUpdateToastVersion: String?

    private var appsGridHotKey: HotKey?
    private var toastPanel: ToastPanel?
    private var pendingUpdateToastTask: Task<Void, Never>?
    private lazy var searchTool = SearchTool(
        showOnLaunch: showOnLaunch && settings.searchEnabled,
        debugMode: debugMode,
        launchQuery: launchQuery
    )
    private lazy var windowsTool = WindowsTool(debugMode: debugMode)
    private lazy var menuBarTool = MenuBarTool(debugMode: debugMode)
    private lazy var clipboardTool = ClipboardTool(
        debugMode: debugMode,
        showOnLaunch: showClipboardOnLaunch && settings.clipboardEnabled,
        dataDirectory: clipboardDataDirectory,
        retentionDays: settings.clipboardRetentionDays
    )
    private lazy var updatesTool = UpdatesTool(feedURL: updateFeedURL)
    private lazy var statusItemController = StatusItemController(
        onSearch: { [weak self] in
            self?.searchTool.showPanel()
        },
        onClipboard: { [weak self] in
            self?.clipboardTool.showPanel()
        },
        onOpenSettings: { [weak self] in
            self?.openSettings()
        },
        onOpenUpdates: { [weak self] in
            self?.openSettings(scrollToUpdates: true)
        },
        onQuit: {
            NSApp.terminate(nil)
        },
        isSearchEnabled: { [weak self] in
            self?.settings.searchEnabled ?? false
        },
        isClipboardEnabled: { [weak self] in
            self?.settings.clipboardEnabled ?? false
        }
    )
    private lazy var settingsWindowController: SettingsWindowController = {
        let controller = SettingsWindowController(settings: settings)
        controller.onShowMenuBarIconChange = { [weak self] visible in
            self?.statusItemController.isVisible = visible
        }
        controller.onSearchEnabledChange = { [weak self] enabled in
            guard let self else { return }
            if enabled {
                self.searchTool.start()
            } else {
                self.searchTool.stop()
            }
        }
        controller.onAppsGridEnabledChange = { [weak self] enabled in
            guard let self else { return }
            if enabled {
                self.registerAppsGridHotKey()
            } else {
                self.unregisterAppsGridHotKey()
            }
        }
        controller.onWindowsEnabledChange = { [weak self] enabled in
            guard let self else { return }
            if enabled {
                self.windowsTool.start()
            } else {
                self.windowsTool.stop()
            }
        }
        controller.onMenuBarEnabledChange = { [weak self] enabled in
            guard let self else { return }
            if enabled {
                self.menuBarTool.start()
            } else {
                self.menuBarTool.stop()
            }
        }
        controller.onMenuBarAutoHideChange = { [weak self] seconds in
            self?.menuBarTool.autoHideSeconds = seconds
        }
        controller.conflictingMenuBarManagerName = {
            MenuBarTool.runningConflictingManagerName()
        }
        controller.onClipboardEnabledChange = { [weak self] enabled in
            guard let self else { return }
            if enabled {
                self.clipboardTool.start()
            } else {
                self.clipboardTool.stop()
            }
        }
        controller.onRetentionDaysChange = { [weak self] days in
            self?.clipboardTool.retentionDays = days
        }
        controller.onClearHistory = { [weak self] in
            self?.clipboardTool.clearHistory()
        }
        controller.onUpdatesAutoCheckChange = { [weak self] enabled in
            guard let self else { return }
            if enabled {
                self.updatesTool.start()
            } else {
                self.updatesTool.stop()
            }
        }
        controller.onCheckForUpdates = { [weak self] in
            self?.updatesTool.checkNow()
        }
        controller.onInstallUpdate = { [weak self] in
            self?.updatesTool.installAvailableUpdate()
        }
        controller.onRetryUpdate = { [weak self] in
            self?.updatesTool.retry()
        }
        return controller
    }()

    override init() {
        let arguments = CommandLine.arguments
        self.showOnLaunch = arguments.contains("--show")
        self.debugMode = arguments.contains("--debug")
        self.unregisterLoginItem = arguments.contains("--unregister-login-item")
        self.launchQuery = Self.parseArgumentValue(flag: "--query", from: arguments)
        self.openSettingsOnLaunch = arguments.contains("--settings")
        self.showClipboardOnLaunch = arguments.contains("--show-clipboard")
        if let dirPath = Self.parseArgumentValue(flag: "--clipboard-dir", from: arguments), !dirPath.isEmpty {
            let expanded = (dirPath as NSString).expandingTildeInPath
            self.clipboardDataDirectory = URL(fileURLWithPath: expanded, isDirectory: true)
        } else {
            self.clipboardDataDirectory = nil
        }
        if let feedArg = Self.parseArgumentValue(flag: "--update-feed", from: arguments), !feedArg.isEmpty {
            if let parsedURL = URL(string: feedArg), parsedURL.scheme != nil {
                self.updateFeedURL = parsedURL
            } else {
                let expanded = (feedArg as NSString).expandingTildeInPath
                self.updateFeedURL = URL(fileURLWithPath: expanded)
            }
        } else {
            self.updateFeedURL = nil
        }
        self.installUpdateOnLaunch = arguments.contains("--install-update")
        if let toastVersion = Self.parseArgumentValue(flag: "--test-update-toast", from: arguments), !toastVersion.isEmpty {
            self.testUpdateToastVersion = toastVersion
        } else {
            self.testUpdateToastVersion = nil
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if unregisterLoginItem {
            LoginItem.unregisterForCommand(logger: logger)
            NSApp.terminate(nil)
            return
        }

        if hasAnotherRunningInstance() {
            logger.info("Ya existe otra instancia de Lurch en ejecución; cerrando duplicado")
            NSApp.terminate(nil)
            return
        }

        let launchedAtLogin = LoginItem.wasLaunchedAtLogin()
        if launchedAtLogin {
            logger.info("Arranque: inicio de sesión")
        } else {
            logger.info("Arranque: abierta por el usuario")
        }

        if debugMode {
            logger.info("Modo --debug activo")
        }

        installMainMenu()
        LoginItem.syncOnLaunch(desiredEnabled: settings.launchAtLogin, logger: logger)

        if settings.showMenuBarIcon {
            statusItemController.isVisible = true
        } else {
            statusItemController.isVisible = false
            logger.info("Ícono de la barra de menús desactivado en Ajustes")
        }

        menuBarTool.autoHideSeconds = settings.menuBarAutoHideSeconds

        searchTool.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        clipboardTool.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        updatesTool.onStateChange = { [weak self] state in
            self?.applyUpdateState(state)
        }
        updatesTool.onRelaunchRequested = {
            NSApp.terminate(nil)
        }
        applyUpdateState(updatesTool.state)

        if settings.searchEnabled {
            searchTool.start()
        } else {
            logger.info("Búsqueda desactivada en Ajustes")
            if showOnLaunch {
                logger.info("Argumento --show ignorado: búsqueda desactivada en Ajustes")
            }
        }

        if settings.appsGridEnabled {
            registerAppsGridHotKey()
        } else {
            logger.info("Atajo F18 (Apps.app) desactivado en Ajustes")
        }

        if settings.windowsEnabled {
            windowsTool.start()
        } else {
            logger.info("Ordenar ventanas desactivado en Ajustes")
        }

        if settings.menuBarEnabled {
            menuBarTool.start()
        } else {
            logger.info("Ocultar íconos desactivado en Ajustes")
        }

        if settings.clipboardEnabled {
            clipboardTool.start()
        } else {
            logger.info("Historial del portapapeles desactivado en Ajustes")
            if showClipboardOnLaunch {
                logger.info("Argumento --show-clipboard ignorado: historial del portapapeles desactivado en Ajustes")
            }
        }

        if settings.updatesAutoCheck {
            updatesTool.start()
        } else {
            logger.info("Actualizaciones automáticas desactivadas en Ajustes")
        }

        if installUpdateOnLaunch {
            logger.info("Argumento --install-update activo: revisando e instalando actualización si corresponde")
            updatesTool.checkAndInstallNow()
        }

        let shouldOpenSettings = openSettingsOnLaunch || (!launchedAtLogin && !showOnLaunch && !showClipboardOnLaunch)
        if shouldOpenSettings {
            openSettings()
        }

        let toastVersion: String? = if let testUpdateToastVersion {
            testUpdateToastVersion
        } else if case .justInstalled(let version) = updatesTool.state {
            version
        } else {
            nil
        }

        if let toastVersion {
            scheduleUpdateToast(version: toastVersion)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        pendingUpdateToastTask?.cancel()
        pendingUpdateToastTask = nil
        toastPanel?.hide()
        updatesTool.stop()
        menuBarTool.prepareForTermination()
        clipboardTool.stop()
        searchTool.stop()
        windowsTool.stop()
        unregisterAppsGridHotKey()
    }

    private func applyUpdateState(_ state: UpdateState) {
        settingsWindowController.applyUpdateState(state)
        if case .available(let version, _, _) = state {
            statusItemController.availableUpdateVersion = version
        } else {
            statusItemController.availableUpdateVersion = nil
        }
    }

    private func openSettings(scrollToUpdates: Bool = false) {
        settingsWindowController.show(scrollToUpdates: scrollToUpdates)
    }

    private func scheduleUpdateToast(version: String) {
        pendingUpdateToastTask?.cancel()
        pendingUpdateToastTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(800))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.pendingUpdateToastTask = nil
            let panel = self.toastPanel ?? ToastPanel()
            self.toastPanel = panel
            panel.show(
                message: "Lurch se actualizó a la versión \(version)",
                symbolName: "checkmark.circle.fill"
            )
            self.updatesLogger.info("Aviso de actualización mostrado: \(version, privacy: .public)")
        }
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Lurch")

        let aboutItem = NSMenuItem(
            title: "Acerca de Lurch",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        aboutItem.target = NSApp

        let hideItem = NSMenuItem(
            title: "Ocultar Lurch",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        hideItem.keyEquivalentModifierMask = [.command]
        hideItem.target = NSApp

        let quitItem = NSMenuItem(
            title: "Salir de Lurch",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: ""
        )
        quitItem.target = NSApp

        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())
        appMenu.addItem(hideItem)
        appMenu.addItem(.separator())
        appMenu.addItem(quitItem)

        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        NSApp.mainMenu = mainMenu
    }

    private func registerAppsGridHotKey() {
        guard appsGridHotKey == nil else { return }
        let hotKey = HotKey(
            keyCode: UInt32(kVK_F18),
            modifiers: 0,
            id: Self.appsGridHotKeyID
        ) { [weak self] in
            self?.openAppsGrid()
        }
        let status = hotKey.register()
        if status == noErr {
            self.appsGridHotKey = hotKey
            logger.info("Atajo F18 registrado (abre Apps.app)")
        } else {
            logger.error("No se pudo registrar F18 (OSStatus \(status))")
        }
    }

    private func unregisterAppsGridHotKey() {
        guard let appsGridHotKey else { return }
        appsGridHotKey.unregister()
        self.appsGridHotKey = nil
        logger.info("Atajo F18 desregistrado")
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

    private func hasAnotherRunningInstance() -> Bool {
        let bundleID = Bundle.main.bundleIdentifier ?? logSubsystem
        let currentPID = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.processIdentifier != currentPID }
    }

    private static func parseArgumentValue(flag: String, from arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }
}
