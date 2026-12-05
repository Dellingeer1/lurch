import Foundation

/// Resultado de cargar el historial desde disco, incluyendo diagnósticos para registro en log (sección 5).
public struct ClipLoadResult: Sendable, Equatable {
    public let entries: [ClipEntry]
    public let corruptedBackupURL: URL?
    public let discardedMissingImageEntryCount: Int
    public let removedOrphanImageFiles: [String]

    public init(
        entries: [ClipEntry],
        corruptedBackupURL: URL? = nil,
        discardedMissingImageEntryCount: Int = 0,
        removedOrphanImageFiles: [String] = []
    ) {
        self.entries = entries
        self.corruptedBackupURL = corruptedBackupURL
        self.discardedMissingImageEntryCount = discardedMissingImageEntryCount
        self.removedOrphanImageFiles = removedOrphanImageFiles
    }
}

/// Errores de persistencia en disco del historial del portapapeles.
public enum ClipStoreError: Error, Sendable, Equatable {
    case writeFailed(String)
}

/// Persistencia síncrona del historial en `history.json` y `images/<id>.png` con permisos 0700/0600 (sección 5).
/// El agrupado de escrituras y la cola de fondo viven en `ClipboardTool`.
public struct ClipStore: Sendable {
    public static let currentFormatVersion = 1
    public static let directoryPermissions = 0o700
    public static let filePermissions = 0o600

    private struct StoredHistory: Codable {
        let version: Int
        let entries: [ClipEntry]
    }

    public let directoryURL: URL

    public static func defaultDirectoryURL(homeDirectory: String = NSHomeDirectory()) -> URL {
        URL(fileURLWithPath: homeDirectory, isDirectory: true)
            .appendingPathComponent("Library/Application Support/spotlight-light/clipboard", isDirectory: true)
    }

    public init(directoryURL: URL = defaultDirectoryURL()) {
        self.directoryURL = directoryURL
    }

    public var historyFileURL: URL {
        directoryURL.appendingPathComponent("history.json")
    }

    public var imagesDirectoryURL: URL {
        directoryURL.appendingPathComponent("images", isDirectory: true)
    }

    public func imageFileName(for entryID: UUID) -> String {
        "\(entryID.uuidString).png"
    }

    public func imageURL(forFileName fileName: String) -> URL {
        imagesDirectoryURL.appendingPathComponent(fileName)
    }

    /// Guarda `entries` en `history.json` con formato `{"version":1,"entries":[...]}` de forma atómica y permisos 0600.
    public func save(entries: [ClipEntry]) throws {
        try ensureDirectory(directoryURL)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = StoredHistory(version: Self.currentFormatVersion, entries: entries)
        let data = try encoder.encode(payload)
        try writeAtomically(data, to: historyFileURL)
    }

    /// Carga `history.json`, maneja JSON dañado renombrándolo a `history-dañado-<fecha>.json`,
    /// descarta entradas de imagen cuyo PNG falta y borra PNG huérfanos en `images/`.
    public func load(now: Date = Date()) -> ClipLoadResult {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: historyFileURL.path) else {
            let orphans = removeOrphanImages(keeping: [])
            return ClipLoadResult(entries: [], removedOrphanImageFiles: orphans)
        }

