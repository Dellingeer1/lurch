import Foundation

/// Contenido calculado para la cuadrícula de apps (sección 13.1 de docs/SPEC.md).
public struct AppGridContent: Sendable, Equatable {
    /// Hasta 6 apps frecuentes ordenadas por puntaje de uso descendente.
    public let frequent: [SearchCandidate]
    /// Todas las apps del catálogo (excluyendo Spotlight Light) en orden alfabético visible.
    public let all: [SearchCandidate]

    public static let empty = AppGridContent(frequent: [], all: [])

    public init(frequent: [SearchCandidate], all: [SearchCandidate]) {
        self.frequent = frequent
        self.all = all
    }
}

/// Lógica pura de ordenamiento y selección de apps frecuentes para la cuadrícula (sección 13.1).
public enum AppGrid {
    public static let maxFrequentCount = 6

    private static let oneDay: TimeInterval = 86_400
    private static let sevenDays: TimeInterval = 7 * 86_400
    private static let thirtyDays: TimeInterval = 30 * 86_400

    /// Construye el contenido de la cuadrícula: hasta 6 frecuentes por puntaje y todas en orden alfabético.
    public static func content(
        apps: [SearchCandidate],
        usage: UsageSnapshot = .empty,
        now: Date = Date(),
        excludingBundlePath: String? = nil
    ) -> AppGridContent {
        let excludedPath: String? = excludingBundlePath.flatMap { raw in
            guard !raw.isEmpty else { return nil }
            return UsageStore.normalizePath(raw)
        }

        let filtered: [SearchCandidate]
        if let excludedPath {
            filtered = apps.filter { UsageStore.normalizePath($0.path) != excludedPath }
        } else {
            filtered = apps
        }

        let allSorted = filtered.sorted(by: compareByDisplayName)

        var scored: [(candidate: SearchCandidate, score: Double)] = []
        scored.reserveCapacity(allSorted.count)
        for app in allSorted {
            let value = frequentScore(for: app, usage: usage, now: now)
            if value > 0 {
                scored.append((app, value))
            }
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            return compareByDisplayName(lhs.candidate, rhs.candidate)
        }

        let frequent = scored.prefix(maxFrequentCount).map(\.candidate)
        return AppGridContent(frequent: frequent, all: allSorted)
    }

    /// Puntaje de frecuentes: `log2(1 + max(useCount Spotlight, count UsageStore)) × peso(último uso)`.
    public static func frequentScore(
        for app: SearchCandidate,
        usage: UsageSnapshot,
        now: Date = Date()
    ) -> Double {
        let usageEntry = usage.byPath[app.path] ?? usage.byPath[UsageStore.normalizePath(app.path)]

        let spotlightCount = max(0, app.useCount ?? 0)
        let storeCount = max(0, usageEntry?.count ?? 0)
        let uses = max(spotlightCount, storeCount)
        guard uses > 0 else { return 0 }

        let mostRecent: Date?
        switch (app.lastUsed, usageEntry?.lastUsed) {
        case let (a?, b?):
            mostRecent = max(a, b)
        case let (a?, nil):
            mostRecent = a
        case let (nil, b?):
            mostRecent = b
        case (nil, nil):
            mostRecent = nil
        }

        let weight = recencyWeight(lastUsed: mostRecent, now: now)
        guard weight > 0 else { return 0 }

        return log2(Double(1 + uses)) * weight
    }

    /// Peso por antigüedad del último uso: ≤1d → 1,0; ≤7d → 0,7; ≤30d → 0,4; antes → 0,15; sin datos → 0.
    public static func recencyWeight(lastUsed: Date?, now: Date = Date()) -> Double {
        guard let lastUsed else { return 0 }
        let age = now.timeIntervalSince(lastUsed)
        if age <= oneDay {
            return 1.0
        }
        if age <= sevenDays {
            return 0.7
        }
        if age <= thirtyDays {
            return 0.4
        }
        return 0.15
    }

    private static func compareByDisplayName(_ lhs: SearchCandidate, _ rhs: SearchCandidate) -> Bool {
        let comparison = lhs.name.localizedStandardCompare(rhs.name)
        if comparison != .orderedSame {
            return comparison == .orderedAscending
        }
        return lhs.path < rhs.path
    }
}
