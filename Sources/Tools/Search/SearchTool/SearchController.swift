import Foundation
import os
import SearchCore
import SharedKit

/// Orquesta catálogo de apps, elementos conocidos, Spotlight en dos etapas, aprendizaje, debounce y generaciones.
@MainActor
final class SearchController {
    private let logger = Logger(subsystem: logSubsystem, category: "search")
    private let debugMode: Bool
    private let usageStore: UsageStore
    private let analysisCache = CandidateAnalysisCache()

    /// Colas separadas para que metadatos lentos (p. ej. CloudStorage) nunca bloqueen `MDQuery`.
    private let queryQueue = DispatchQueue(label: "io.github.dellingeer1.lurch.mdquery", qos: .userInitiated)
    private let catalogQueue = DispatchQueue(label: "io.github.dellingeer1.lurch.catalog", qos: .userInitiated)
    private let knownItemsQueue = DispatchQueue(
        label: "io.github.dellingeer1.lurch.known",
        qos: .utility,
        attributes: .concurrent
    )

    private var appCandidates: [SearchCandidate] = []
    private var appPaths = Set<String>()
    private var lastAppGridContent: AppGridContent?
    private let selfBundlePath = UsageStore.normalizePath(Bundle.main.bundleURL.standardizedFileURL.path)
    private let selfBundleIdentifier = Bundle.main.bundleIdentifier
    private let selfBundleFileName = Bundle.main.bundleURL.lastPathComponent
    private var excludedGridBundlePath: String = UsageStore.normalizePath(
        Bundle.main.bundleURL.standardizedFileURL.path
    )
    private var knownCandidatesByPath: [String: SearchCandidate] = [:]
    /// Rutas de elementos conocidos con una consulta `MDItemCreate` actualmente en curso (máximo 1 por ruta).
    private var inFlightKnownPaths = Set<String>()

    /// Archivos disponibles para la fase instantánea (se conservan entre teclas hasta que A/B los reemplazan).
    private var displayedFiles: [SearchCandidate] = []
    /// Archivos de la etapa A de la consulta actual, para que B se mezcle sin borrar A.
    private var currentStageAFiles: [SearchCandidate] = []

    private var currentQuery: String = ""
    private var currentQueryStartTime: CFAbsoluteTime = 0
    private var currentQueryIsFinal = true
    private var isWebSearchActive = false
    private var generation: UInt64 = 0
    private var knownRefreshGeneration: UInt64 = 0
    private var debounceTask: Task<Void, Never>?

    /// Recibe los resultados rankeados, si conservar la selección y si el resultado es final para la consulta.
    var onResults: (([RankedResult], Bool, Bool) -> Void)?
    /// Se dispara cuando cambia el contenido de la cuadrícula de apps (frecuentes + todas).
    var onAppGridChange: ((AppGridContent) -> Void)?

    init(debugMode: Bool, usageStore: UsageStore = UsageStore()) {
        self.debugMode = debugMode
        self.usageStore = usageStore
    }

    /// Lanza en segundo plano la importación única de Alfred y luego carga los elementos conocidos.
    func startUpImportAndKnownItems() {
        let store = usageStore
        Task { @MainActor [weak self] in
            guard let self else { return }
            let (report, elapsedMs) = await self.runOnQueue(self.catalogQueue) {
                let start = CFAbsoluteTimeGetCurrent()
                let result = store.importAlfredIfNeeded()
                let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                return (result, ms)
            }

            let formattedMs = String(format: "%.1f", elapsedMs)
            if report.alreadyImported {
                self.logger.info(
                    "Importación de Alfred v\(report.importVersion) ya realizada previamente (\(report.uniquePathsCount) rutas conocidas)"
                )
            } else if report.databaseFound {
                self.logger.info(
                    "Importación de Alfred v\(report.importVersion) (desde v\(report.previousVersion)) completada en \(formattedMs, privacy: .public) ms: \(report.importedKnowledgeRows) knowledge, \(report.importedLatchingRows) latching, \(report.uniquePathsCount) rutas"
                )
            } else {
                self.logger.info("Base de Alfred no encontrada; uso inicializado en v\(report.importVersion)")
            }

            self.refreshAllKnownCandidates()
            if !self.appCandidates.isEmpty {
                self.publishAppGridIfChanged()
            }
        }
    }

