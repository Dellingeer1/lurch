import Foundation
import os
import SpotlightLightCore

/// Orquesta catálogo de apps, Spotlight en dos etapas, ranking, debounce de 30 ms y generaciones.
@MainActor
final class SearchController {
    private let logger = Logger(subsystem: "local.spotlight-light", category: "search")
    private let debugMode: Bool
    private let backgroundQueue = DispatchQueue(label: "local.spotlight-light.search", qos: .userInitiated)

    private var appCandidates: [SearchCandidate] = []
    private var appPaths = Set<String>()
    private var stageAFiles: [SearchCandidate] = []
    private var stageBFiles: [SearchCandidate] = []

    private var currentQuery: String = ""
    private var generation: UInt64 = 0
    private var debounceTask: Task<Void, Never>?

    /// Recibe los resultados rankeados y si debe conservarse la fila seleccionada.
    var onResults: (([RankedResult], Bool) -> Void)?

    init(debugMode: Bool) {
        self.debugMode = debugMode
    }

    /// Re-escanea el catálogo de aplicaciones en segundo plano.
    func refreshAppCatalog() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let (apps, elapsedMs) = await self.runOnBackgroundQueue {
                let start = CFAbsoluteTimeGetCurrent()
                let scanned = AppCatalog.scan()
                let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                return (scanned, ms)
            }
            self.appCandidates = apps
            self.appPaths = Set(apps.map(\.path))

            if self.debugMode {
                let formattedMs = String(format: "%.1f", elapsedMs)
                self.logger.info("Catálogo de apps actualizado: \(formattedMs, privacy: .public) ms (\(apps.count) apps)")
            }

            // Si hay una consulta activa (p. ej. al arrancar con --query), recalcular con las apps recién cargadas.
            let trimmed = self.currentQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let (ranked, rankMs) = self.rankMergedCandidates(query: trimmed)
                if self.debugMode {
                    let formattedRank = String(format: "%.2f", rankMs)
                    self.logger.info("Ranking tras refrescar apps: \(formattedRank, privacy: .public) ms (\(ranked.count) resultados)")
                }
                self.onResults?(ranked, true)
            }
        }
    }

    /// Actualiza la consulta activa, incrementa la generación y dispara apps + Spotlight en dos etapas.
    func updateQuery(_ rawQuery: String) {
        generation &+= 1
        let activeGeneration = generation

        debounceTask?.cancel()
        debounceTask = nil

        currentQuery = rawQuery
        stageAFiles = []
        stageBFiles = []

        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = TextNormalizer.tokens(trimmed)
        guard !tokens.isEmpty else {
            onResults?([], false)
            return
        }

        // Apps: instantáneo en memoria desde 1 carácter.
        let (appRanked, appRankMs) = rankCandidates(appCandidates, query: trimmed)
        if debugMode {
            let formattedRank = String(format: "%.2f", appRankMs)
            logger.info("Ranking apps: \(formattedRank, privacy: .public) ms (\(appRanked.count) resultados)")
        }
        onResults?(appRanked, false)

        // Archivos vía Spotlight (etapa A desde 2 caracteres, etapa B desde 3 tras A).
        guard trimmed.count >= 2 else { return }

        debounceTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(30))
            } catch {
                return
            }

            guard let self, !Task.isCancelled, self.generation == activeGeneration else { return }

            // Etapa A
            let (rawStageA, stageAMs) = await self.runOnBackgroundQueue {
                let start = CFAbsoluteTimeGetCurrent()
                let items = SpotlightQuery.executeStageA(tokens: tokens)
                let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                return (items, ms)
            }

            guard !Task.isCancelled, self.generation == activeGeneration else { return }

            let filteredA = rawStageA.filter { !self.appPaths.contains($0.path) }
            self.stageAFiles = filteredA

            let (rankedA, rankAMs) = self.rankMergedCandidates(query: trimmed)
            if self.debugMode {
                let msA = String(format: "%.1f", stageAMs)
                let msR = String(format: "%.2f", rankAMs)
                self.logger.info(
                    "Etapa A: \(msA, privacy: .public) ms (\(rawStageA.count) resultados) | Ranking: \(msR, privacy: .public) ms (\(rankedA.count) resultados)"
                )
            }
            self.onResults?(rankedA, false)

            // Etapa B (desde 3 caracteres, después de A)
            guard trimmed.count >= 3 else { return }

            let (rawStageB, stageBMs) = await self.runOnBackgroundQueue {
                let start = CFAbsoluteTimeGetCurrent()
                let items = SpotlightQuery.executeStageB(tokens: tokens)
                let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                return (items, ms)
            }

            guard !Task.isCancelled, self.generation == activeGeneration else { return }

            let filteredB = rawStageB.filter { !self.appPaths.contains($0.path) }
            self.stageBFiles = filteredB

            let (rankedB, rankBMs) = self.rankMergedCandidates(query: trimmed)
            if self.debugMode {
                let msB = String(format: "%.1f", stageBMs)
                let msR = String(format: "%.2f", rankBMs)
                self.logger.info(
                    "Etapa B: \(msB, privacy: .public) ms (\(rawStageB.count) resultados) | Ranking: \(msR, privacy: .public) ms (\(rankedB.count) resultados)"
                )
            }
            // Conservar la fila seleccionada cuando etapa B se suma a la misma consulta.
            self.onResults?(rankedB, true)
        }
    }

    /// Cancela cualquier búsqueda en curso y limpia el estado temporal.
    func cancelSearch() {
        generation &+= 1
        debounceTask?.cancel()
        debounceTask = nil
        currentQuery = ""
        stageAFiles = []
        stageBFiles = []
    }

    private func rankMergedCandidates(query: String) -> ([RankedResult], Double) {
        var seen = Set<String>()
        var combined: [SearchCandidate] = []
        combined.reserveCapacity(appCandidates.count + stageAFiles.count + stageBFiles.count)

        for candidate in appCandidates where seen.insert(candidate.path).inserted {
            combined.append(candidate)
        }
        for candidate in stageAFiles where seen.insert(candidate.path).inserted {
            combined.append(candidate)
        }
        for candidate in stageBFiles where seen.insert(candidate.path).inserted {
            combined.append(candidate)
        }

        return rankCandidates(combined, query: query)
    }

    private func rankCandidates(_ candidates: [SearchCandidate], query: String) -> ([RankedResult], Double) {
        let start = CFAbsoluteTimeGetCurrent()
        let ranked = Ranker.rank(candidates: candidates, query: query, limit: Theme.maxResults)
        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        return (ranked, ms)
    }

    private func runOnBackgroundQueue<T: Sendable>(
        _ work: @escaping @Sendable () -> T
    ) async -> T {
        await withCheckedContinuation { continuation in
            backgroundQueue.async {
                continuation.resume(returning: work())
            }
        }
    }
}
