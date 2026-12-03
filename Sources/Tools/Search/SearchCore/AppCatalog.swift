import Foundation

/// Escaneo en memoria de aplicaciones instaladas (sección 5.1 de docs/SPEC.md).
public enum AppCatalog {
    /// Carpetas estándar donde buscar aplicaciones.
    public static func defaultDirectories(homeDirectory: String = NSHomeDirectory()) -> [String] {
        [
            "/Applications",
            "/Applications/Utilities",
            "/System/Applications",
            "/System/Applications/Utilities",
            (homeDirectory as NSString).appendingPathComponent("Applications"),
        ]
    }

    /// Aplicaciones individuales adicionales fuera de las carpetas estándar.
    public static let defaultExtraAppPaths: [String] = [
        "/System/Library/CoreServices/Finder.app",
    ]

    /// Escanea las carpetas indicadas (bajando un nivel en subcarpetas no `.app`) y devuelve los candidatos.
    public static func scan(
        directories: [String] = defaultDirectories(),
        extraAppPaths: [String] = defaultExtraAppPaths
    ) -> [SearchCandidate] {
        let fileManager = FileManager.default
        var seenPaths = Set<String>()
        var results: [SearchCandidate] = []

        func addAppIfNeeded(at url: URL) {
            let standardizedPath = url.standardizedFileURL.path
            guard seenPaths.insert(standardizedPath).inserted else { return }
            let fsName = url.lastPathComponent
            let displayName = stripAppSuffix(fileManager.displayName(atPath: standardizedPath))
            let visibleName = displayName.isEmpty ? stripAppSuffix(fsName) : displayName
            results.append(
                SearchCandidate(
                    name: visibleName,
                    fsName: fsName,
                    path: standardizedPath,
                    isApp: true,
                    lastUsed: nil
                )
            )
        }

        func scanDirectory(_ directoryURL: URL, depth: Int) {
            guard let items = try? fileManager.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                return
            }

            for itemURL in items {
                if itemURL.pathExtension.lowercased() == "app" {
                    addAppIfNeeded(at: itemURL)
                    continue
                }

                // Bajar como máximo un nivel en subcarpetas que no sean .app (p. ej. /Applications/Setapp/).
                guard depth == 0 else { continue }
                let values = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if values?.isDirectory == true, values?.isSymbolicLink != true {
                    scanDirectory(itemURL, depth: 1)
                }
            }
        }

        for dirPath in directories {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: dirPath, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            scanDirectory(URL(fileURLWithPath: dirPath, isDirectory: true), depth: 0)
        }

        for appPath in extraAppPaths {
            if fileManager.fileExists(atPath: appPath) {
                addAppIfNeeded(at: URL(fileURLWithPath: appPath))
            }
        }

        return results
    }

    private static func stripAppSuffix(_ name: String) -> String {
        if name.lowercased().hasSuffix(".app") {
            return String(name.dropLast(4))
        }
        return name
    }
}
