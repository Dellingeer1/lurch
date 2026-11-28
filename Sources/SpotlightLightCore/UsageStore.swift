import Foundation
import SQLite3

/// Conteo y última fecha de selección para una ruta (global o asociada a una consulta).
public struct UsageEntry: Sendable, Equatable, Codable {
    public var count: Int
    public var lastUsed: Date

    public init(count: Int, lastUsed: Date) {
        self.count = count
        self.lastUsed = lastUsed
    }
}

/// Instantánea inmutable y `Sendable` del aprendizaje de uso para que `Ranker` siga siendo puro.
public struct UsageSnapshot: Sendable, Equatable {
    /// Consulta normalizada → ruta → `{count, lastUsed}`.
    public let byQuery: [String: [String: UsageEntry]]
    /// Ruta → `{count, lastUsed}` (totales).
    public let byPath: [String: UsageEntry]

    public static let empty = UsageSnapshot(byQuery: [:], byPath: [:])

    public init(
        byQuery: [String: [String: UsageEntry]] = [:],
        byPath: [String: UsageEntry] = [:]
    ) {
        self.byQuery = byQuery
        self.byPath = byPath
    }

    /// Rutas elegidas al menos una vez (elementos conocidos).
    public var knownPaths: [String] {
        Array(byPath.keys)
    }
}

/// Origen de una fila importada desde Alfred.
public enum AlfredItemKind: Sendable, Equatable {
    case defaultResults
    case fileCache
}

/// Resultado de la importación desde Alfred (v1: `defaultresults`, v2: `defaultresults` + `filecache`).
public struct AlfredImportReport: Sendable, Equatable {
    public let alreadyImported: Bool
    public let databaseFound: Bool
    public let previousVersion: Int
    public let importVersion: Int
    public let importedKnowledgeRows: Int
    public let importedLatchingRows: Int
    public let uniquePathsCount: Int
}

/// Persistencia del aprendizaje de selecciones e importación en solo lectura desde Alfred (sección 6.1).
public final class UsageStore: @unchecked Sendable {
    public static let alfredDefaultResultsPrefix = "features.defaultresults."
    public static let alfredFileCachePrefix = "features.filecache."
    public static let currentAlfredImportVersion = 2

    private static let dataVolumePrefix = "/System/Volumes/Data/"

    private struct StoredData: Codable {
        var alfredImported: Bool
        var alfredImportVersion: Int
        var byQuery: [String: [String: UsageEntry]]
        var byPath: [String: UsageEntry]

        static let empty = StoredData(
            alfredImported: false,
            alfredImportVersion: 0,
            byQuery: [:],
            byPath: [:]
        )

        enum CodingKeys: String, CodingKey {
            case alfredImported
            case alfredImportVersion
            case byQuery
            case byPath
        }

        init(
            alfredImported: Bool,
            alfredImportVersion: Int,
            byQuery: [String: [String: UsageEntry]],
            byPath: [String: UsageEntry]
        ) {
            self.alfredImported = alfredImported
            self.alfredImportVersion = alfredImportVersion
            self.byQuery = byQuery
            self.byPath = byPath
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let imported = try container.decodeIfPresent(Bool.self, forKey: .alfredImported) ?? false
            // Un usage.json de v1 trae `alfredImported: true` sin `alfredImportVersion`.
            let version = try container.decodeIfPresent(Int.self, forKey: .alfredImportVersion)
                ?? (imported ? 1 : 0)
            self.alfredImported = imported || version > 0
            self.alfredImportVersion = version
            self.byQuery = try container.decodeIfPresent([String: [String: UsageEntry]].self, forKey: .byQuery) ?? [:]
            self.byPath = try container.decodeIfPresent([String: UsageEntry].self, forKey: .byPath) ?? [:]
        }
    }

    private let lock = NSLock()
    private let writeQueue = DispatchQueue(label: "local.spotlight-light.usagestore", qos: .utility)
    private let fileURL: URL
    private let alfredDatabaseURL: URL

    private var data: StoredData
    private var cachedSnapshot: UsageSnapshot

    public static func defaultStorageURL(homeDirectory: String = NSHomeDirectory()) -> URL {
        URL(fileURLWithPath: homeDirectory, isDirectory: true)
            .appendingPathComponent("Library/Application Support/spotlight-light/usage.json")
    }

