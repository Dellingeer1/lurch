import AppKit

/// Caché de íconos por ruta (`NSCache`) con precarga en segundo plano para apps (sección 5.4).
final class IconCache: @unchecked Sendable {
    static let shared = IconCache()

    private let cache = NSCache<NSString, NSImage>()
    private let precacheQueue = DispatchQueue(label: "io.github.dellingeer1.lurch.iconcache", qos: .utility)

    init(countLimit: Int = 512) {
        cache.countLimit = countLimit
    }

    /// Devuelve el ícono del sistema para `path`, cargándolo y guardándolo en caché si aún no está.
    func icon(forPath path: String) -> NSImage {
        let key = path as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(icon, forKey: key)
        return icon
    }

    /// Precarga en segundo plano los íconos de las rutas indicadas (p. ej. tras escanear apps).
    func precache(paths: [String]) {
        guard !paths.isEmpty else { return }
        precacheQueue.async { [self] in
            let workspace = NSWorkspace.shared
            for path in paths {
                let key = path as NSString
                if self.cache.object(forKey: key) != nil {
                    continue
                }
                let icon = workspace.icon(forFile: path)
                self.cache.setObject(icon, forKey: key)
            }
        }
    }
}