    /// Re-escanea el catálogo de aplicaciones en segundo plano y lo enriquece con uso de Spotlight (sección 13.1).
    func refreshAppCatalog() {
        let ownPath = selfBundlePath
        let ownBundleID = selfBundleIdentifier
        let ownFileName = selfBundleFileName

        Task { @MainActor [weak self] in
            guard let self else { return }
            let (apps, excludedPath, matchedUsageCount, scanMs, mdQueryMs) = await self.runOnQueue(self.catalogQueue) {
                let scanStart = CFAbsoluteTimeGetCurrent()
                let scanned = AppCatalog.scan()
                let scanElapsed = (CFAbsoluteTimeGetCurrent() - scanStart) * 1000.0

                let mdStart = CFAbsoluteTimeGetCurrent()
                let usageByPath = SpotlightQuery.fetchAppUsageMetadata()
                let mdElapsed = (CFAbsoluteTimeGetCurrent() - mdStart) * 1000.0

                var matchedCount = 0
                var resolvedExcludedPath = ownPath
                var foundOwnPath = false

                var enriched: [SearchCandidate] = []
                enriched.reserveCapacity(scanned.count)

                for app in scanned {
                    let normalizedPath = UsageStore.normalizePath(app.path)
                    if normalizedPath == ownPath {
                        foundOwnPath = true
                    }

                    let metadata: AppUsageMetadata?
                    if let direct = usageByPath[normalizedPath] {
                        metadata = direct
                    } else if !usageByPath.isEmpty {
                        let resolved = UsageStore.normalizePath(
                            URL(fileURLWithPath: app.path).resolvingSymlinksInPath().path
                        )
                        metadata = resolved != normalizedPath ? usageByPath[resolved] : nil
                    } else {
                        metadata = nil
                    }

                    if let metadata {
                        matchedCount += 1
                        enriched.append(
                            SearchCandidate(
                                name: app.name,
                                fsName: app.fsName,
                                path: app.path,
                                isApp: true,
                                lastUsed: metadata.lastUsed ?? app.lastUsed,
                                useCount: metadata.useCount ?? app.useCount
                            )
                        )
                    } else {
                        enriched.append(app)
                    }
                }

                // Si corremos desde build/ mientras existe otra copia instalada con el mismo bundle id, excluirla también.
                if !foundOwnPath, let ownBundleID {
                    for app in enriched where app.fsName == ownFileName {
                        if Bundle(path: app.path)?.bundleIdentifier == ownBundleID {
                            resolvedExcludedPath = UsageStore.normalizePath(app.path)
                            break
                        }
                    }
                }

                return (enriched, resolvedExcludedPath, matchedCount, scanElapsed, mdElapsed)
            }

            self.appCandidates = apps
            self.appPaths = Set(apps.map(\.path))
            self.excludedGridBundlePath = excludedPath
            IconCache.shared.precache(paths: apps.map(\.path))
            self.publishAppGridIfChanged()

            if self.debugMode {
                let formattedScan = String(format: "%.1f", scanMs)
                let formattedMD = String(format: "%.1f", mdQueryMs)
                let frequentCount = self.lastAppGridContent?.frequent.count ?? 0
                self.logger.info(
                    "Catálogo de apps actualizado: scan \(formattedScan, privacy: .public) ms + MDQuery \(formattedMD, privacy: .public) ms (\(apps.count) apps, \(matchedUsageCount) con uso Spotlight, \(frequentCount) frecuentes)"
                )
                let settingsPath = "/System/Applications/System Settings.app"
                if let settingsApp = apps.first(where: { $0.path == settingsPath }) {
                    self.logger.info(
                        "Nombre resuelto para System Settings.app: \"\(settingsApp.name, privacy: .public)\" (fsName: \"\(settingsApp.fsName, privacy: .public)\")"
                    )
                }
            }

            self.rerankActiveQueryIfNeeded(reason: "refresco de apps")
        }
    }

