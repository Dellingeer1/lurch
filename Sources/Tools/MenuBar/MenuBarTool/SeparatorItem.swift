import AppKit
import MenuBarCore
import QuartzCore

@MainActor
final class SeparatorItem: NSObject {
    private static let autosaveName = "menubar.separator"
    private static let preferredPositionKey = "NSStatusItem Preferred Position \(autosaveName)"
    private static let expandedLength: CGFloat = 20
    private static let defaultHeight: CGFloat = 22
    private static let rotationDuration: TimeInterval = 0.2
    private static let collapsedToolTip = "Mostrar íconos ocultos"
    private static let expandedToolTip = "Ocultar íconos"
    private static let accessibilityLabel = "Mostrar u ocultar íconos de la barra de menús"

    var onClick: (() -> Void)?

    private var statusItem: NSStatusItem?
    private var arrowView: ArrowImageView?
    private lazy var arrowImage: NSImage? = Self.makeArrowImage()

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
    }

    func hide() {
        guard let statusItem else { return }
        setHighlighted(false)
        expand(animated: false)
        let savedPosition = UserDefaults.standard.object(forKey: Self.preferredPositionKey)
        statusItem.isVisible = false
        if let savedPosition {
            UserDefaults.standard.set(savedPosition, forKey: Self.preferredPositionKey)
        }
    }

    func expand(animated: Bool) {
        guard let statusItem else { return }
        statusItem.length = Self.expandedLength
        positionArrow()
        arrowView?.toolTip = Self.expandedToolTip
        setArrowRotation(180, animated: animated)
    }

    func collapse(animated: Bool) {
        guard let statusItem else { return }
        statusItem.length = MenuBarGeometry.collapsedLength(
            screenWidths: NSScreen.screens.map { $0.frame.width }
        )
        positionArrow()
        arrowView?.toolTip = Self.collapsedToolTip
        setArrowRotation(0, animated: animated)
    }

    func setHighlighted(_ highlighted: Bool) {
        arrowView?.contentTintColor = highlighted ? .controlAccentColor : nil
    }

    private func ensureStatusItem() -> NSStatusItem {
        if let statusItem {
            return statusItem
        }
        let item = NSStatusBar.system.statusItem(withLength: Self.expandedLength)
        item.autosaveName = Self.autosaveName
        item.behavior = []
        if let button = item.button {
            button.image = nil
            button.title = ""
            button.target = self
            button.action = #selector(handleClick)
            button.sendAction(on: [.leftMouseUp])
            button.setAccessibilityLabel(Self.accessibilityLabel)
            (button.cell as? NSButtonCell)?.highlightsBy = []

            let arrowHeight = button.bounds.height > 0 ? button.bounds.height : Self.defaultHeight
            let arrow = ArrowImageView(
                frame: NSRect(
                    x: button.bounds.width - Self.expandedLength,
                    y: 0,
                    width: Self.expandedLength,
                    height: arrowHeight
                )
            )
            arrow.wantsLayer = true
            arrow.autoresizingMask = [.minXMargin, .height]
            arrow.image = arrowImage
            arrow.imageAlignment = .alignCenter
            arrow.imageScaling = .scaleNone
            arrow.toolTip = Self.collapsedToolTip
            button.addSubview(arrow)
            arrowView = arrow
        }
        statusItem = item
        positionArrow()
        return item
    }

    private func positionArrow() {
        guard let button = statusItem?.button, let arrowView else { return }
        let rotation = arrowView.frameCenterRotation
        let height = button.bounds.height > 0 ? button.bounds.height : Self.defaultHeight
        arrowView.frameCenterRotation = 0
        arrowView.frame = NSRect(
            x: button.bounds.width - Self.expandedLength,
            y: 0,
            width: Self.expandedLength,
            height: height
        )
        arrowView.frameCenterRotation = rotation
    }

    private func setArrowRotation(_ angle: CGFloat, animated: Bool) {
        guard let arrowView else { return }
        let shouldAnimate = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if shouldAnimate && abs(arrowView.frameCenterRotation - angle) > 0.01 {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.rotationDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                arrowView.animator().frameCenterRotation = angle
            }
        } else {
            arrowView.frameCenterRotation = angle
        }
    }

    @objc private func handleClick() {
        guard let button = statusItem?.button,
              let arrowView,
              let event = NSApp.currentEvent else {
            return
        }
        let pointInButton = button.convert(event.locationInWindow, from: nil)
        let arrowFrameInButton = button.convert(arrowView.bounds, from: arrowView)
        guard arrowFrameInButton.contains(pointInButton) else {
            return
        }
        onClick?()
    }

    private static func makeArrowImage() -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let image = NSImage(
            systemSymbolName: "chevron.compact.left",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }
}

@MainActor
private final class ArrowImageView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
