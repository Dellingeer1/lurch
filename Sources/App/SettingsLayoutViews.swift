import AppKit

@MainActor
final class SettingsGroupBox: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.backgroundColor = NSColor.quaternarySystemFill.cgColor
        layer.borderColor = NSColor.separatorColor.cgColor
        layer.borderWidth = 0.5
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
    }
}

@MainActor
final class SettingsSeparatorView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.separatorColor.cgColor
    }
}

@MainActor
struct SettingsRowViews {
    let container: NSView
    let descriptionLabel: NSTextField?
}

@MainActor
enum SettingsLayout {
    static func makeSmallSwitch(target: AnyObject?, action: Selector) -> NSSwitch {
        let control = NSSwitch()
        control.translatesAutoresizingMaskIntoConstraints = false
        control.controlSize = .small
        control.target = target
        control.action = action
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        return control
    }

    static func makeSection(title: String, rows: [NSView]) -> NSView {
        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor

        let groupBox = makeGroupBox(rows: rows)

        stack.addArrangedSubview(titleLabel)
        stack.addArrangedSubview(groupBox)

        NSLayoutConstraint.activate([
            groupBox.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])

        return stack
    }

    static func makeGroupBox(rows: [NSView]) -> SettingsGroupBox {
        let groupBox = SettingsGroupBox()
        let innerStack = NSStackView()
        innerStack.translatesAutoresizingMaskIntoConstraints = false
        innerStack.orientation = .vertical
        innerStack.alignment = .leading
        innerStack.spacing = 0

        for (index, row) in rows.enumerated() {
            if index > 0 {
                let separatorContainer = NSView()
                separatorContainer.translatesAutoresizingMaskIntoConstraints = false
                let separator = SettingsSeparatorView()
                separatorContainer.addSubview(separator)
                NSLayoutConstraint.activate([
                    separator.topAnchor.constraint(equalTo: separatorContainer.topAnchor),
                    separator.bottomAnchor.constraint(equalTo: separatorContainer.bottomAnchor),
                    separator.leadingAnchor.constraint(equalTo: separatorContainer.leadingAnchor, constant: 12),
                    separator.trailingAnchor.constraint(equalTo: separatorContainer.trailingAnchor, constant: -12),
                    separator.heightAnchor.constraint(equalToConstant: 1),
                ])
                innerStack.addArrangedSubview(separatorContainer)
                NSLayoutConstraint.activate([
                    separatorContainer.widthAnchor.constraint(equalTo: innerStack.widthAnchor),
                ])
            }

            innerStack.addArrangedSubview(row)
            NSLayoutConstraint.activate([
                row.widthAnchor.constraint(equalTo: innerStack.widthAnchor),
            ])
        }

        groupBox.addSubview(innerStack)
        NSLayoutConstraint.activate([
            innerStack.topAnchor.constraint(equalTo: groupBox.topAnchor),
            innerStack.bottomAnchor.constraint(equalTo: groupBox.bottomAnchor),
            innerStack.leadingAnchor.constraint(equalTo: groupBox.leadingAnchor),
            innerStack.trailingAnchor.constraint(equalTo: groupBox.trailingAnchor),
        ])

        return groupBox
    }

    static func makeRow(
        title: String,
        description: String? = nil,
        control: NSView,
        extraLeftView: NSView? = nil
    ) -> SettingsRowViews {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let hasDescription = (description != nil)
        let verticalPadding: CGFloat = hasDescription ? 10 : 8

        let leftStack = NSStackView()
        leftStack.translatesAutoresizingMaskIntoConstraints = false
        leftStack.orientation = .vertical
        leftStack.alignment = .leading
        leftStack.spacing = 2
        leftStack.detachesHiddenViews = true

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.required, for: .vertical)
        titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        leftStack.addArrangedSubview(titleLabel)

        var createdDescriptionLabel: NSTextField?
        if let description {
            let descLabel = NSTextField(wrappingLabelWithString: description)
            descLabel.translatesAutoresizingMaskIntoConstraints = false
            descLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            descLabel.textColor = .secondaryLabelColor
            descLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            descLabel.setContentHuggingPriority(.required, for: .vertical)
            descLabel.setContentCompressionResistancePriority(.required, for: .vertical)
            leftStack.addArrangedSubview(descLabel)
            NSLayoutConstraint.activate([
                descLabel.widthAnchor.constraint(equalTo: leftStack.widthAnchor),
            ])
            createdDescriptionLabel = descLabel
        }

        if let extraLeftView {
            extraLeftView.translatesAutoresizingMaskIntoConstraints = false
            leftStack.addArrangedSubview(extraLeftView)
            if let descLabel = createdDescriptionLabel {
                leftStack.setCustomSpacing(6, after: descLabel)
            }
        }

        control.translatesAutoresizingMaskIntoConstraints = false
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)

        row.addSubview(leftStack)
        row.addSubview(control)

        NSLayoutConstraint.activate([
            leftStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
            leftStack.trailingAnchor.constraint(equalTo: control.leadingAnchor, constant: -16),
            leftStack.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: verticalPadding),
            leftStack.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -verticalPadding),
            leftStack.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            control.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
            control.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor, constant: verticalPadding),
            control.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor, constant: -verticalPadding),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        let compactHeight = row.heightAnchor.constraint(equalToConstant: 0)
        compactHeight.priority = .defaultLow
        NSLayoutConstraint.activate([compactHeight])

        return SettingsRowViews(container: row, descriptionLabel: createdDescriptionLabel)
    }
}