    public static func defaultAlfredDatabaseURL(homeDirectory: String = NSHomeDirectory()) -> URL {
        URL(fileURLWithPath: homeDirectory, isDirectory: true)
            .appendingPathComponent("Library/Application Support/Alfred/Databases/knowledge.alfdb")
    }

    public init(
        fileURL: URL = defaultStorageURL(),
        alfredDatabaseURL: URL = defaultAlfredDatabaseURL()
    ) {
        self.fileURL = fileURL
        self.alfredDatabaseURL = alfredDatabaseURL

        let loaded = Self.loadFromDisk(url: fileURL) ?? .empty
        self.data = loaded
        self.cachedSnapshot = UsageSnapshot(byQuery: loaded.byQuery, byPath: loaded.byPath)
    }

    /// Devuelve la instantánea inmutable actual del aprendizaje.
    public func snapshot() -> UsageSnapshot {
        lock.withLock { cachedSnapshot }
    }

    /// Versión de importación de Alfred ya aplicada (`0` = ninguna, `1` = defaultresults, `2` = +filecache).
    public var alfredImportVersion: Int {
        lock.withLock { data.alfredImportVersion }
    }

    /// Indica si ya se alcanzó la versión actual de importación de Alfred.
    public var isAlfredImported: Bool {
        lock.withLock { data.alfredImportVersion >= Self.currentAlfredImportVersion }
    }

    /// Registra una elección `(consulta escrita, ruta, fecha)` y programa escritura atómica en segundo plano.
    public func recordSelection(query: String, path: String, date: Date = Date()) {
        let standardizedPath = Self.normalizePath(path)
        let normalizedQuery = TextNormalizer.tokens(query).joined(separator: " ")

        let toPersist: StoredData = lock.withLock {
            Self.mergePathEntry(path: standardizedPath, delta: 1, date: date, into: &data.byPath)
            if !normalizedQuery.isEmpty {
                Self.mergeQueryEntry(
                    query: normalizedQuery,
                    path: standardizedPath,
                    delta: 1,
                    date: date,
                    into: &data.byQuery
                )
            }
            cachedSnapshot = UsageSnapshot(byQuery: data.byQuery, byPath: data.byPath)
            return data
        }

        schedulePersist(toPersist)
    }

    /// Extrae la ruta absoluta normalizada de un `item` de Alfred (`features.defaultresults.` o `features.filecache.`).
    public static func parseAlfredItem(_ item: String) -> String? {
        parseAlfredItemWithKind(item)?.path
    }

    /// Extrae tipo y ruta absoluta normalizada de un `item` de Alfred, quitando `/System/Volumes/Data` si existe.
    public static func parseAlfredItemWithKind(_ item: String) -> (kind: AlfredItemKind, path: String)? {
        let kind: AlfredItemKind
        let rawPath: String

        if item.hasPrefix(alfredDefaultResultsPrefix) {
            kind = .defaultResults
            rawPath = String(item.dropFirst(alfredDefaultResultsPrefix.count))
        } else if item.hasPrefix(alfredFileCachePrefix) {
            kind = .fileCache
            rawPath = String(item.dropFirst(alfredFileCachePrefix.count))
        } else {
            return nil
        }

        guard rawPath.hasPrefix("/") else { return nil }
        return (kind, normalizePath(rawPath))
    }

    /// Normaliza una ruta quitando el firmlink `/System/Volumes/Data` cuando corresponde.
    public static func normalizePath(_ path: String) -> String {
        let stripped: String
        if path.hasPrefix(dataVolumePrefix) {
            stripped = "/" + path.dropFirst(dataVolumePrefix.count)
        } else {
            stripped = path
        }
        return URL(fileURLWithPath: stripped).standardizedFileURL.path
    }

