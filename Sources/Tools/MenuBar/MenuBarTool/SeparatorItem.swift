import AppKit
import MenuBarCore

@MainActor
final class SeparatorItem: NSObject {
    private static let spacerAutosaveName = "menubar.separator"
    private static let arrowAutosaveName = "menubar.arrow"
    private static let spacerPositionKey = "NSStatusItem Preferred Position \(spacerAutosaveName)"
    private static let arrowPositionKey = "NSStatusItem Preferred Position \(arrowAutosaveName)"
    private static let spacerBackupKey = "menuBar.arrowPosition"
    private static let arrowBackupKey = "menuBar.toggleArrowPosition"
    private static let collapsedToolTip = "Mostrar íconos ocultos"
    private static let expandedToolTip = "Ocultar íconos"
    private static let accessibilityLabel = "Mostrar u ocultar íconos de la barra de menús"

    var onClick: (() -> Void)?

    private var spacerItem: NSStatusItem?
    private var arrowItem: NSStatusItem?
    private var isCollapsed = false
    private var isHighlighted = false
    private lazy var leftArrowImage: NSImage? = Self.makeArrowImage("chevron.compact.left")
    private lazy var rightArrowImage: NSImage? = Self.makeArrowImage("chevron.compact.right")

    var frameOnScreen: NSRect? {
        spacerItem?.button?.window?.frame
    }

    var windowNumber: Int? {
        spacerItem?.button?.window?.windowNumber
    }

    func show() {
        guard spacerItem == nil, arrowItem == nil else { return }
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.spacerPositionKey) == nil,
           let backup = defaults.object(forKey: Self.spacerBackupKey) {
            defaults.set(backup, forKey: Self.spacerPositionKey)
        }
        if defaults.object(forKey: Self.arrowPositionKey) == nil {
            if let backup = defaults.object(forKey: Self.arrowBackupKey) {
                defaults.set(backup, forKey: Self.arrowPositionKey)
            } else if let spacerPosition = defaults.object(forKey: Self.spacerPositionKey) as? Double {
                defaults.set(spacerPosition - 1, forKey: Self.arrowPositionKey)
            }
        }

        let spacer = NSStatusBar.system.statusItem(withLength: 0)
        spacer.autosaveName = Self.spacerAutosaveName
        spacer.behavior = []
        if !spacer.isVisible {
            spacer.isVisible = true
        }
        if let button = spacer.button {
            button.image = nil
            button.title = ""
            (button.cell as? NSButtonCell)?.highlightsBy = []
            button.setAccessibilityElement(false)
        }
        spacerItem = spacer

        let arrow = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        arrow.autosaveName = Self.arrowAutosaveName
        arrow.behavior = []
        if !arrow.isVisible {
            arrow.isVisible = true
        }
        if let button = arrow.button {
            button.title = ""
            button.target = self
            button.action = #selector(handleClick)
            button.sendAction(on: [.leftMouseUp])
            button.setAccessibilityLabel(Self.accessibilityLabel)
        }
        arrowItem = arrow
        isCollapsed = false
        applyAppearance()
    }

    func hide() {
        backupPosition()
        if let spacerItem {
            NSStatusBar.system.removeStatusItem(spacerItem)
        }
        if let arrowItem {
            NSStatusBar.system.removeStatusItem(arrowItem)
        }
        spacerItem = nil
        arrowItem = nil
        isHighlighted = false
        isCollapsed = false
    }

    func expand(animated: Bool) {
        isCollapsed = false
        applyAppearance()
        backupPosition()
    }

    @discardableResult
    func collapse(animated: Bool) -> Bool {
        if let spacerFrame = spacerItem?.button?.window?.frame,
           let arrowFrame = arrowItem?.button?.window?.frame,
           arrowFrame.minX < spacerFrame.minX {
            return false
        }
        backupPosition()
        isCollapsed = true
        applyAppearance()
        return true
    }

    func setHighlighted(_ highlighted: Bool) {
        isHighlighted = highlighted
        applyAppearance()
    }

    func backupPosition() {
        backup(item: spacerItem, systemKey: Self.spacerPositionKey, backupKey: Self.spacerBackupKey, onlyWhenNarrow: true)
        backup(item: arrowItem, systemKey: Self.arrowPositionKey, backupKey: Self.arrowBackupKey, onlyWhenNarrow: false)
    }

    private func backup(item: NSStatusItem?, systemKey: String, backupKey: String, onlyWhenNarrow: Bool) {
        let defaults = UserDefaults.standard
        if let position = defaults.object(forKey: systemKey) {
            defaults.set(position, forKey: backupKey)
            return
        }
        guard let item,
              let window = item.button?.window,
              let screen = window.screen,
              window.frame.width > 0,
              !onlyWhenNarrow || window.frame.width < 100 else {
            return
        }
        defaults.set(Double(screen.frame.maxX - window.frame.minX), forKey: backupKey)
    }

    private func applyAppearance() {
        if let spacerItem {
            if isCollapsed {
                spacerItem.length = MenuBarGeometry.collapsedLength(
                    screenWidths: NSScreen.screens.map { $0.frame.width }
                )
                spacerItem.button?.image = nil
            } else {
                spacerItem.length = 0
                spacerItem.button?.image = nil
            }
        }
        if let button = arrowItem?.button {
            button.image = isCollapsed ? leftArrowImage : rightArrowImage
            button.toolTip = isCollapsed ? Self.collapsedToolTip : Self.expandedToolTip
            button.contentTintColor = isHighlighted ? .controlAccentColor : nil
        }
    }

    @objc private func handleClick() {
        onClick?()
    }

    private static func makeArrowImage(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }
}
