import AppKit
import Carbon.HIToolbox
import ClipboardTool
import os
import SearchTool
import ServiceManagement
import SharedKit
import WindowsTool

/// Coordina el ciclo de vida de la app, instancia única, argumentos, login item, F18, Ajustes y el arranque de herramientas.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let appsGridHotKeyID: UInt32 = 2

    private let logger = Logger(subsystem: logSubsystem, category: "app")
    private let settings = AppSettings()

    private let showOnLaunch: Bool
    private let debugMode: Bool
    private let unregisterLoginItem: Bool
    private let launchQuery: String?
    private let openSettingsOnLaunch: Bool
    private let showClipboardOnLaunch: Bool
    private let clipboardDataDirectory: URL?

    private var appsGridHotKey: HotKey?
    private lazy var searchTool = SearchTool(
        showOnLaunch: showOnLaunch,
        debugMode: debugMode,
        launchQuery: launchQuery
    )
    private lazy var windowsTool = WindowsTool(debugMode: debugMode)
    private lazy var clipboardTool = ClipboardTool(
        debugMode: debugMode,
        showOnLaunch: showClipboardOnLaunch,
        dataDirectory: clipboardDataDirectory,
        retentionDays: settings.clipboardRetentionDays
    )
    private lazy var settingsWindowController: SettingsWindowController = {
        let controller = SettingsWindowController(settings: settings)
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

        // Atajo de la app: F18 sin modificadores para abrir la cuadrícula de apps (sección 12).
        let appsGridHotKey = HotKey(
            keyCode: UInt32(kVK_F18),
            modifiers: 0,
            id: Self.appsGridHotKeyID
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

        searchTool.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        clipboardTool.onOpenSettings = { [weak self] in
            self?.openSettings()
        }

        searchTool.start()
        windowsTool.start()

        if settings.clipboardEnabled {
            clipboardTool.start()
        } else {
            logger.info("Historial del portapapeles desactivado en Ajustes")
        }

        if openSettingsOnLaunch {
            openSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboardTool.stop()
        searchTool.stop()
        windowsTool.stop()
        appsGridHotKey?.unregister()
        appsGridHotKey = nil
    }

    private func openSettings() {
        settingsWindowController.show()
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
