import CoreServices
import Foundation

/// Metadatos de uso en Spotlight (`kMDItemUseCount` y `kMDItemLastUsedDate`) para una aplicación.
public struct AppUsageMetadata: Sendable, Equatable {
    public let useCount: Int?
    public let lastUsed: Date?

    public init(useCount: Int?, lastUsed: Date?) {
        self.useCount = useCount
        self.lastUsed = lastUsed
    }
}

/// Construcción y ejecución de consultas Spotlight en dos etapas mediante la API C `MDQuery` (sección 5.2).
public enum SpotlightQuery {
    public static let defaultMaxCount = 400
    public static let applicationBundleQuery = #"kMDItemContentType == "com.apple.application-bundle""#
    // kMDItemUseCount no tiene constante pública en MDItem.h, pero Spotlight lo expone por nombre.
    private static let useCountKey = "kMDItemUseCount"

    /// Máximo de resultados adaptativo según el largo de la consulta (sección 5.2):
    /// 3 caracteres → 250, 4 o más → 400.
    public static func maxCount(forQueryLength length: Int) -> Int {
        switch length {
        case ...3:
            return 250
        default:
            return defaultMaxCount
        }
    }

    /// Escapa `\`, `"`, `*` y `?` con barra invertida para predicados de `MDQuery`.
    public static func escapeToken(_ token: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(token.count)
        for ch in token {
            switch ch {
            case "\\", "\"", "*", "?":
                escaped.append("\\")
                escaped.append(ch)
            default:
                escaped.append(ch)
            }
        }
        return escaped
    }

    /// Etapa A (inicio de palabra en `kMDItemDisplayName`, desde 3 caracteres).
    public static func buildStageAQuery(tokens: [String]) -> String? {
        let nonEmpty = tokens.filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else { return nil }
        return nonEmpty
            .map { "kMDItemDisplayName == \"\(escapeToken($0))*\"cdw" }
            .joined(separator: " && ")
    }

    /// Etapa B (subcadena en `kMDItemFSName`, desde 3 caracteres).
    public static func buildStageBQuery(tokens: [String]) -> String? {
        let nonEmpty = tokens.filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else { return nil }
        return nonEmpty
            .map { "kMDItemFSName == \"*\(escapeToken($0))*\"cd" }
            .joined(separator: " && ")
    }

    /// Ejecuta la etapa A de forma síncrona (llamar en una cola en segundo plano).
    public static func executeStageA(
        tokens: [String],
        maxCount: Int = defaultMaxCount
    ) -> [SearchCandidate] {
        guard let queryString = buildStageAQuery(tokens: tokens) else { return [] }
        return execute(queryString: queryString, maxCount: maxCount)
    }

    /// Ejecuta la etapa B de forma síncrona (llamar en una cola en segundo plano).
    public static func executeStageB(
        tokens: [String],
        maxCount: Int = defaultMaxCount
    ) -> [SearchCandidate] {
        guard let queryString = buildStageBQuery(tokens: tokens) else { return [] }
        return execute(queryString: queryString, maxCount: maxCount)
    }

    /// Construye un candidato para una ruta conocida verificando existencia y leyendo metadatos de Spotlight.
    /// Llamar en segundo plano (sección 5.5).
    public static func candidate(forPath path: String) -> SearchCandidate? {
        let standardizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: standardizedPath) else {
            return nil
        }

        let attributeNames = [
            kMDItemDisplayName,
            kMDItemFSName,
            kMDItemLastUsedDate,
            useCountKey as CFString,
            kMDItemContentType,
        ] as CFArray

        var rawAttrs: [String: Any] = [:]
        if let item = MDItemCreate(kCFAllocatorDefault, standardizedPath as CFString),
           let attrs = MDItemCopyAttributes(item, attributeNames) as? [String: Any] {
            rawAttrs = attrs
        }

        let fsNameKey = kMDItemFSName as String
        let displayNameKey = kMDItemDisplayName as String
        let lastUsedKey = kMDItemLastUsedDate as String
        let contentTypeKey = kMDItemContentType as String

