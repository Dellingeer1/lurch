import AppKit
import CoreServices
import Foundation
import os
import ServiceManagement

@MainActor
enum LoginItem {
    static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    static func isEligible(
        bundlePath: String = Bundle.main.bundleURL.standardizedFileURL.path,
        homeDirectory: String = NSHomeDirectory()
    ) -> Bool {
        guard bundlePath.lowercased().hasSuffix(".app") else { return false }
        let userAppsPrefix = URL(fileURLWithPath: homeDirectory, isDirectory: true)
            .appendingPathComponent("Applications")
            .standardizedFileURL.path + "/"
        return bundlePath.hasPrefix("/Applications/") || bundlePath.hasPrefix(userAppsPrefix)
    }

    static func register() throws {
        try SMAppService.mainApp.register()
    }

    static func unregister() throws {
        try SMAppService.mainApp.unregister()
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    static func describe(_ status: SMAppService.Status) -> String {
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

    static func wasLaunchedAtLogin() -> Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let openApplicationID = AEEventID(kAEOpenApplication)
        let propDataKeyword = AEKeyword(keyAEPropData)
        let launchedAsLoginItem = DescType(keyAELaunchedAsLogInItem)
        return event?.eventID == openApplicationID
            && event?.paramDescriptor(forKeyword: propDataKeyword)?.enumCodeValue == launchedAsLoginItem
    }

    static func syncOnLaunch(desiredEnabled: Bool, logger: Logger) {
        let bundlePath = Bundle.main.bundleURL.standardizedFileURL.path
        let before = status
        let beforeText = describe(before)

        guard isEligible(bundlePath: bundlePath) else {
            logger.info(
                "Login item no sincronizado: la app no corre desde ~/Applications ni /Applications (ruta: \(bundlePath, privacy: .public), intención: \(desiredEnabled), antes: \(beforeText, privacy: .public), después: \(beforeText, privacy: .public))"
            )
            return
        }

        if before == .requiresApproval {
            logger.info(
                "Login item al arrancar: intención=\(desiredEnabled), antes=\(beforeText, privacy: .public), después=\(beforeText, privacy: .public)"
            )
            return
        }

        if desiredEnabled && (before == .notRegistered || before == .notFound) {
            do {
                try register()
                let afterText = describe(status)
                logger.info(
                    "Login item al arrancar: intención=\(desiredEnabled), antes=\(beforeText, privacy: .public), después=\(afterText, privacy: .public)"
                )
            } catch {
                let afterText = describe(status)
                logger.error(
                    "Error al registrar login item al arrancar (intención=\(desiredEnabled), antes=\(beforeText, privacy: .public), después=\(afterText, privacy: .public)): \(error.localizedDescription, privacy: .public)"
                )
            }
            return
        }

        if !desiredEnabled && before == .enabled {
            do {
                try unregister()
                let afterText = describe(status)
                logger.info(
                    "Login item al arrancar: intención=\(desiredEnabled), antes=\(beforeText, privacy: .public), después=\(afterText, privacy: .public)"
                )
            } catch {
                let afterText = describe(status)
                logger.error(
                    "Error al desregistrar login item al arrancar (intención=\(desiredEnabled), antes=\(beforeText, privacy: .public), después=\(afterText, privacy: .public)): \(error.localizedDescription, privacy: .public)"
                )
            }
            return
        }

        logger.info(
            "Login item al arrancar: intención=\(desiredEnabled), antes=\(beforeText, privacy: .public), después=\(beforeText, privacy: .public)"
        )
    }

    static func unregisterForCommand(logger: Logger) {
        let beforeText = describe(status)
        do {
            try unregister()
            let afterText = describe(status)
            logger.info(
                "Login item desregistrado (--unregister-login-item): antes=\(beforeText, privacy: .public), después=\(afterText, privacy: .public)"
            )
        } catch {
            let afterText = describe(status)
            logger.error(
                "Error al desregistrar login item (--unregister-login-item, antes=\(beforeText, privacy: .public), después=\(afterText, privacy: .public)): \(error.localizedDescription, privacy: .public)"
            )
        }
    }
}