    /// Importa desde `knowledge.alfdb` en modo estrictamente de solo lectura (`mode=ro&immutable=1`).
    /// Si `alfredImportVersion == 1`, importa solo `features.filecache.` para no duplicar `defaultresults`.
    /// Debe llamarse en una cola en segundo plano.
    @discardableResult
    public func importAlfredIfNeeded() -> AlfredImportReport {
        let previousVersion = lock.withLock { data.alfredImportVersion }
        if previousVersion >= Self.currentAlfredImportVersion {
            let pathsCount = lock.withLock { data.byPath.count }
            return AlfredImportReport(
                alreadyImported: true,
                databaseFound: FileManager.default.fileExists(atPath: alfredDatabaseURL.path),
                previousVersion: previousVersion,
                importVersion: previousVersion,
                importedKnowledgeRows: 0,
                importedLatchingRows: 0,
                uniquePathsCount: pathsCount
            )
        }

        let allowedKinds: Set<AlfredItemKind> = previousVersion == 1
            ? [.fileCache]
            : [.defaultResults, .fileCache]

        let dbPath = alfredDatabaseURL.path
        guard FileManager.default.fileExists(atPath: dbPath) else {
            let toPersist: StoredData = lock.withLock {
                data.alfredImported = true
                data.alfredImportVersion = Self.currentAlfredImportVersion
                return data
            }
            persistSynchronously(toPersist)
            return AlfredImportReport(
                alreadyImported: false,
                databaseFound: false,
                previousVersion: previousVersion,
                importVersion: Self.currentAlfredImportVersion,
                importedKnowledgeRows: 0,
                importedLatchingRows: 0,
                uniquePathsCount: toPersist.byPath.count
            )
        }

        let uri = Self.sqliteReadOnlyURI(forPath: dbPath)
        var db: OpaquePointer?
        let openStatus = sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        guard openStatus == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            let pathsCount = lock.withLock { data.byPath.count }
            return AlfredImportReport(
                alreadyImported: false,
                databaseFound: true,
                previousVersion: previousVersion,
                importVersion: previousVersion,
                importedKnowledgeRows: 0,
                importedLatchingRows: 0,
                uniquePathsCount: pathsCount
            )
        }
        defer { sqlite3_close(db) }

        let fileManager = FileManager.default
        var importedKnowledge = 0
        var importedLatching = 0

