import AppKit
import SpotlightLightCore

/// Fila individual de resultado con el tema claro fijo y estilo de selección (sección 4).
@MainActor
final class ResultRowView: NSView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("ResultRowView")

    private let selectionBackgroundView = NSView()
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

    /// Configura ícono, textos y estado de selección para una fila visible.
    func configure(
        candidate: SearchCandidate,
        index: Int,
        isSelected: Bool,
        homeDirectory: String
    ) {
        let icon = NSWorkspace.shared.icon(forFile: candidate.path)
        icon.size = NSSize(width: Theme.rowIconSize, height: Theme.rowIconSize)
        iconView.image = icon

        titleField.stringValue = candidate.name
        subtitleField.stringValue = abbreviatePath(candidate.path, homeDirectory: homeDirectory)
        updateSelection(isSelected: isSelected, index: index)
    }

    /// Actualiza únicamente el estilo de selección y el texto del atajo sin recargar el ícono.
    func updateSelection(isSelected: Bool, index: Int) {
        selectionBackgroundView.isHidden = !isSelected

        if isSelected {
            shortcutField.stringValue = "↩"
            titleField.textColor = Theme.selectedRowTextColor
            subtitleField.textColor = Theme.selectedRowTextColor
            shortcutField.textColor = Theme.selectedRowTextColor
        } else {
            shortcutField.stringValue = index < 9 ? "⌘\(index + 1)" : ""
            titleField.textColor = Theme.rowTitleColor
            subtitleField.textColor = Theme.rowSubtitleColor
            shortcutField.textColor = Theme.rowShortcutColor
        }
    }

    private func setupViews() {
        selectionBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        selectionBackgroundView.wantsLayer = true
        selectionBackgroundView.layer?.backgroundColor = Theme.selectedRowBackgroundColor.cgColor
        selectionBackgroundView.layer?.cornerRadius = Theme.selectedRowCornerRadius
        selectionBackgroundView.layer?.masksToBounds = true
        selectionBackgroundView.isHidden = true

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

        addSubview(selectionBackgroundView)
        addSubview(iconView)
        addSubview(titleField)
        addSubview(subtitleField)
        addSubview(shortcutField)

        NSLayoutConstraint.activate([
            selectionBackgroundView.topAnchor.constraint(equalTo: topAnchor),
            selectionBackgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),
            selectionBackgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
            selectionBackgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),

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
            titleField.topAnchor.constraint(equalTo: topAnchor, constant: 4),

            subtitleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.rowTextLeading),
            subtitleField.trailingAnchor.constraint(
                lessThanOrEqualTo: shortcutField.leadingAnchor,
                constant: -Theme.rowTextShortcutSpacing
            ),
            subtitleField.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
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
