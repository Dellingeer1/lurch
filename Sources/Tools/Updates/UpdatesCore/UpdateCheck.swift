import Foundation

public enum UpdateCheckResult: Equatable, Sendable {
    case invalid(String)
    case upToDate(AppVersion)
    case available(version: AppVersion, downloadURL: URL, notesURL: URL?)
}

public enum UpdateCheck {
    public static let autoCheckInterval: TimeInterval = 20 * 60 * 60

    public static func assetName(for version: AppVersion) -> String {
        "Spotlight-Light-\(version).zip"
    }

    public static func evaluate(currentVersion: String, release: ReleaseInfo) -> UpdateCheckResult {
        guard let current = AppVersion(currentVersion) else {
            return .invalid("No se pudo leer la versión instalada (\(currentVersion)).")
        }
        if release.draft {
            return .invalid("La versión publicada es un borrador.")
        }
        if release.prerelease {
            return .invalid("La versión publicada es preliminar.")
        }
        guard let releaseVersion = AppVersion(release.tagName) else {
            return .invalid("La etiqueta de la release no tiene una versión válida (\(release.tagName)).")
        }
        if releaseVersion <= current {
            return .upToDate(current)
        }

        let expectedName = assetName(for: releaseVersion)
        let matchingAssets = release.assets.filter { $0.name == expectedName }
        guard matchingAssets.count == 1, let asset = matchingAssets.first else {
            if matchingAssets.isEmpty {
                return .invalid("La release no incluye el archivo \(expectedName).")
            }
            return .invalid("La release incluye más de un archivo \(expectedName).")
        }

        return .available(
            version: releaseVersion,
            downloadURL: asset.browserDownloadURL,
            notesURL: release.htmlURL
        )
    }

    public static func shouldAutoCheck(lastSuccessfulCheck: Date?, now: Date = Date()) -> Bool {
        guard let lastSuccessfulCheck else { return true }
        let elapsed = now.timeIntervalSince(lastSuccessfulCheck)
        if elapsed < 0 {
            return true
        }
        return elapsed >= autoCheckInterval
    }
}
