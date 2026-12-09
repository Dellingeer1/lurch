import Foundation

/// Elemento candidato a rankear (app, archivo o carpeta).
public struct SearchCandidate: Sendable, Equatable {
    public let name: String
    public let fsName: String
    public let path: String
    public let isApp: Bool
    public let lastUsed: Date?
    public let useCount: Int?
    public let webSearch: WebSearchRequest?

    public init(
        name: String,
        fsName: String,
        path: String,
        isApp: Bool,
        lastUsed: Date? = nil,
        useCount: Int? = nil,
        webSearch: WebSearchRequest? = nil
    ) {
        self.name = name
        self.fsName = fsName
        self.path = path
        self.isApp = isApp
        self.lastUsed = lastUsed
        self.useCount = useCount
        self.webSearch = webSearch
    }
}

/// Resultado puntuado por `Ranker`.
public struct RankedResult: Sendable, Equatable {
    public let candidate: SearchCandidate
    public let score: Double

    public init(candidate: SearchCandidate, score: Double) {
        self.candidate = candidate
        self.score = score
    }
}

/// Caché por ruta del análisis precalculado de nombres y penalizaciones de ruta (sección 5.4).
public final class CandidateAnalysisCache: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: AnalyzedCandidate] = [:]
    private let maxEntries: Int

    public init(maxEntries: Int = 8_192) {
        self.maxEntries = maxEntries
    }

    fileprivate func analyzed(for candidate: SearchCandidate) -> AnalyzedCandidate {
        if let cached = lock.withLock({ entries[candidate.path] }),
           cached.name == candidate.name,
           cached.fsName == candidate.fsName {
            return cached
        }

        let computed = AnalyzedCandidate(candidate: candidate)
        lock.withLock {
            if entries.count >= maxEntries {
                entries.removeAll(keepingCapacity: true)
            }
            entries[candidate.path] = computed
        }
        return computed
    }

    fileprivate func analyzedBatch(for candidates: [SearchCandidate]) -> [AnalyzedCandidate] {
        var resolved: [AnalyzedCandidate] = []
        resolved.reserveCapacity(candidates.count)

        lock.withLock {
            for candidate in candidates {
                if let cached = entries[candidate.path],
                   cached.name == candidate.name,
                   cached.fsName == candidate.fsName {
                    resolved.append(cached)
                } else {
                    if entries.count >= maxEntries {
                        entries.removeAll(keepingCapacity: true)
                    }
                    let computed = AnalyzedCandidate(candidate: candidate)
                    entries[candidate.path] = computed
                    resolved.append(computed)
                }
            }
        }

        return resolved
    }

    public func removeAll() {
        lock.withLock { entries.removeAll(keepingCapacity: true) }
    }
}

/// Puntuación pura de candidatos según la sección 6 de docs/SPEC.md.
public enum Ranker {
    /// Caché compartida para el análisis precalculado por ruta.
    public static let sharedCache = CandidateAnalysisCache()

    private static let sevenDays: TimeInterval = 7 * 86_400
    private static let thirtyDays: TimeInterval = 30 * 86_400

    /// Componentes de ruta penalizados por ser dependencias, cachés o artefactos generados.
    public static let penalizedPathComponents: Set<String> = [
        "Library",
        "node_modules",
        ".build",
        "target",
        "vendor",
        "Pods",
        "DerivedData",
        "__pycache__",
        "site-packages",
        "venv",
        ".venv",
        "dist",
        "build",
    ]

