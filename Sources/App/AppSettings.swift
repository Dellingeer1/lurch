import Foundation

/// Claves y valores por defecto de los Ajustes de Spotlight Light en `UserDefaults.standard` (sección 15.4).
@MainActor
final class AppSettings {
    enum Keys {
        static let clipboardEnabled = "clipboard.enabled"
        static let clipboardRetentionDays = "clipboard.retentionDays"
    }

    static let defaultClipboardEnabled = true
    static let defaultClipboardRetentionDays = 30
    static let validRetentionDays: Set<Int> = [1, 7, 30, 90]

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var clipboardEnabled: Bool {
        get {
            guard defaults.object(forKey: Keys.clipboardEnabled) != nil else {
                return Self.defaultClipboardEnabled
            }
            return defaults.bool(forKey: Keys.clipboardEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.clipboardEnabled)
        }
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

    static func sanitizedRetentionDays(_ days: Int) -> Int {
        validRetentionDays.contains(days) ? days : defaultClipboardRetentionDays
    }
}
