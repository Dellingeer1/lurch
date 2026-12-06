import Foundation

/// Plazos de conservación del historial configurables en Ajustes (sección 4 de docs/CLIPBOARD.md y 15.5 de docs/SPEC.md).
public enum ClipRetention: Int, CaseIterable, Sendable, Equatable, Codable {
    case oneDay = 1
    case sevenDays = 7
    case thirtyDays = 30
    case ninetyDays = 90

    public static let defaultRetention: ClipRetention = .thirtyDays

    /// Convierte un número de días guardado; cualquier valor no reconocido cuenta como 30 días.
    public init(days: Int) {
        self = ClipRetention(rawValue: days) ?? .defaultRetention
    }

    public var timeInterval: TimeInterval {
        TimeInterval(rawValue) * 24 * 60 * 60
    }
}

/// Resultado de agregar un elemento al historial, incluyendo qué entradas fueron eliminadas por límites o vencimiento.
public struct ClipAddResult: Sendable, Equatable {
    public let entry: ClipEntry
    public let wasDuplicate: Bool
    public let removed: [ClipEntry]

    public init(entry: ClipEntry, wasDuplicate: Bool, removed: [ClipEntry]) {
        self.entry = entry
        self.wasDuplicate = wasDuplicate
        self.removed = removed
    }
}

/// Historial en memoria ordenado del más reciente al más antiguo: deduplicación, vencimiento, límites y filtro.
public struct ClipHistory: Sendable, Equatable {
    public static let defaultMaxEntries = 1_000
    public static let defaultMaxImages = 100
    public static let defaultMaxTotalTextBytes = 20 * 1024 * 1024

    public let maxEntries: Int
    public let maxImages: Int
    public let maxTotalTextBytes: Int

    /// Entradas actuales ordenadas por `lastCopiedAt` descendente.
    public private(set) var entries: [ClipEntry]

    public init(
        entries: [ClipEntry] = [],
        maxEntries: Int = defaultMaxEntries,
        maxImages: Int = defaultMaxImages,
        maxTotalTextBytes: Int = defaultMaxTotalTextBytes
    ) {
        self.maxEntries = maxEntries
        self.maxImages = maxImages
        self.maxTotalTextBytes = maxTotalTextBytes
        self.entries = entries.sorted { lhs, rhs in
            lhs.lastCopiedAt > rhs.lastCopiedAt
        }
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var count: Int { entries.count }

    /// Busca una entrada existente por clave de duplicados (útil antes de escribir un PNG nuevo).
    public func existingEntry(matching key: ClipDeduplicationKey) -> ClipEntry? {
        entries.first { $0.deduplicationKey == key }
    }

    /// Agrega una entrada nueva o promueve su duplicado al primer lugar, y aplica vencimiento y límites (secciones 3.4 y 4).
    /// Devuelve la entrada vigente y las entradas eliminadas para que la herramienta borre sus archivos PNG.
    @discardableResult
    public mutating func add(
        _ incoming: ClipEntry,
        retention: ClipRetention = .defaultRetention,
        now: Date? = nil
    ) -> ClipAddResult {
        let effectiveNow = now ?? incoming.lastCopiedAt
        let activeEntry: ClipEntry
        let wasDuplicate: Bool

        if let existingIndex = entries.firstIndex(where: { $0.deduplicationKey == incoming.deduplicationKey }) {
            var existing = entries.remove(at: existingIndex)
            existing.lastCopiedAt = incoming.lastCopiedAt
            existing.copyCount += max(1, incoming.copyCount)
            entries.insert(existing, at: 0)
            activeEntry = existing
            wasDuplicate = true
        } else {
            entries.insert(incoming, at: 0)
            activeEntry = incoming
            wasDuplicate = false
        }

        let removed = prune(retention: retention, now: effectiveNow)
        return ClipAddResult(entry: activeEntry, wasDuplicate: wasDuplicate, removed: removed)
    }

    /// Sube una entrada existente al primer lugar como una copia más (p. ej. al pegarla desde el panel, sección 6).
    @discardableResult
    public mutating func promote(
        id: UUID,
        at date: Date = Date(),
        retention: ClipRetention = .defaultRetention
    ) -> (entry: ClipEntry, removed: [ClipEntry])? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        var existing = entries.remove(at: index)
        existing.lastCopiedAt = date
        existing.copyCount += 1
        entries.insert(existing, at: 0)
        let removed = prune(retention: retention, now: date)
        return (existing, removed)
    }

    /// Borra una entrada por su `id` y la devuelve si existía (para que la herramienta borre su PNG si aplica).
    @discardableResult
    public mutating func remove(id: UUID) -> ClipEntry? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        return entries.remove(at: index)
    }

    /// Vacía el historial por completo y devuelve todas las entradas que contenía.
    @discardableResult
    public mutating func removeAll() -> [ClipEntry] {
        let removed = entries
        entries.removeAll()
        return removed
    }

    /// Recorta entradas vencidas (según `lastCopiedAt`) y aplica los límites de imágenes, bytes de texto y cantidad total.
    /// Devuelve todas las entradas borradas.
    @discardableResult
    public mutating func prune(retention: ClipRetention, now: Date) -> [ClipEntry] {
        var removed: [ClipEntry] = []

        // 1. Vencimiento por fecha de última copia.
        let cutoff = now.addingTimeInterval(-retention.timeInterval)
        var kept: [ClipEntry] = []
        kept.reserveCapacity(entries.count)
        for entry in entries {
            if entry.lastCopiedAt < cutoff {
                removed.append(entry)
            } else {
                kept.append(entry)
            }
        }
        entries = kept

        // 2. Máximo de imágenes (se borra la imagen más vieja aunque haya textos más viejos).
        var imageCount = entries.reduce(into: 0) { count, entry in
            if entry.isImage { count += 1 }
        }
        if imageCount > maxImages {
            var index = entries.count - 1
            while imageCount > maxImages && index >= 0 {
                if entries[index].isImage {
                    removed.append(entries.remove(at: index))
                    imageCount -= 1
                }
                index -= 1
            }
        }

        // 3. Máximo de bytes UTF-8 de texto total (se borran los textos más viejos).
        var totalTextBytes = entries.reduce(into: 0) { sum, entry in
            sum += entry.textByteCount
        }
        if totalTextBytes > maxTotalTextBytes {
            var index = entries.count - 1
            while totalTextBytes > maxTotalTextBytes && index >= 0 {
                let bytes = entries[index].textByteCount
                if bytes > 0 {
                    removed.append(entries.remove(at: index))
                    totalTextBytes -= bytes
                }
                index -= 1
            }
        }

        // 4. Máximo total de elementos (los más viejos al final).
        while entries.count > maxEntries {
            removed.append(entries.removeLast())
        }

        return removed
    }

    /// Filtra las entradas exigiendo todas las palabras de `query` en cualquier orden,
    /// sin mayúsculas ni tildes, manteniendo siempre el orden de más reciente primero (sección 7.2).
    public func filter(query: String) -> [ClipEntry] {
        let tokens = ClipEntry.normalizeForSearch(query)
            .split(whereSeparator: \.isWhitespace)
        guard !tokens.isEmpty else {
            return entries
        }

        return entries.filter { entry in
            for token in tokens where !entry.normalizedSearchText.contains(token) {
                return false
            }
            return true
        }
    }
}