    /// Filtra, puntúa y ordena los candidatos para `query`, devolviendo hasta `limit` resultados.
    public static func rank(
        candidates: [SearchCandidate],
        query: String,
        usage: UsageSnapshot = .empty,
        now: Date = Date(),
        limit: Int = 50,
        cache: CandidateAnalysisCache? = sharedCache
    ) -> [RankedResult] {
        let queryTokens = TextNormalizer.tokens(query)
        guard !queryTokens.isEmpty, limit > 0 else {
            return []
        }

        let compiledQuery = CompiledQuery(tokens: queryTokens)
        let latchingCounts = buildLatchingCounts(
            normalizedQuery: compiledQuery.fullQuery,
            usage: usage
        )

        let analyzedBatch = cache?.analyzedBatch(for: candidates)
            ?? candidates.map(AnalyzedCandidate.init)

        var scored: [(candidate: SearchCandidate, analyzed: AnalyzedCandidate, score: Double)] = []
        scored.reserveCapacity(min(candidates.count, limit))

        let hasLatching = !latchingCounts.isEmpty
        let hasPathUsage = !usage.byPath.isEmpty

        for index in 0..<candidates.count {
            let candidate = candidates[index]
            let analyzed = analyzedBatch[index]
            guard let totalScore = score(
                candidate: candidate,
                analyzed: analyzed,
                query: compiledQuery,
                latchingCount: hasLatching ? latchingCounts[candidate.path] : nil,
                totalChoices: hasPathUsage ? usage.byPath[candidate.path]?.count : nil,
                now: now
            ) else {
                continue
            }
            scored.append((candidate, analyzed, totalScore))
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            if lhs.analyzed.nameCount != rhs.analyzed.nameCount {
                return lhs.analyzed.nameCount < rhs.analyzed.nameCount
            }
            if lhs.analyzed.pathCount != rhs.analyzed.pathCount {
                return lhs.analyzed.pathCount < rhs.analyzed.pathCount
            }
            let cmp = AnalyzedTarget.compare(lhs.analyzed.nameTarget.utf8, rhs.analyzed.nameTarget.utf8)
            if cmp != 0 {
                return cmp < 0
            }
            return lhs.candidate.path < rhs.candidate.path
        }

        let finalCount = min(scored.count, limit)
        var results: [RankedResult] = []
        results.reserveCapacity(finalCount)
        for index in 0..<finalCount {
            results.append(RankedResult(candidate: scored[index].candidate, score: scored[index].score))
        }
        return results
    }

    /// Calcula el puntaje total de un candidato, o `nil` si no coincide con todos los tokens.
    public static func score(
        candidate: SearchCandidate,
        query: String,
        usage: UsageSnapshot = .empty,
        now: Date = Date(),
        cache: CandidateAnalysisCache? = sharedCache
    ) -> Double? {
        let queryTokens = TextNormalizer.tokens(query)
        guard !queryTokens.isEmpty else { return nil }

        let compiledQuery = CompiledQuery(tokens: queryTokens)
        let analyzed = cache?.analyzed(for: candidate) ?? AnalyzedCandidate(candidate: candidate)
        let latchingCount = bestLatchingCount(
            forPath: candidate.path,
            normalizedQuery: compiledQuery.fullQuery,
            usage: usage
        )
        return score(
            candidate: candidate,
            analyzed: analyzed,
            query: compiledQuery,
            latchingCount: latchingCount,
            totalChoices: usage.byPath[candidate.path]?.count,
            now: now
        )
    }

    /// Evalúa si una ruta contiene algún componente penalizado (comparación por componente, no por subcadena).
    /// Excepciones a `Library`: `~/Library/CloudStorage/`, `~/Library/Mobile Documents/` y los `.app`
    /// directamente dentro de `/System/Library/CoreServices/` (p. ej. Finder).
    public static func isPenalizedPath(_ path: String) -> Bool {
        let components = path.split(separator: "/")
        let count = components.count

        for index in 0..<count {
            let component = components[index]

            if component.first == "." {
                return true
            }

            switch component {
            case "Library":
                if isExemptLibraryPath(components: components, libraryIndex: index) {
                    continue
                }
                return true
            case "node_modules", "target", "vendor", "Pods",
                 "DerivedData", "__pycache__", "site-packages", "venv",
                 "dist", "build":
                return true
            case "go":
                if index + 2 < count,
                   components[index + 1] == "pkg",
                   components[index + 2] == "mod" {
                    return true
                }
            default:
                if index + 1 < count,
                   component.hasSuffix(".app"),
                   components[index + 1] == "Contents" {
                    return true
                }
            }
        }

        return false
    }