    /// Carga en paralelo todos los elementos conocidos al arrancar (sección 5.5).
    /// Los caminos locales rápidos entran en lote sin esperar a rutas lentas (p. ej. CloudStorage),
    /// respetando un máximo de una consulta en curso por ruta.
    func refreshAllKnownCandidates() {
        let paths = usageStore.snapshot().knownPaths
        guard !paths.isEmpty else {
            knownCandidatesByPath.removeAll()
            return
        }

        let validPaths = Set(paths)
        knownCandidatesByPath = knownCandidatesByPath.filter { validPaths.contains($0.key) }

        let pathsToQuery = paths.filter { inFlightKnownPaths.insert($0).inserted }
        guard !pathsToQuery.isEmpty else { return }

        knownRefreshGeneration &+= 1
        let activeRefreshGen = knownRefreshGeneration
        let startTime = CFAbsoluteTimeGetCurrent()

        let collector = KnownItemCollector()
        let group = DispatchGroup()

        for path in pathsToQuery {
            group.enter()
            knownItemsQueue.async { [weak self] in
                let candidate = SpotlightQuery.candidate(forPath: path)
                let wasFlushed = collector.record(path: path, candidate: candidate)
                group.leave()

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.inFlightKnownPaths.remove(path)
                    // Si esta ruta lenta terminó después del lote inicial, aplicarla individualmente.
                    if wasFlushed, self.knownRefreshGeneration == activeRefreshGen {
                        if let candidate {
                            self.knownCandidatesByPath[path] = candidate
                        } else {
                            self.knownCandidatesByPath.removeValue(forKey: path)
                        }
                        self.rerankActiveQueryIfNeeded(reason: "elemento conocido diferido")
                    }
                }
            }
        }

