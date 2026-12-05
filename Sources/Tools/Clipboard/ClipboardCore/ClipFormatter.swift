import Foundation

/// Formato de textos para la lista y la vista previa del historial del portapapeles (sección 7.1).
public enum ClipFormatter {
    public static let maxRowTitleCharacters = 200
    public static let maxPreviewCharacters = 20_000

    private static let spanishShortMonths = [
        "ene", "feb", "mar", "abr", "may", "jun",
        "jul", "ago", "sep", "oct", "nov", "dic",
    ]

    /// Título de fila (sección 7.1):
    /// - Texto: primera línea no vacía, espacios repetidos colapsados y máximo 200 caracteres.
    /// - Imagen: "Imagen 1920 × 1080".
    /// - Archivos: nombre del archivo o "3 archivos: a.pdf, b.png…".
    public static func rowTitle(for entry: ClipEntry) -> String {
        switch entry.kind {
        case .text(let text):
            return formatTextTitle(text)
        case .image(let info):
            return "Imagen \(info.pixelWidth) × \(info.pixelHeight)"
        case .files(let paths):
            return formatFilesTitle(paths)
        }
    }

    /// Subtítulo de fila (sección 7.1): "Safari · hace 5 min" (o solo el tiempo si no hay app de origen).
    public static func rowSubtitle(
        for entry: ClipEntry,
        now: Date,
        calendar: Calendar,
        timeZone: TimeZone
    ) -> String {
        let relative = relativeTime(from: entry.lastCopiedAt, now: now, calendar: calendar, timeZone: timeZone)
        if let appName = entry.sourceAppName, !appName.isEmpty {
            return "\(appName) · \(relative)"
        }
        return relative
    }

    /// Pie de la vista previa (sección 7.1):
    /// "Safari · hace 5 min · 1234 caracteres · 12 líneas" (o "1920 × 1080 px · 2,3 MB", o "3 archivos"),
    /// más "· copiado 3 veces" si se copió más de una vez.
    public static func previewFooter(
        for entry: ClipEntry,
        now: Date,
        calendar: Calendar,
        timeZone: TimeZone
    ) -> String {
        var parts: [String] = []

        if let appName = entry.sourceAppName, !appName.isEmpty {
            parts.append(appName)
        }

        parts.append(relativeTime(from: entry.lastCopiedAt, now: now, calendar: calendar, timeZone: timeZone))

        switch entry.kind {
        case .text(let text):
            let charCount = text.count
            let lines = lineCount(of: text)
            parts.append(charCount == 1 ? "1 carácter" : "\(charCount) caracteres")
            parts.append(lines == 1 ? "1 línea" : "\(lines) líneas")
        case .image(let info):
            parts.append("\(info.pixelWidth) × \(info.pixelHeight) px")
            parts.append(formatByteSize(info.byteSize))
        case .files(let paths):
            parts.append(paths.count == 1 ? "1 archivo" : "\(paths.count) archivos")
        }

        if entry.copyCount > 1 {
            parts.append("copiado \(entry.copyCount) veces")
        }

        return parts.joined(separator: " · ")
    }

    /// Texto completo para la vista previa, cortado a 20 000 caracteres con "…" si excede (sección 7.1).
    public static func previewText(for text: String) -> String {
        guard let cutoff = text.index(
            text.startIndex,
            offsetBy: maxPreviewCharacters,
            limitedBy: text.endIndex
        ), cutoff < text.endIndex else {
            return text
        }
        return String(text[..<cutoff]) + "…"
    }

    /// Abrevia una ruta reemplazando la carpeta del usuario por `~`.
    public static func abbreviatePath(_ path: String, homeDirectory: String) -> String {
        if path == homeDirectory {
            return "~"
        }
        let homePrefix = homeDirectory.hasSuffix("/") ? homeDirectory : homeDirectory + "/"
        if path.hasPrefix(homePrefix) {
            return "~/" + path.dropFirst(homePrefix.count)
        }
        return path
    }

    /// Tiempo relativo en español: "ahora", "hace 5 min", "hace 2 h", "ayer", "hace 3 días" o fecha corta.
    public static func relativeTime(
        from date: Date,
        now: Date,
        calendar: Calendar,
        timeZone: TimeZone
    ) -> String {
        var resolvedCalendar = calendar
        resolvedCalendar.timeZone = timeZone

        let elapsed = now.timeIntervalSince(date)
        if elapsed < 60 {
            return "ahora"
        }
        if elapsed < 3_600 {
            let minutes = Int(elapsed / 60)
            return "hace \(minutes) min"
        }

        let startOfDate = resolvedCalendar.startOfDay(for: date)
        let startOfNow = resolvedCalendar.startOfDay(for: now)
        let dayDiff = resolvedCalendar.dateComponents([.day], from: startOfDate, to: startOfNow).day ?? 0

        if dayDiff <= 0 {
            let hours = max(1, Int(elapsed / 3_600))
            return "hace \(hours) h"
        }
        if dayDiff == 1 {
            return "ayer"
        }
        if dayDiff < 7 {
            return "hace \(dayDiff) días"
        }

        let dateComponents = resolvedCalendar.dateComponents([.day, .month, .year], from: date)
        let nowComponents = resolvedCalendar.dateComponents([.year], from: now)
        guard let day = dateComponents.day,
              let month = dateComponents.month,
              let year = dateComponents.year,
              (1...12).contains(month) else {
            return ""
        }

        let monthName = spanishShortMonths[month - 1]
        if year == nowComponents.year {
            return "\(day) \(monthName)"
        }
        return "\(day) \(monthName) \(year)"
    }

    /// Formatea un tamaño en bytes usando coma decimal al estilo español (p. ej. "2,3 MB").
    public static func formatByteSize(_ bytes: Int) -> String {
        let safeBytes = max(0, bytes)
        if safeBytes < 1_024 {
            return "\(safeBytes) B"
        }
        if safeBytes < 1_024 * 1_024 {
            let kb = Double(safeBytes) / 1_024.0
            return "\(formatDecimal(kb)) KB"
        }
        let mb = Double(safeBytes) / (1_024.0 * 1_024.0)
        return "\(formatDecimal(mb)) MB"
    }

    private static func formatTextTitle(_ text: String) -> String {
        var firstNonEmpty: String?
        text.enumerateLines { line, stop in
            let collapsed = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !collapsed.isEmpty {
                firstNonEmpty = collapsed
                stop = true
            }
        }
        guard let line = firstNonEmpty else {
            return ""
        }
        if let cutoff = line.index(
            line.startIndex,
            offsetBy: maxRowTitleCharacters,
            limitedBy: line.endIndex
        ), cutoff < line.endIndex {
            return String(line[..<cutoff])
        }
        return line
    }

    private static func formatFilesTitle(_ paths: [String]) -> String {
        guard !paths.isEmpty else {
            return "0 archivos"
        }
        let names = paths.map { URL(fileURLWithPath: $0).lastPathComponent }
        if names.count == 1 {
            return names[0]
        }
        if names.count == 2 {
            return "2 archivos: \(names[0]), \(names[1])"
        }
        return "\(names.count) archivos: \(names[0]), \(names[1])…"
    }

    private static func lineCount(of text: String) -> Int {
        var count = 0
        text.enumerateLines { _, _ in
            count += 1
        }
        return count
    }

    private static func formatDecimal(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(rounded))"
        }
        return String(format: "%.1f", rounded).replacingOccurrences(of: ".", with: ",")
    }
}