    private static func isExemptLibraryPath(components: [Substring], libraryIndex: Int) -> Bool {
        let count = components.count

        // ~/Library/CloudStorage/... o ~/Library/Mobile Documents/...
        if libraryIndex == 2,
           components[0] == "Users",
           libraryIndex + 1 < count {
            let next = components[libraryIndex + 1]
            if next == "CloudStorage" || next == "Mobile Documents" {
                return true
            }
        }

        // .app directamente dentro de /System/Library/CoreServices/ (p. ej. Finder.app)
        if libraryIndex == 1,
           count == 4,
           components[0] == "System",
           components[2] == "CoreServices",
           components[3].hasSuffix(".app") {
            return true
        }

        return false
    }

    private static func score(
        candidate: SearchCandidate,
        analyzed: AnalyzedCandidate,
        query: CompiledQuery,
        latchingCount: Int?,
        totalChoices: Int?,
        now: Date
    ) -> Double? {
        let nameScore = baseScore(for: analyzed.nameTarget, query: query)
        let fsNameScore: Double? = if let fsTarget = analyzed.fsNameTarget {
            baseScore(for: fsTarget, query: query)
        } else {
            nameScore
        }

        let bestBase: Double
        switch (nameScore, fsNameScore) {
        case let (a?, b?):
            bestBase = max(a, b)
        case let (a?, nil):
            bestBase = a
        case let (nil, b?):
            bestBase = b
        case (nil, nil):
            return nil
        }

        var total = bestBase

        if candidate.isApp {
            total += 40
        }

        if let lastUsed = candidate.lastUsed {
            let age = now.timeIntervalSince(lastUsed)
            if age <= sevenDays {
                total += 15
            } else if age <= thirtyDays {
                total += 8
            }
        }

        // Uso según macOS (`kMDItemUseCount`): +min(25, 6·log2(1 + useCount))
        if let useCount = candidate.useCount, useCount > 0 {
            total += min(25.0, 6.0 * log2(Double(1 + useCount)))
        }

        // Aprendizaje por consulta (latching): +min(80, 40 + 20·log2(veces))
        if let latchingCount, latchingCount > 0 {
            total += min(80.0, 40.0 + 20.0 * log2(Double(latchingCount)))
        }

        // Aprendizaje general: +min(30, 10·log2(1 + veces elegida en total))
        if let totalChoices, totalChoices > 0 {
            total += min(30.0, 10.0 * log2(Double(1 + totalChoices)))
        }

        if analyzed.isPenalizedPath {
            total -= 40
        }

        total -= analyzed.depthPenalty

        return total
    }

    private static func buildLatchingCounts(
        normalizedQuery: String,
        usage: UsageSnapshot
    ) -> [String: Int] {
        guard !normalizedQuery.isEmpty, !usage.byQuery.isEmpty else { return [:] }
        var bestByPath: [String: Int] = [:]

        for (savedQuery, pathMap) in usage.byQuery {
            guard !savedQuery.isEmpty,
                  savedQuery.hasPrefix(normalizedQuery) || normalizedQuery.hasPrefix(savedQuery) else {
                continue
            }
            for (path, entry) in pathMap where entry.count > 0 {
                if let existing = bestByPath[path] {
                    if entry.count > existing {
                        bestByPath[path] = entry.count
                    }
                } else {
                    bestByPath[path] = entry.count
                }
            }
        }

        return bestByPath
    }

