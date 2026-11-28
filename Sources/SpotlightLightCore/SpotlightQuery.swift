import CoreServices
import Foundation

/// Construcción y ejecución de consultas Spotlight en dos etapas mediante la API C `MDQuery` (sección 5.2).
public enum SpotlightQuery {
    public static let defaultMaxCount = 400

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

    /// Etapa A (inicio de palabra en `kMDItemDisplayName`, desde 2 caracteres).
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
                    lastUsed: lastUsed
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
