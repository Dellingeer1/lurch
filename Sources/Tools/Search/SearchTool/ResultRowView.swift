import AppKit
import QuartzCore
import SearchCore

/// Fila individual de resultado estilo Spotlight de macOS 26 (sección 4).
/// La selección se pinta con un único fondo deslizante detrás de las filas, no por fila.
@MainActor
final class ResultRowView: NSView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("ResultRowView")

    private(set) var currentPath: String?
    private(set) var currentIndex: Int = -1

    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let subtitleField = NSTextField(labelWithString: "")
    private let shortcutField = NSTextField(labelWithString: "")

    private var titleCenteredConstraint: NSLayoutConstraint?
    private var titleTopConstraint: NSLayoutConstraint?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }

    /// Configura ícono (desde `IconCache`), título, subtítulo (solo archivos/carpetas) y atajo discreto.
    func configure(
        candidate: SearchCandidate,
        index: Int,
        homeDirectory: String
    ) {
        if candidate.webSearch != nil {
            currentPath = candidate.path

            let browser = DefaultBrowser.presentation()
            iconView.image = browser.icon
            titleField.stringValue = candidate.name
            subtitleField.isHidden = false
            subtitleField.lineBreakMode = .byTruncatingTail
            subtitleField.stringValue = browser.subtitle
            titleCenteredConstraint?.isActive = false
            titleTopConstraint?.isActive = true
        } else if currentPath != candidate.path {
            currentPath = candidate.path

            let icon = IconCache.shared.icon(forPath: candidate.path)
            iconView.image = icon

            titleField.stringValue = candidate.name

            if candidate.isApp {
                subtitleField.isHidden = true
                subtitleField.stringValue = ""
                titleTopConstraint?.isActive = false
                titleCenteredConstraint?.isActive = true
            } else {
                subtitleField.isHidden = false
                subtitleField.lineBreakMode = .byTruncatingMiddle
                subtitleField.stringValue = abbreviatePath(candidate.path, homeDirectory: homeDirectory)
                titleCenteredConstraint?.isActive = false
                titleTopConstraint?.isActive = true
            }
        }

        updateShortcut(index: index)
    }

    /// Actualiza únicamente el atajo `⌘1`…`⌘9` si cambió la posición de la fila.
    func updateShortcut(index: Int) {
        guard currentIndex != index else { return }
        currentIndex = index
        shortcutField.stringValue = index < 9 ? "⌘\(index + 1)" : ""
    }

    /// Fade-in (`Theme.rowFadeInDuration`) para filas recién aparecidas en la lista (sección 4).
    func playFadeIn() {
        guard Theme.animationsEnabled else {
            alphaValue = 1.0
            return
        }
        alphaValue = 0.0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Theme.rowFadeInDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.animator().alphaValue = 1.0
        }
    }

    private func setupViews() {
        wantsLayer = true

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown

        titleField.translatesAutoresizingMaskIntoConstraints = false
        titleField.font = Theme.rowTitleFont
        titleField.textColor = Theme.rowTitleColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        subtitleField.translatesAutoresizingMaskIntoConstraints = false
        subtitleField.font = Theme.rowSubtitleFont
        subtitleField.textColor = Theme.rowSubtitleColor
        subtitleField.lineBreakMode = .byTruncatingMiddle
        subtitleField.maximumNumberOfLines = 1
        subtitleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        shortcutField.translatesAutoresizingMaskIntoConstraints = false
        shortcutField.font = Theme.rowShortcutFont
        shortcutField.textColor = Theme.rowShortcutColor
        shortcutField.alignment = .right
        shortcutField.maximumNumberOfLines = 1
        shortcutField.setContentHuggingPriority(.required, for: .horizontal)
        shortcutField.setContentCompressionResistancePriority(.required, for: .horizontal)

        addSubview(iconView)
        addSubview(titleField)
        addSubview(subtitleField)
        addSubview(shortcutField)

        let centered = titleField.centerYAnchor.constraint(equalTo: centerYAnchor)
        let top = titleField.topAnchor.constraint(equalTo: topAnchor, constant: 9)
        titleCenteredConstraint = centered
        titleTopConstraint = top

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.rowIconLeading),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: Theme.rowIconSize),
            iconView.heightAnchor.constraint(equalToConstant: Theme.rowIconSize),

            shortcutField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.rowShortcutTrailing),
            shortcutField.centerYAnchor.constraint(equalTo: centerYAnchor),

            titleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.rowTextLeading),
            titleField.trailingAnchor.constraint(
                lessThanOrEqualTo: shortcutField.leadingAnchor,
                constant: -Theme.rowTextShortcutSpacing
            ),
            top,

            subtitleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.rowTextLeading),
            subtitleField.trailingAnchor.constraint(
                lessThanOrEqualTo: shortcutField.leadingAnchor,
                constant: -Theme.rowTextShortcutSpacing
            ),
            subtitleField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
        ])
    }

    private func abbreviatePath(_ path: String, homeDirectory: String) -> String {
        if path == homeDirectory {
            return "~"
        }
        let homePrefix = homeDirectory.hasSuffix("/") ? homeDirectory : homeDirectory + "/"
        if path.hasPrefix(homePrefix) {
            return "~/" + path.dropFirst(homePrefix.count)
        }
        return path
    }
}

@MainActor
enum DefaultBrowser {
    private static let probeURL = URL(string: "https://example.com")!

    static func icon() -> NSImage? {
        presentation().icon
    }

    static func presentation() -> (icon: NSImage?, subtitle: String) {
        guard let appURL = NSWorkspace.shared.urlForApplication(toOpen: probeURL) else {
            return (fallbackIcon(), "Se abre en el navegador")
        }
        let path = appURL.standardizedFileURL.path
        let icon = IconCache.shared.icon(forPath: path)
        let displayName = FileManager.default.displayName(atPath: path)
        let stripped = displayName.lowercased().hasSuffix(".app")
            ? String(displayName.dropLast(4))
            : displayName
        let visibleName = stripped.isEmpty ? appURL.deletingPathExtension().lastPathComponent : stripped
        let subtitle = visibleName.isEmpty ? "Se abre en el navegador" : "Se abre en \(visibleName)"
        return (icon, subtitle)
    }

    private static func fallbackIcon() -> NSImage? {
        NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 22, weight: .regular))
    }
}