        // Esperar hasta 50 ms para entregar todos los caminos locales rápidos en un solo lote.
        knownItemsQueue.async { [weak self] in
            _ = group.wait(timeout: .now() + .milliseconds(50))
            let batch = collector.flushInitialBatch()
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0

            Task { @MainActor [weak self] in
                guard let self, self.knownRefreshGeneration == activeRefreshGen else { return }

                for (path, candidate) in batch {
                    if let candidate {
                        self.knownCandidatesByPath[path] = candidate
                    } else {
                        self.knownCandidatesByPath.removeValue(forKey: path)
                    }
                }

                if self.debugMode {
                    let formattedMs = String(format: "%.1f", elapsedMs)
                    self.logger.info(
                        "Elementos conocidos cargados: \(formattedMs, privacy: .public) ms (\(self.knownCandidatesByPath.count)/\(paths.count) rutas)"
                    )
                }

                self.rerankActiveQueryIfNeeded(reason: "elementos conocidos")
            }
        }
    }

    /// Actualiza en segundo plano únicamente los metadatos de la ruta elegida (máximo una consulta en curso por ruta).
    private func refreshKnownCandidate(atPath path: String) {
        guard inFlightKnownPaths.insert(path).inserted else { return }

        knownItemsQueue.async { [weak self] in
            let candidate = SpotlightQuery.candidate(forPath: path)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.inFlightKnownPaths.remove(path)
                if let candidate {
                    self.knownCandidatesByPath[path] = candidate
                } else {
                    self.knownCandidatesByPath.removeValue(forKey: path)
                }
            }
        }
    }

    /// Actualiza la consulta activa: fase instantánea en el mismo frame + Spotlight A/B con debounce.
    func updateQuery(_ rawQuery: String) {
        let keystrokeStart = CFAbsoluteTimeGetCurrent()
        generation &+= 1
        let activeGeneration = generation

        debounceTask?.cancel()
        debounceTask = nil

        currentQuery = rawQuery
        currentQueryStartTime = keystrokeStart
        currentStageAFiles = []

        if let webSearch = WebSearch.parse(rawQuery) {
            isWebSearchActive = true
            currentQueryIsFinal = true
            displayedFiles = []
            let result = RankedResult(candidate: WebSearch.candidate(for: webSearch), score: 0)
            onResults?([result], false, true)
            return
        }

        isWebSearchActive = false

        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = TextNormalizer.tokens(trimmed)
        guard !tokens.isEmpty else {
            currentQueryIsFinal = true
            displayedFiles = []
            onResults?([], false, true)
            return
        }

        // 1 o 2 caracteres no consultan Spotlight: solo apps y conocidos, resultado final al instante.
        let instantIsFinal = trimmed.count < 3
        currentQueryIsFinal = instantIsFinal
        if instantIsFinal {
            displayedFiles = []
        }

        // Fase instantánea (sección 5.4): apps + conocidos (+ archivos de la consulta anterior si ≥ 3 caracteres).
        let (instantRanked, instantRankMs) = rankMergedCandidates(query: trimmed)
        onResults?(instantRanked, false, instantIsFinal)

        if debugMode {
            let totalMs = (CFAbsoluteTimeGetCurrent() - keystrokeStart) * 1000.0
            let formattedTotal = String(format: "%.2f", totalMs)
            let formattedRank = String(format: "%.2f", instantRankMs)
            let topNames = Self.formatTopNames(instantRanked)
            logger.info(
                "Fase instantánea: \(formattedTotal, privacy: .public) ms desde tecla (ranking \(formattedRank, privacy: .public) ms, \(instantRanked.count) resultados, final=\(instantIsFinal)) | top 5: \(topNames, privacy: .public)"
            )
        }

        // Archivos vía Spotlight (etapa A y luego etapa B, ambas desde 3 caracteres).
        guard trimmed.count >= 3 else { return }

        let maxCount = SpotlightQuery.maxCount(forQueryLength: trimmed.count)

        debounceTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(30))
            } catch {
                return
            }

            guard let self, !Task.isCancelled, self.generation == activeGeneration else { return }

            // Etapa A
            let (rawStageA, stageAMs) = await self.runOnQueue(self.queryQueue) {
                let start = CFAbsoluteTimeGetCurrent()
                let items = SpotlightQuery.executeStageA(tokens: tokens, maxCount: maxCount)
                let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                return (items, ms)
            }

            guard !Task.isCancelled, self.generation == activeGeneration else { return }

            let filteredA = rawStageA.filter { !self.appPaths.contains($0.path) }
            self.currentStageAFiles = filteredA
            // A reemplaza el conjunto de archivos anterior.
            self.displayedFiles = filteredA

            // Como A solo corre con ≥ 3 caracteres, siempre queda B pendiente.
            self.currentQueryIsFinal = false

            let (rankedA, rankAMs) = self.rankMergedCandidates(query: trimmed)
            // Conservar la selección cuando la etapa A se suma a la misma consulta (sección 5.3).
            self.onResults?(rankedA, true, false)

            if self.debugMode {
                let sinceKeyMs = (CFAbsoluteTimeGetCurrent() - keystrokeStart) * 1000.0
                let msKey = String(format: "%.1f", sinceKeyMs)
                let msA = String(format: "%.1f", stageAMs)
                let msR = String(format: "%.2f", rankAMs)
                let topNames = Self.formatTopNames(rankedA)
                self.logger.info(
                    "Etapa A: \(msKey, privacy: .public) ms desde tecla (MDQuery \(msA, privacy: .public) ms, max=\(maxCount), \(rawStageA.count) archivos; ranking \(msR, privacy: .public) ms, \(rankedA.count) resultados, final=false) | top 5: \(topNames, privacy: .public)"
                )
            }

            // Etapa B (después de A)
            let (rawStageB, stageBMs) = await self.runOnQueue(self.queryQueue) {
                let start = CFAbsoluteTimeGetCurrent()
                let items = SpotlightQuery.executeStageB(tokens: tokens, maxCount: maxCount)
                let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                return (items, ms)
            }

            guard !Task.isCancelled, self.generation == activeGeneration else { return }

            let filteredB = rawStageB.filter { !self.appPaths.contains($0.path) }
            // B se suma a A sin borrar A.
            self.displayedFiles = Self.mergeFilesWithoutDuplicates(
                primary: self.currentStageAFiles,
                secondary: filteredB
            )

            self.currentQueryIsFinal = true

            let (rankedB, rankBMs) = self.rankMergedCandidates(query: trimmed)
            self.onResults?(rankedB, true, true)

            if self.debugMode {
                let sinceKeyMs = (CFAbsoluteTimeGetCurrent() - keystrokeStart) * 1000.0
                let msKey = String(format: "%.1f", sinceKeyMs)
                let msB = String(format: "%.1f", stageBMs)
                let msR = String(format: "%.2f", rankBMs)
                let topNames = Self.formatTopNames(rankedB)
                self.logger.info(
                    "Etapa B: \(msKey, privacy: .public) ms desde tecla (MDQuery \(msB, privacy: .public) ms, max=\(maxCount), \(rawStageB.count) archivos; ranking \(msR, privacy: .public) ms, \(rankedB.count) resultados, final=true) | top 5: \(topNames, privacy: .public)"
                )
            }
        }
    }

    /// Registra la elección del usuario con la consulta escrita actual y refresca solo la ruta elegida.
    func recordSelection(for candidate: SearchCandidate) {
        guard candidate.webSearch == nil else { return }
        let queryWritten = currentQuery
        let normalizedPath = UsageStore.normalizePath(candidate.path)
        usageStore.recordSelection(query: queryWritten, path: normalizedPath)
        knownCandidatesByPath[normalizedPath] = candidate
        refreshKnownCandidate(atPath: normalizedPath)
        if candidate.isApp, !appCandidates.isEmpty {
            publishAppGridIfChanged()
        }
    }

    private func publishAppGridIfChanged() {
        let content = AppGrid.content(
            apps: appCandidates,
            usage: usageStore.snapshot(),
            excludingBundlePath: excludedGridBundlePath
        )
        guard content != lastAppGridContent else { return }
        lastAppGridContent = content
        onAppGridChange?(content)
    }

    /// Indica si la importación de Alfred ya finalizó.
    var isAlfredImported: Bool {
        usageStore.isAlfredImported
    }

    /// Cancela cualquier búsqueda en curso y limpia los archivos temporales de la sesión.
    func cancelSearch() {
        generation &+= 1
        debounceTask?.cancel()
        debounceTask = nil
        currentQuery = ""
        currentQueryIsFinal = true
        isWebSearchActive = false
        displayedFiles = []
        currentStageAFiles = []
    }

    private func rerankActiveQueryIfNeeded(reason: String) {
        guard !isWebSearchActive else { return }
        let trimmed = currentQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let isFinal = currentQueryIsFinal
        let (ranked, rankMs) = rankMergedCandidates(query: trimmed)
        onResults?(ranked, true, isFinal)

        if debugMode {
            let sinceKeyMs = currentQueryStartTime > 0
                ? (CFAbsoluteTimeGetCurrent() - currentQueryStartTime) * 1000.0
                : rankMs
            let formattedKey = String(format: "%.1f", sinceKeyMs)
            let formattedRank = String(format: "%.2f", rankMs)
            let topNames = Self.formatTopNames(ranked)
            logger.info(
                "Ranking tras \(reason, privacy: .public): \(formattedKey, privacy: .public) ms desde tecla (ranking \(formattedRank, privacy: .public) ms, \(ranked.count) resultados, final=\(isFinal)) | top 5: \(topNames, privacy: .public)"
            )
        }
    }

    private func rankMergedCandidates(query: String) -> ([RankedResult], Double) {
        var seen = Set<String>()
        var combined: [SearchCandidate] = []
        combined.reserveCapacity(appCandidates.count + knownCandidatesByPath.count + displayedFiles.count)

        for app in appCandidates where seen.insert(app.path).inserted {
            if let known = knownCandidatesByPath[app.path], (known.useCount != nil || known.lastUsed != nil) {
                combined.append(
                    SearchCandidate(
                        name: app.name,
                        fsName: app.fsName,
                        path: app.path,
                        isApp: true,
                        lastUsed: app.lastUsed ?? known.lastUsed,
                        useCount: app.useCount ?? known.useCount
                    )
                )
            } else {
                combined.append(app)
            }
        }

        for known in knownCandidatesByPath.values where seen.insert(known.path).inserted {
            combined.append(known)
        }

        for file in displayedFiles where seen.insert(file.path).inserted {
            combined.append(file)
        }

        let usageSnapshot = usageStore.snapshot()
        let start = CFAbsoluteTimeGetCurrent()
        let ranked = Ranker.rank(
            candidates: combined,
            query: query,
            usage: usageSnapshot,
            limit: Theme.maxResults,
            cache: analysisCache
        )
        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        return (ranked, ms)
    }

    private static func mergeFilesWithoutDuplicates(
        primary: [SearchCandidate],
        secondary: [SearchCandidate]
    ) -> [SearchCandidate] {
        var seen = Set<String>()
        var merged: [SearchCandidate] = []
        merged.reserveCapacity(primary.count + secondary.count)
        for item in primary where seen.insert(item.path).inserted {
            merged.append(item)
        }
        for item in secondary where seen.insert(item.path).inserted {
            merged.append(item)
        }
        return merged
    }

    private static func formatTopNames(_ results: [RankedResult]) -> String {
        let names = results.prefix(5).map(\.candidate.name)
        return names.isEmpty ? "[]" : "[\(names.joined(separator: ", "))]"
    }

    private func runOnQueue<T: Sendable>(
        _ queue: DispatchQueue,
        _ work: @escaping @Sendable () -> T
    ) async -> T {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: work())
            }
        }
    }
}

/// Acumulador sincronizado para separar rutas locales rápidas de rutas lentas (CloudStorage).
private final class KnownItemCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var batch: [(String, SearchCandidate?)] = []
    private var flushed = false

    /// Registra un resultado y devuelve `true` si el lote inicial ya fue entregado.
    func record(path: String, candidate: SearchCandidate?) -> Bool {
        lock.withLock {
            if flushed {
                return true
            }
            batch.append((path, candidate))
            return false
        }
    }

    func flushInitialBatch() -> [(String, SearchCandidate?)] {
        lock.withLock {
            flushed = true
            let items = batch
            batch.removeAll()
            return items
        }
    }
}
