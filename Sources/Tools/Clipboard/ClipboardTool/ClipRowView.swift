import AppKit
import ClipboardCore
import ImageIO
import UniformTypeIdentifiers

/// Caché acotada de íconos y miniaturas de 64 px para las filas del historial (secciones 7.1 y 9).
@MainActor
final class ClipThumbnailCache {
    private let thumbnailCache = NSCache<NSString, NSImage>()
    private let appIconCache = NSCache<NSString, NSImage>()
    private lazy var genericTextIcon: NSImage = NSWorkspace.shared.icon(for: .plainText)
    private lazy var genericFileIcon: NSImage = NSWorkspace.shared.icon(for: .item)

    init() {
        thumbnailCache.countLimit = ClipboardTheme.thumbnailCacheLimit
        appIconCache.countLimit = 64
    }

    /// Vacía la caché de miniaturas (p. ej. al borrar el historial o detener la herramienta).
    func clearAll() {
        thumbnailCache.removeAllObjects()
    }

    /// Elimina una miniatura específica al borrar su entrada.
    func removeThumbnail(forFileName fileName: String) {
        thumbnailCache.removeObject(forKey: fileName as NSString)
    }

    /// Devuelve el ícono de fila correspondiente al tipo de entrada (sección 7.1).
    func rowIcon(for entry: ClipEntry, store: ClipStore) -> NSImage {
        switch entry.kind {
        case .text:
            return appIcon(forBundleID: entry.sourceAppBundleID)
        case .image(let info):
            return imageThumbnail(forFileName: info.fileName, store: store)
                ?? NSWorkspace.shared.icon(for: .png)
        case .files(let paths):
            if let first = paths.first, FileManager.default.fileExists(atPath: first) {
                return NSWorkspace.shared.icon(forFile: first)
            }
            return genericFileIcon
        }
    }

    private func appIcon(forBundleID bundleID: String?) -> NSImage {
        guard let bundleID, !bundleID.isEmpty else {
            return genericTextIcon
        }
        let key = bundleID as NSString
        if let cached = appIconCache.object(forKey: key) {
            return cached
        }
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let icon = NSWorkspace.shared.icon(forFile: appURL.path)
            appIconCache.setObject(icon, forKey: key)
            return icon
        }
        return genericTextIcon
    }

    private func imageThumbnail(forFileName fileName: String, store: ClipStore) -> NSImage? {
        let key = fileName as NSString
        if let cached = thumbnailCache.object(forKey: key) {
            return cached
        }

        let imageURL = store.imageURL(forFileName: fileName)
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: ClipboardTheme.thumbnailMaxPixelSize,
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let size = NSSize(width: ClipboardTheme.rowIconSize, height: ClipboardTheme.rowIconSize)
        let image = NSImage(cgImage: cgThumb, size: size)
        thumbnailCache.setObject(image, forKey: key)
        return image
    }
}

/// Fila individual de la lista del historial del portapapeles (sección 7.1).
@MainActor
final class ClipRowView: NSView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("ClipRowView")

    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let subtitleField = NSTextField(labelWithString: "")
    private let shortcutField = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }

    func configure(
        entry: ClipEntry,
        index: Int,
        now: Date,
        calendar: Calendar,
        timeZone: TimeZone,
        icon: NSImage
    ) {
        iconView.image = icon
        iconView.layer?.cornerRadius = entry.isImage ? 5 : 0
        iconView.layer?.masksToBounds = entry.isImage

        titleField.stringValue = ClipFormatter.rowTitle(for: entry)
        subtitleField.stringValue = ClipFormatter.rowSubtitle(
            for: entry,
            now: now,
            calendar: calendar,
            timeZone: timeZone
        )
        shortcutField.stringValue = index < 9 ? "⌘\(index + 1)" : ""
    }

    private func setupViews() {
        wantsLayer = true

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.wantsLayer = true
        iconView.imageScaling = .scaleProportionallyUpOrDown

        titleField.translatesAutoresizingMaskIntoConstraints = false
        titleField.font = ClipboardTheme.rowTitleFont
        titleField.textColor = ClipboardTheme.rowTitleColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1
        titleField.usesSingleLineMode = true
        titleField.cell?.truncatesLastVisibleLine = true
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        subtitleField.translatesAutoresizingMaskIntoConstraints = false
        subtitleField.font = ClipboardTheme.rowSubtitleFont
        subtitleField.textColor = ClipboardTheme.rowSubtitleColor
        subtitleField.lineBreakMode = .byTruncatingTail
        subtitleField.maximumNumberOfLines = 1
        subtitleField.usesSingleLineMode = true
        subtitleField.cell?.truncatesLastVisibleLine = true
        subtitleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        shortcutField.translatesAutoresizingMaskIntoConstraints = false
        shortcutField.font = ClipboardTheme.rowShortcutFont
        shortcutField.textColor = ClipboardTheme.rowShortcutColor
        shortcutField.alignment = .right
        shortcutField.maximumNumberOfLines = 1
        shortcutField.setContentHuggingPriority(.required, for: .horizontal)
        shortcutField.setContentCompressionResistancePriority(.required, for: .horizontal)

        addSubview(iconView)
        addSubview(titleField)
        addSubview(subtitleField)
        addSubview(shortcutField)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: ClipboardTheme.rowIconLeading),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: ClipboardTheme.rowIconSize),
            iconView.heightAnchor.constraint(equalToConstant: ClipboardTheme.rowIconSize),

            shortcutField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -ClipboardTheme.rowShortcutTrailing),
            shortcutField.centerYAnchor.constraint(equalTo: centerYAnchor),

            titleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: ClipboardTheme.rowTextLeading),
            titleField.trailingAnchor.constraint(
                lessThanOrEqualTo: shortcutField.leadingAnchor,
                constant: -ClipboardTheme.rowTextShortcutSpacing
            ),
            titleField.topAnchor.constraint(equalTo: topAnchor, constant: 10),

            subtitleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: ClipboardTheme.rowTextLeading),
            subtitleField.trailingAnchor.constraint(
                lessThanOrEqualTo: shortcutField.leadingAnchor,
                constant: -ClipboardTheme.rowTextShortcutSpacing
            ),
            subtitleField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
    }
}
