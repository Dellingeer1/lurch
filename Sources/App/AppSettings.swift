import Foundation

/// Claves y valores por defecto de los Ajustes de Spotlight Light en `UserDefaults.standard` (sección 15.5).
@MainActor
final class AppSettings {
    enum Keys {
        static let launchAtLogin = "general.launchAtLogin"
        static let showMenuBarIcon = "general.showMenuBarIcon"
        static let searchEnabled = "search.enabled"
        static let appsGridEnabled = "appsGrid.enabled"
        static let windowsEnabled = "windows.enabled"
        static let clipboardEnabled = "clipboard.enabled"
        static let clipboardRetentionDays = "clipboard.retentionDays"
        static let updatesAutoCheck = "updates.autoCheck"
    }

    static let defaultLaunchAtLogin = true
    static let defaultShowMenuBarIcon = true
    static let defaultSearchEnabled = true
    static let defaultAppsGridEnabled = true
    static let defaultWindowsEnabled = true
    static let defaultClipboardEnabled = true
    static let defaultClipboardRetentionDays = 30
    static let defaultUpdatesAutoCheck = true
    static let validRetentionDays: Set<Int> = [1, 7, 30, 90]

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var launchAtLogin: Bool {
        get { bool(forKey: Keys.launchAtLogin, default: Self.defaultLaunchAtLogin) }
        set { defaults.set(newValue, forKey: Keys.launchAtLogin) }
    }

    var showMenuBarIcon: Bool {
        get { bool(forKey: Keys.showMenuBarIcon, default: Self.defaultShowMenuBarIcon) }
        set { defaults.set(newValue, forKey: Keys.showMenuBarIcon) }
    }

    var searchEnabled: Bool {
        get { bool(forKey: Keys.searchEnabled, default: Self.defaultSearchEnabled) }
        set { defaults.set(newValue, forKey: Keys.searchEnabled) }
    }

    var appsGridEnabled: Bool {
        get { bool(forKey: Keys.appsGridEnabled, default: Self.defaultAppsGridEnabled) }
        set { defaults.set(newValue, forKey: Keys.appsGridEnabled) }
    }

    var windowsEnabled: Bool {
        get { bool(forKey: Keys.windowsEnabled, default: Self.defaultWindowsEnabled) }
        set { defaults.set(newValue, forKey: Keys.windowsEnabled) }
    }

    var clipboardEnabled: Bool {
        get { bool(forKey: Keys.clipboardEnabled, default: Self.defaultClipboardEnabled) }
        set { defaults.set(newValue, forKey: Keys.clipboardEnabled) }
    }

    var clipboardRetentionDays: Int {
        get {
            guard let raw = defaults.object(forKey: Keys.clipboardRetentionDays) as? Int else {
                return Self.defaultClipboardRetentionDays
            }
            return Self.sanitizedRetentionDays(raw)
        }
        set {
            defaults.set(Self.sanitizedRetentionDays(newValue), forKey: Keys.clipboardRetentionDays)
        }
    }

    var updatesAutoCheck: Bool {
        get { bool(forKey: Keys.updatesAutoCheck, default: Self.defaultUpdatesAutoCheck) }
        set { defaults.set(newValue, forKey: Keys.updatesAutoCheck) }
    }

    static func sanitizedRetentionDays(_ days: Int) -> Int {
        validRetentionDays.contains(days) ? days : defaultClipboardRetentionDays
    }

    private func bool(forKey key: String, default defaultValue: Bool) -> Bool {
        guard defaults.object(forKey: key) != nil else {
            return defaultValue
        }
        return defaults.bool(forKey: key)
    }
}