    private static func bestLatchingCount(
        forPath path: String,
        normalizedQuery: String,
        usage: UsageSnapshot
    ) -> Int? {
        guard !normalizedQuery.isEmpty, !usage.byQuery.isEmpty else { return nil }
        var best: Int?
        for (savedQuery, pathMap) in usage.byQuery {
            guard !savedQuery.isEmpty,
                  savedQuery.hasPrefix(normalizedQuery) || normalizedQuery.hasPrefix(savedQuery),
                  let entry = pathMap[path],
                  entry.count > 0 else {
                continue
            }
            best = max(best ?? 0, entry.count)
        }
        return best
    }

    private static func baseScore(for target: AnalyzedTarget, query: CompiledQuery) -> Double? {
        guard !target.utf8.isEmpty else { return nil }

        // Coincidencia exacta contra la consulta completa (nombre completo o sin extensión).
        if target.utf8 == query.fullQueryUTF8 || target.withoutExtUTF8 == query.fullQueryUTF8 {
            return 100
        }

        var tokenSum: Double = 0
        let allowAcronym = query.tokens.count == 1

        for token in query.tokens {
            guard let points = tokenScore(
                token: token,
                target: target,
                allowAcronym: allowAcronym
            ) else {
                return nil
            }
            tokenSum += points
        }

        return tokenSum / Double(query.tokens.count)
    }

    private static func tokenScore(
        token: CompiledToken,
        target: AnalyzedTarget,
        allowAcronym: Bool
    ) -> Double? {
        if target.hasPrefix(token.utf8) {
            return 80
        }

        if target.hasWordPrefix(token.utf8) {
            return 60
        }

        if allowAcronym, token.scalars.count >= 2, matchesAcronym(token.scalars, initials: target.wordInitials) {
            return 50
        }

        if target.contains(token.utf8) {
            return 30
        }

        return nil
    }

    private static func matchesAcronym(_ tokenScalars: [UInt32], initials: [UInt32]) -> Bool {
        guard tokenScalars.count <= initials.count else { return false }
        var tokenIndex = 0
        for initial in initials {
            if initial == tokenScalars[tokenIndex] {
                tokenIndex += 1
                if tokenIndex == tokenScalars.count {
                    return true
                }
            }
        }
        return false
    }
}

// MARK: - Estructuras precalculadas para ranking rápido (< 3 ms en 1 000 candidatos)

private struct CompiledToken {
    let utf8: [UInt8]
    let scalars: [UInt32]

    init(_ token: String) {
        self.utf8 = Array(token.utf8)
        self.scalars = token.unicodeScalars.map(\.value)
    }
}

private struct CompiledQuery {
    let fullQuery: String
    let fullQueryUTF8: [UInt8]
    let tokens: [CompiledToken]

    init(tokens: [String]) {
        let joined = tokens.joined(separator: " ")
        self.fullQuery = joined
        self.fullQueryUTF8 = Array(joined.utf8)
        self.tokens = tokens.map(CompiledToken.init)
    }
}

private final class AnalyzedCandidate: Sendable {
    let name: String
    let fsName: String
    let nameCount: Int
    let pathCount: Int
    let nameTarget: AnalyzedTarget
    let fsNameTarget: AnalyzedTarget?
    let isPenalizedPath: Bool
    let depthPenalty: Double

    init(candidate: SearchCandidate) {
        self.name = candidate.name
        self.fsName = candidate.fsName
        self.nameCount = candidate.name.count
        self.pathCount = candidate.path.count
        self.nameTarget = AnalyzedTarget(candidate.name)
        self.fsNameTarget = candidate.fsName == candidate.name ? nil : AnalyzedTarget(candidate.fsName)
        self.isPenalizedPath = Ranker.isPenalizedPath(candidate.path)
        let depth = candidate.path.split(separator: "/").count
        self.depthPenalty = depth > 4 ? Double(min(10, depth - 4)) : 0
    }
}

