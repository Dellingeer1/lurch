import Foundation

/// Elemento candidato a rankear (app o archivo).
public struct SearchCandidate: Sendable, Equatable {
    public let name: String
    public let fsName: String
    public let path: String
    public let isApp: Bool
    public let lastUsed: Date?

    public init(
        name: String,
        fsName: String,
        path: String,
        isApp: Bool,
        lastUsed: Date? = nil
    ) {
        self.name = name
        self.fsName = fsName
        self.path = path
        self.isApp = isApp
        self.lastUsed = lastUsed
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

/// Puntuación pura de candidatos según la sección 6 de docs/SPEC.md.
public enum Ranker {
    private static let sevenDays: TimeInterval = 7 * 86_400
    private static let thirtyDays: TimeInterval = 30 * 86_400

    /// Filtra, puntúa y ordena los candidatos para `query`, devolviendo hasta `limit` resultados.
    public static func rank(
        candidates: [SearchCandidate],
        query: String,
        now: Date = Date(),
        limit: Int = 50
    ) -> [RankedResult] {
        let queryTokens = TextNormalizer.tokens(query)
        guard !queryTokens.isEmpty, limit > 0 else {
            return []
        }
        let normalizedFullQuery = queryTokens.joined(separator: " ")

        var results: [RankedResult] = []
        results.reserveCapacity(min(candidates.count, limit))

        for candidate in candidates {
            guard let totalScore = score(
                candidate: candidate,
                queryTokens: queryTokens,
                normalizedFullQuery: normalizedFullQuery,
                now: now
            ) else {
                continue
            }
            results.append(RankedResult(candidate: candidate, score: totalScore))
        }

        results.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            if lhs.candidate.name.count != rhs.candidate.name.count {
                return lhs.candidate.name.count < rhs.candidate.name.count
            }
            if lhs.candidate.path.count != rhs.candidate.path.count {
                return lhs.candidate.path.count < rhs.candidate.path.count
            }
            let nameOrder = lhs.candidate.name.localizedCaseInsensitiveCompare(rhs.candidate.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.candidate.path < rhs.candidate.path
        }

        if results.count > limit {
            results.removeSubrange(limit...)
        }
        return results
    }

    /// Calcula el puntaje total de un candidato, o `nil` si no coincide con todos los tokens.
    public static func score(
        candidate: SearchCandidate,
        query: String,
        now: Date = Date()
    ) -> Double? {
        let queryTokens = TextNormalizer.tokens(query)
        guard !queryTokens.isEmpty else { return nil }
        return score(
            candidate: candidate,
            queryTokens: queryTokens,
            normalizedFullQuery: queryTokens.joined(separator: " "),
            now: now
        )
    }

    private static func score(
        candidate: SearchCandidate,
        queryTokens: [String],
        normalizedFullQuery: String,
        now: Date
    ) -> Double? {
        let nameScore = baseScore(
            for: candidate.name,
            queryTokens: queryTokens,
            normalizedFullQuery: normalizedFullQuery
        )
        let fsNameScore: Double?
        if candidate.fsName == candidate.name {
            fsNameScore = nameScore
        } else {
            fsNameScore = baseScore(
                for: candidate.fsName,
                queryTokens: queryTokens,
                normalizedFullQuery: normalizedFullQuery
            )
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

        if isPenalizedPath(candidate.path) {
            total -= 40
        }

        let depth = candidate.path.split(separator: "/").count
        if depth > 4 {
            total -= Double(min(10, depth - 4))
        }

        return total
    }

    private static func baseScore(
        for rawTarget: String,
        queryTokens: [String],
        normalizedFullQuery: String
    ) -> Double? {
        guard !rawTarget.isEmpty else { return nil }

        let normalizedTarget = TextNormalizer.normalize(rawTarget)
        let normalizedWithoutExt = TextNormalizer.normalize(removingExtension(from: rawTarget))

        // Coincidencia exacta contra la consulta completa (nombre completo o sin extensión).
        if normalizedTarget == normalizedFullQuery || normalizedWithoutExt == normalizedFullQuery {
            return 100
        }

        let analyzed = AnalyzedTarget(rawTarget)
        var tokenSum: Double = 0
        let allowAcronym = queryTokens.count == 1

        for token in queryTokens {
            guard let points = tokenScore(
                token: token,
                analyzed: analyzed,
                allowAcronym: allowAcronym
            ) else {
                return nil
            }
            tokenSum += points
        }

        return tokenSum / Double(queryTokens.count)
    }

    private static func tokenScore(
        token: String,
        analyzed: AnalyzedTarget,
        allowAcronym: Bool
    ) -> Double? {
        if analyzed.normalized.hasPrefix(token) {
            return 80
        }

        let tokenChars = Array(token)
        if analyzed.hasWordPrefix(tokenChars) {
            return 60
        }

        if allowAcronym, tokenChars.count >= 2, matchesAcronym(tokenChars, initials: analyzed.wordInitials) {
            return 50
        }

        if analyzed.normalized.contains(token) {
            return 30
        }

        return nil
    }

    private static func matchesAcronym(_ tokenChars: [Character], initials: [Character]) -> Bool {
        guard tokenChars.count <= initials.count else { return false }
        var tokenIndex = 0
        for initial in initials {
            if initial == tokenChars[tokenIndex] {
                tokenIndex += 1
                if tokenIndex == tokenChars.count {
                    return true
                }
            }
        }
        return false
    }

    private static func removingExtension(from name: String) -> String {
        guard let dotIndex = name.lastIndex(of: "."),
              dotIndex != name.startIndex,
              name.index(after: dotIndex) != name.endIndex else {
            return name
        }
        return String(name[..<dotIndex])
    }

    private static func isPenalizedPath(_ path: String) -> Bool {
        path.contains("/Library/")
            || path.contains("/node_modules/")
            || path.contains("/.")
            || path.contains(".app/Contents/")
    }
}

/// Representación precalculada de un nombre con fronteras de palabra en el texto original.
private struct AnalyzedTarget {
    let normalized: String
    let normalizedChars: [Character]
    let wordStartIndices: [Int]
    let wordInitials: [Character]

    init(_ raw: String) {
        var chars: [Character] = []
        chars.reserveCapacity(raw.count)
        var starts: [Int] = []
        var initials: [Character] = []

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
            let startIndex = chars.count
            chars.append(contentsOf: folded)

            if isBoundary, startIndex < chars.count {
                starts.append(startIndex)
                initials.append(chars[startIndex])
            }

            previous = ch
        }

        self.normalized = String(chars)
        self.normalizedChars = chars
        self.wordStartIndices = starts
        self.wordInitials = initials
    }

    func hasWordPrefix(_ tokenChars: [Character]) -> Bool {
        let count = tokenChars.count
        let total = normalizedChars.count
        for start in wordStartIndices {
            guard start + count <= total else { continue }
            var matched = true
            for offset in 0..<count {
                if normalizedChars[start + offset] != tokenChars[offset] {
                    matched = false
                    break
                }
            }
            if matched {
                return true
            }
        }
        return false
    }

    private static func isWordSeparator(_ ch: Character) -> Bool {
        ch.isWhitespace || ch == "-" || ch == "_" || ch == "." || ch == "(" || ch == "["
    }
}
