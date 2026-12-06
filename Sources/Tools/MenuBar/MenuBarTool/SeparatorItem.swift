import AppKit

@MainActor
final class SeparatorItem {
    private static let autosaveName = "menubar.separator"
    private static let preferredPositionKey = "NSStatusItem Preferred Position \(autosaveName)"
    private static let expandedLength: CGFloat = 12
    private static let collapsedLength: CGFloat = 10_000
    private static let expandedToolTip = "Lo que está a la izquierda de esta línea se oculta. Para mover un ícono, mantén ⌘ y arrástralo."
    private static let accessibilityLabel = "Separador de íconos ocultos"

    private var statusItem: NSStatusItem?
    private lazy var expandedImage: NSImage = Self.makeSeparatorImage()

    var frameOnScreen: NSRect? {
        guard let statusItem, statusItem.isVisible, let window = statusItem.button?.window else {
            return nil
        }
        return window.frame
    }

    var windowNumber: Int? {
        statusItem?.button?.window?.windowNumber
    }

    func show() {
        let item = ensureStatusItem()
        item.isVisible = true
        expand()
    }

    func hide() {
        guard let statusItem else { return }
        setHighlighted(false)
        expand()
        let savedPosition = UserDefaults.standard.object(forKey: Self.preferredPositionKey)
        statusItem.isVisible = false
        if let savedPosition {
            UserDefaults.standard.set(savedPosition, forKey: Self.preferredPositionKey)
        }
    }

    func expand() {
        guard let statusItem else { return }
        statusItem.length = Self.expandedLength
        if let button = statusItem.button {
            button.image = expandedImage
            button.toolTip = Self.expandedToolTip
        }
    }

    func collapse() {
        guard let statusItem else { return }
        statusItem.length = Self.collapsedLength
        if let button = statusItem.button {
            button.image = nil
            button.toolTip = nil
            button.contentTintColor = nil
        }
    }

    func setHighlighted(_ highlighted: Bool) {
        statusItem?.button?.contentTintColor = highlighted ? .controlAccentColor : nil
    }

    private func ensureStatusItem() -> NSStatusItem {
        if let statusItem {
            return statusItem
        }
        let item = NSStatusBar.system.statusItem(withLength: Self.expandedLength)
        item.autosaveName = Self.autosaveName
        item.behavior = []
        if let button = item.button {
            button.target = nil
            button.action = nil
            button.image = expandedImage
            button.toolTip = Self.expandedToolTip
            button.setAccessibilityLabel(Self.accessibilityLabel)
        }
        statusItem = item
        return item
    }

    private static func makeSeparatorImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 4, height: 16), flipped: false) { _ in
            let lineRect = NSRect(x: 1.25, y: 1, width: 1.5, height: 14)
            let path = NSBezierPath(roundedRect: lineRect, xRadius: 0.75, yRadius: 0.75)
            NSColor.black.withAlphaComponent(0.55).setFill()
            path.fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
