import AppKit
import SpotlightLightCore

/// Celda reutilizable de la cuadrícula de apps (sección 13.2: 100×96 pt, ícono 56 pt, nombre 12 pt).
@MainActor
final class AppGridItem: NSCollectionViewItem {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("AppGridItem")

    private(set) var currentPath: String?

    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")

    override init(nibName nibNameOrNil: NSNib.Name?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }

    override func loadView() {
        let cellView = NSView(frame: NSRect(origin: .zero, size: Theme.gridCellSize))
        cellView.wantsLayer = true
        cellView.layer?.backgroundColor = CGColor.clear
        view = cellView
        setupViews()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        currentPath = nil
        iconView.image = nil
        nameField.stringValue = ""
    }

    /// Configura ícono desde `IconCache` y nombre visible de una sola línea truncada al final.
    func configure(with candidate: SearchCandidate) {
        guard currentPath != candidate.path else { return }
        currentPath = candidate.path
        iconView.image = IconCache.shared.icon(forPath: candidate.path)
        nameField.stringValue = candidate.name
    }

    private func setupViews() {
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown

        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.font = Theme.gridItemFont
        nameField.textColor = Theme.gridItemTextColor
        nameField.alignment = .center
        nameField.lineBreakMode = .byTruncatingTail
        nameField.maximumNumberOfLines = 1
        nameField.usesSingleLineMode = true
        nameField.cell?.truncatesLastVisibleLine = true
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        view.addSubview(iconView)
        view.addSubview(nameField)

        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: view.topAnchor, constant: Theme.gridIconTopInset),
            iconView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: Theme.gridIconSize),
            iconView.heightAnchor.constraint(equalToConstant: Theme.gridIconSize),

            nameField.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: Theme.gridNameTopSpacing),
            nameField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Theme.gridNameHorizontalMargin),
            nameField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Theme.gridNameHorizontalMargin),
        ])
    }
}