/// Representación precalculada en UTF-8 y escalares Unicode de un nombre con fronteras de palabra.
private struct AnalyzedTarget: Sendable {
    let utf8: [UInt8]
    let withoutExtUTF8: [UInt8]
    let wordStartOffsets: [Int]
    let wordInitials: [UInt32]

    init(_ raw: String) {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(raw.utf8.count)
        var starts: [Int] = []
        var initials: [UInt32] = []

        var previous: Character?
        for ch in raw {
            let isSeparator = Self.isWordSeparator(ch)
            let isBoundary: Bool
            if isSeparator {
                isBoundary = false
            } else if let prev = previous {
                isBoundary = Self.isWordSeparator(prev)
                    || (prev.isLowercase && ch.isUppercase)
                    || (prev.isLetter && ch.isNumber)
                    || (prev.isNumber && ch.isLetter)
            } else {
                isBoundary = true
            }

            let folded = TextNormalizer.normalize(String(ch))
            let startOffset = bytes.count
            bytes.append(contentsOf: folded.utf8)

            if isBoundary, let firstScalar = folded.unicodeScalars.first {
                starts.append(startOffset)
                initials.append(firstScalar.value)
            }

            previous = ch
        }

        self.utf8 = bytes
        self.withoutExtUTF8 = Self.removingExtensionUTF8(from: bytes)
        self.wordStartOffsets = starts
        self.wordInitials = initials
    }

    @inline(__always)
    func hasPrefix(_ needle: [UInt8]) -> Bool {
        let count = needle.count
        guard count <= utf8.count else { return false }
        return utf8.withUnsafeBufferPointer { hay in
            needle.withUnsafeBufferPointer { ndl in
                guard let h = hay.baseAddress, let n = ndl.baseAddress else { return false }
                return memcmp(h, n, count) == 0
            }
        }
    }

    @inline(__always)
    func hasWordPrefix(_ needle: [UInt8]) -> Bool {
        let count = needle.count
        let total = utf8.count
        return utf8.withUnsafeBufferPointer { hay in
            needle.withUnsafeBufferPointer { ndl in
                guard let h = hay.baseAddress, let n = ndl.baseAddress else { return false }
                for start in wordStartOffsets {
                    guard start + count <= total else { continue }
                    if memcmp(h + start, n, count) == 0 {
                        return true
                    }
                }
                return false
            }
        }
    }

    @inline(__always)
    func contains(_ needle: [UInt8]) -> Bool {
        let count = needle.count
        let total = utf8.count
        guard count > 0, count <= total else { return false }
        return utf8.withUnsafeBufferPointer { hay in
            needle.withUnsafeBufferPointer { ndl in
                guard let h = hay.baseAddress, let n = ndl.baseAddress else { return false }
                return memmem(h, total, n, count) != nil
            }
        }
    }

    @inline(__always)
    static func compare(_ lhs: [UInt8], _ rhs: [UInt8]) -> Int32 {
        let minLen = min(lhs.count, rhs.count)
        if minLen > 0 {
            let res = lhs.withUnsafeBufferPointer { a in
                rhs.withUnsafeBufferPointer { b in
                    memcmp(a.baseAddress!, b.baseAddress!, minLen)
                }
            }
            if res != 0 { return res }
        }
        if lhs.count < rhs.count { return -1 }
        if lhs.count > rhs.count { return 1 }
        return 0
    }

    private static func removingExtensionUTF8(from bytes: [UInt8]) -> [UInt8] {
        let dot: UInt8 = 0x2E // '.'
        guard bytes.count > 2 else { return bytes }
        var index = bytes.count - 1
        while index > 0 {
            if bytes[index] == dot {
                if index < bytes.count - 1 {
                    return Array(bytes[..<index])
                }
                return bytes
            }
            index -= 1
        }
        return bytes
    }

    private static func isWordSeparator(_ ch: Character) -> Bool {
        ch.isWhitespace || ch == "-" || ch == "_" || ch == "." || ch == "(" || ch == "["
    }
}