        do {
            let rawData = try Data(contentsOf: historyFileURL)
            let decoded = try JSONDecoder().decode(StoredHistory.self, from: rawData)
            guard decoded.version == Self.currentFormatVersion else {
                let backupURL = renameCorruptedHistoryFile(now: now)
                return ClipLoadResult(entries: [], corruptedBackupURL: backupURL)
            }

            var validEntries: [ClipEntry] = []
            validEntries.reserveCapacity(decoded.entries.count)
            var referencedImages = Set<String>()
            var missingCount = 0

            for entry in decoded.entries {
                if let fileName = entry.imageFileName {
                    if fileManager.fileExists(atPath: imageURL(forFileName: fileName).path) {
                        referencedImages.insert(fileName)
                        validEntries.append(entry)
                    } else {
                        missingCount += 1
                    }
                } else {
                    validEntries.append(entry)
                }
            }

            let orphans = removeOrphanImages(keeping: referencedImages)
            return ClipLoadResult(
                entries: validEntries,
                corruptedBackupURL: nil,
                discardedMissingImageEntryCount: missingCount,
                removedOrphanImageFiles: orphans
            )
        } catch {
            let backupURL = renameCorruptedHistoryFile(now: now)
            return ClipLoadResult(entries: [], corruptedBackupURL: backupURL)
        }
    }

    /// Escribe un PNG en `images/<fileName>` de forma atómica con permisos 0600 (y carpetas 0700).
    @discardableResult
    public func saveImage(data: Data, fileName: String) throws -> URL {
        try ensureDirectory(directoryURL)
        try ensureDirectory(imagesDirectoryURL)
        let destination = imageURL(forFileName: fileName)
        try writeAtomically(data, to: destination)
        return destination
    }

    /// Lee los datos de un PNG guardado.
    public func loadImageData(fileName: String) throws -> Data {
        try Data(contentsOf: imageURL(forFileName: fileName))
    }

    /// Borra un PNG de `images/` si existe.
    public func deleteImage(fileName: String) {
        let url = imageURL(forFileName: fileName)
        try? FileManager.default.removeItem(at: url)
    }

    /// Borra los archivos PNG asociados a todas las entradas de imagen recibidas.
    public func deleteImages(for entries: [ClipEntry]) {
        for entry in entries {
            if let fileName = entry.imageFileName {
                deleteImage(fileName: fileName)
            }
        }
    }

    /// Borra `history.json` y todos los archivos dentro de `images/`.
    public func clearAll() throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: historyFileURL.path) {
            try fileManager.removeItem(at: historyFileURL)
        }
        if fileManager.fileExists(atPath: imagesDirectoryURL.path) {
            let contents = try fileManager.contentsOfDirectory(
                at: imagesDirectoryURL,
                includingPropertiesForKeys: nil
            )
            for fileURL in contents {
                try fileManager.removeItem(at: fileURL)
            }
        }
    }

    private func ensureDirectory(_ url: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: Self.directoryPermissions]
        )
        try fileManager.setAttributes(
            [.posixPermissions: Self.directoryPermissions],
            ofItemAtPath: url.path
        )
    }

    private func writeAtomically(_ data: Data, to destinationURL: URL) throws {
        let fileManager = FileManager.default
        let parentURL = destinationURL.deletingLastPathComponent()
        try ensureDirectory(parentURL)

        let tempURL = parentURL.appendingPathComponent(
            ".\(destinationURL.lastPathComponent).tmp-\(UUID().uuidString)"
        )
        let created = fileManager.createFile(
            atPath: tempURL.path,
            contents: data,
            attributes: [.posixPermissions: Self.filePermissions]
        )
        guard created else {
            throw ClipStoreError.writeFailed(tempURL.path)
        }

        do {
            try fileManager.setAttributes(
                [.posixPermissions: Self.filePermissions],
                ofItemAtPath: tempURL.path
            )
            if rename(tempURL.path, destinationURL.path) != 0 {
                let code = errno
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
            }
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw error
        }
    }

    private func renameCorruptedHistoryFile(now: Date) -> URL? {
        let fileManager = FileManager.default
        let stamp = Self.formatBackupTimestamp(now)
        var candidate = directoryURL.appendingPathComponent("history-dañado-\(stamp).json")
        var suffix = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directoryURL.appendingPathComponent("history-dañado-\(stamp)-\(suffix).json")
            suffix += 1
        }
        do {
            try fileManager.moveItem(at: historyFileURL, to: candidate)
            return candidate
        } catch {
            return nil
        }
    }

    private func removeOrphanImages(keeping referencedFileNames: Set<String>) -> [String] {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: imagesDirectoryURL.path),
              let files = try? fileManager.contentsOfDirectory(
                at: imagesDirectoryURL,
                includingPropertiesForKeys: nil
              ) else {
            return []
        }

        var removed: [String] = []
        for fileURL in files {
            guard fileURL.pathExtension.lowercased() == "png" else { continue }
            let fileName = fileURL.lastPathComponent
            if !referencedFileNames.contains(fileName) {
                if (try? fileManager.removeItem(at: fileURL)) != nil {
                    removed.append(fileName)
                }
            }
        }
        return removed.sorted()
    }

    private static func formatBackupTimestamp(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let y = comps.year ?? 0
        let m = comps.month ?? 0
        let d = comps.day ?? 0
        let h = comps.hour ?? 0
        let min = comps.minute ?? 0
        let s = comps.second ?? 0
        return String(format: "%04d-%02d-%02d-%02d%02d%02d", y, m, d, h, min, s)
    }
}