        let fsName = (rawAttrs[fsNameKey] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (standardizedPath as NSString).lastPathComponent
        let rawDisplayName = (rawAttrs[displayNameKey] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? fileManager.displayName(atPath: standardizedPath)
        let contentType = rawAttrs[contentTypeKey] as? String
        let isApp = contentType == "com.apple.application-bundle"
            || standardizedPath.lowercased().hasSuffix(".app")
        let lastUsed = rawAttrs[lastUsedKey] as? Date
        let useCount = (rawAttrs[useCountKey] as? NSNumber)?.intValue

        let visibleName = formatVisibleName(
            displayName: rawDisplayName.isEmpty ? fsName : rawDisplayName,
            fsName: fsName,
            isApp: isApp
        )

        return SearchCandidate(
            name: visibleName,
            fsName: fsName,
            path: standardizedPath,
            isApp: isApp,
            lastUsed: lastUsed,
            useCount: useCount
        )
    }

    /// Consulta síncrona única de Spotlight para leer `kMDItemUseCount` y `kMDItemLastUsedDate`
    /// de todos los bundles de aplicaciones (`com.apple.application-bundle`), indexados por ruta normalizada (sección 13.1).
    /// Llamar en una cola en segundo plano. Si la consulta falla, devuelve un diccionario vacío.
    public static func fetchAppUsageMetadata() -> [String: AppUsageMetadata] {
        guard let query = MDQueryCreate(kCFAllocatorDefault, applicationBundleQuery as CFString, nil, nil) else {
            return [:]
        }

        let succeeded = MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
        defer { MDQueryStop(query) }
        guard succeeded else { return [:] }

        let count = MDQueryGetResultCount(query)
        guard count > 0 else { return [:] }

        let lastUsedKey = kMDItemLastUsedDate as String
        let attributeNames = [
            kMDItemLastUsedDate,
            useCountKey as CFString,
        ] as CFArray

        var result: [String: AppUsageMetadata] = [:]
        result.reserveCapacity(count)

        for index in 0..<count {
            guard let rawResult = MDQueryGetResultAtIndex(query, index) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(rawResult).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String,
                  !path.isEmpty else {
                continue
            }

            let rawAttrs = (MDItemCopyAttributes(item, attributeNames) as? [String: Any]) ?? [:]
            let lastUsed = rawAttrs[lastUsedKey] as? Date
            let useCount = (rawAttrs[useCountKey] as? NSNumber)?.intValue
            guard useCount != nil || lastUsed != nil else { continue }

            let normalizedPath = UsageStore.normalizePath(path)
            if let existing = result[normalizedPath] {
                let mergedCount: Int? = switch (existing.useCount, useCount) {
                case let (a?, b?): max(a, b)
                case let (a?, nil): a
                case let (nil, b?): b
                case (nil, nil): nil
                }
                let mergedDate: Date? = switch (existing.lastUsed, lastUsed) {
                case let (a?, b?): max(a, b)
                case let (a?, nil): a
                case let (nil, b?): b
                case (nil, nil): nil
                }
                result[normalizedPath] = AppUsageMetadata(useCount: mergedCount, lastUsed: mergedDate)
            } else {
                result[normalizedPath] = AppUsageMetadata(useCount: useCount, lastUsed: lastUsed)
            }
        }

        return result
    }

    /// Ejecuta una consulta `MDQuery` síncrona y extrae los candidatos.
    public static func execute(
        queryString: String,
        maxCount: Int = defaultMaxCount
    ) -> [SearchCandidate] {
        guard let query = MDQueryCreate(kCFAllocatorDefault, queryString as CFString, nil, nil) else {
            return []
        }

        MDQuerySetMaxCount(query, maxCount)
        let succeeded = MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
        defer { MDQueryStop(query) }
        guard succeeded else { return [] }

        let count = MDQueryGetResultCount(query)
        guard count > 0 else { return [] }

        let displayNameKey = kMDItemDisplayName as String
        let fsNameKey = kMDItemFSName as String
        let lastUsedKey = kMDItemLastUsedDate as String
        let contentTypeKey = kMDItemContentType as String
        let attributeNames = [
            kMDItemDisplayName,
            kMDItemFSName,
            kMDItemLastUsedDate,
            useCountKey as CFString,
            kMDItemContentType,
        ] as CFArray

        var candidates: [SearchCandidate] = []
        candidates.reserveCapacity(count)

        for index in 0..<count {
            guard let rawResult = MDQueryGetResultAtIndex(query, index) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(rawResult).takeUnretainedValue()
            // kMDItemPath es un atributo virtual: MDItemCopyAttribute lo resuelve siempre,
            // mientras que MDItemCopyAttributes puede omitirlo en algunos archivos.
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String,
                  !path.isEmpty else {
                continue
            }

            let rawAttrs = (MDItemCopyAttributes(item, attributeNames) as? [String: Any]) ?? [:]

            let standardizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
            let fsName = (rawAttrs[fsNameKey] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (standardizedPath as NSString).lastPathComponent
            let rawDisplayName = (rawAttrs[displayNameKey] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? fsName
            let contentType = rawAttrs[contentTypeKey] as? String
            let isApp = contentType == "com.apple.application-bundle"
                || standardizedPath.lowercased().hasSuffix(".app")
            let lastUsed = rawAttrs[lastUsedKey] as? Date
            let useCount = (rawAttrs[useCountKey] as? NSNumber)?.intValue

            let visibleName = formatVisibleName(
                displayName: rawDisplayName,
                fsName: fsName,
                isApp: isApp
            )

            candidates.append(
                SearchCandidate(
                    name: visibleName,
                    fsName: fsName,
                    path: standardizedPath,
                    isApp: isApp,
                    lastUsed: lastUsed,
                    useCount: useCount
                )
            )
        }

        return candidates
    }

    private static func formatVisibleName(displayName: String, fsName: String, isApp: Bool) -> String {
        if isApp {
            if displayName.lowercased().hasSuffix(".app") {
                return String(displayName.dropLast(4))
            }
            return displayName
        }

        // En archivos, asegurar que el nombre visible conserve la extensión si existe en disco.
        let ext = (fsName as NSString).pathExtension
        guard !ext.isEmpty else { return displayName }
        if displayName.lowercased().hasSuffix(".\(ext.lowercased())") {
            return displayName
        }
        return "\(displayName).\(ext)"
    }
}