        // En Alfred, `ts` está en segundos desde 2001-01-01 (`Date(timeIntervalSinceReferenceDate:)`).
        var knowledgeRows: [(query: String, path: String, date: Date)] = []
        var stmt: OpaquePointer?
        let knowledgeSQL = "SELECT item, keyword, ts FROM knowledge WHERE hidden IS NULL OR hidden = 0"
        if sqlite3_prepare_v2(db, knowledgeSQL, -1, &stmt, nil) == SQLITE_OK, let stmt {
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let item = Self.columnText(stmt, index: 0),
                      let parsed = Self.parseAlfredItemWithKind(item),
                      allowedKinds.contains(parsed.kind),
                      fileManager.fileExists(atPath: parsed.path) else {
                    continue
                }
                let rawKeyword = Self.columnText(stmt, index: 1) ?? ""
                let normalizedKeyword = TextNormalizer.tokens(rawKeyword).joined(separator: " ")
                let ts = sqlite3_column_double(stmt, 2)
                let date = Self.dateFromAlfredTimestamp(ts)
                knowledgeRows.append((normalizedKeyword, parsed.path, date))
            }
        }

        var latchingRows: [(query: String, path: String, strong: Bool, date: Date)] = []
        var latchStmt: OpaquePointer?
        let latchingSQL = "SELECT item, keyword, strong, ts FROM latching"
        if sqlite3_prepare_v2(db, latchingSQL, -1, &latchStmt, nil) == SQLITE_OK, let latchStmt {
            defer { sqlite3_finalize(latchStmt) }
            while sqlite3_step(latchStmt) == SQLITE_ROW {
                guard let item = Self.columnText(latchStmt, index: 0),
                      let parsed = Self.parseAlfredItemWithKind(item),
                      allowedKinds.contains(parsed.kind),
                      fileManager.fileExists(atPath: parsed.path) else {
                    continue
                }
                let rawKeyword = Self.columnText(latchStmt, index: 1) ?? ""
                let normalizedKeyword = TextNormalizer.tokens(rawKeyword).joined(separator: " ")
                guard !normalizedKeyword.isEmpty else { continue }
                let strong = sqlite3_column_int(latchStmt, 2) != 0
                let ts = sqlite3_column_double(latchStmt, 3)
                let date = Self.dateFromAlfredTimestamp(ts)
                latchingRows.append((normalizedKeyword, parsed.path, strong, date))
            }
        }

        let toPersist: StoredData = lock.withLock {
            for row in knowledgeRows {
                Self.mergePathEntry(path: row.path, delta: 1, date: row.date, into: &data.byPath)
                if !row.query.isEmpty {
                    Self.mergeQueryEntry(
                        query: row.query,
                        path: row.path,
                        delta: 1,
                        date: row.date,
                        into: &data.byQuery
                    )
                }
                importedKnowledge += 1
            }

            for row in latchingRows {
                let minCount = row.strong ? 2 : 1
                var queryMap = data.byQuery[row.query] ?? [:]
                if var existing = queryMap[row.path] {
                    existing.count = max(existing.count, minCount)
                    if row.date > existing.lastUsed {
                        existing.lastUsed = row.date
                    }
                    queryMap[row.path] = existing
                } else {
                    queryMap[row.path] = UsageEntry(count: minCount, lastUsed: row.date)
                    Self.mergePathEntry(path: row.path, delta: 1, date: row.date, into: &data.byPath)
                }
                data.byQuery[row.query] = queryMap
                importedLatching += 1
            }

            data.alfredImported = true
            data.alfredImportVersion = Self.currentAlfredImportVersion
            cachedSnapshot = UsageSnapshot(byQuery: data.byQuery, byPath: data.byPath)
            return data
        }

        persistSynchronously(toPersist)

        return AlfredImportReport(
            alreadyImported: false,
            databaseFound: true,
            previousVersion: previousVersion,
            importVersion: Self.currentAlfredImportVersion,
            importedKnowledgeRows: importedKnowledge,
            importedLatchingRows: importedLatching,
            uniquePathsCount: toPersist.byPath.count
        )
    }

    /// Espera a que terminen las escrituras pendientes en segundo plano (útil en pruebas).
    public func flush() {
        writeQueue.sync {}
    }

    /// Convierte el timestamp de Alfred (`CFAbsoluteTime`, segundos desde 2001-01-01) a `Date`.
    public static func dateFromAlfredTimestamp(_ ts: Double) -> Date {
        guard ts > 0 else { return Date(timeIntervalSinceReferenceDate: 0) }
        return Date(timeIntervalSinceReferenceDate: ts)
    }

    private func schedulePersist(_ snapshotData: StoredData) {
        let url = fileURL
        writeQueue.async {
            Self.writeToDisk(snapshotData, url: url)
        }
    }

    private func persistSynchronously(_ snapshotData: StoredData) {
        let url = fileURL
        writeQueue.sync {
            Self.writeToDisk(snapshotData, url: url)
        }
    }

    private static func loadFromDisk(url: URL) -> StoredData? {
        guard let rawData = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(StoredData.self, from: rawData)
    }

    private static func writeToDisk(_ stored: StoredData, url: URL) {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        guard let encoded = try? encoder.encode(stored) else { return }
        try? encoded.write(to: url, options: .atomic)
    }

    private static func mergePathEntry(
        path: String,
        delta: Int,
        date: Date,
        into dict: inout [String: UsageEntry]
    ) {
        if var existing = dict[path] {
            existing.count += delta
            if date > existing.lastUsed {
                existing.lastUsed = date
            }
            dict[path] = existing
        } else {
            dict[path] = UsageEntry(count: delta, lastUsed: date)
        }
    }

    private static func mergeQueryEntry(
        query: String,
        path: String,
        delta: Int,
        date: Date,
        into dict: inout [String: [String: UsageEntry]]
    ) {
        var pathMap = dict[query] ?? [:]
        mergePathEntry(path: path, delta: delta, date: date, into: &pathMap)
        dict[query] = pathMap
    }

    private static func sqliteReadOnlyURI(forPath path: String) -> String {
        var encoded = ""
        encoded.reserveCapacity(path.count + 32)
        for scalar in path.unicodeScalars {
            switch scalar {
            case "%":
                encoded.append("%25")
            case "?":
                encoded.append("%3F")
            case "#":
                encoded.append("%23")
            case " ":
                encoded.append("%20")
            default:
                encoded.unicodeScalars.append(scalar)
            }
        }
        return "file:\(encoded)?mode=ro&immutable=1"
    }

    private static func columnText(_ stmt: OpaquePointer, index: Int32) -> String? {
        guard let cString = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cString)
    }
}
