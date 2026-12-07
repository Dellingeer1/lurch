import AppKit
import MenuBarCore
import QuartzCore

@MainActor
final class SeparatorItem: NSObject {
    private static let autosaveName = "menubar.separator"
    private static let preferredPositionKey = "NSStatusItem Preferred Position \(autosaveName)"
    private static let backupPositionKey = "menuBar.arrowPosition"
    private static let expandedLength: CGFloat = 24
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
        guard let statusItem,
              let arrowView,
              !arrowView.isHidden,
              let window = statusItem.button?.window else {
            return nil
        }
        return window.frame
    }

    var windowNumber: Int? {
        statusItem?.button?.window?.windowNumber
    }

    func show() {
        let item = ensureStatusItem()
        if !item.isVisible {
            item.isVisible = true
        }
        arrowView?.isHidden = false
    }

    func hide() {
        guard let statusItem else { return }
        setHighlighted(false)
        statusItem.length = 0
        arrowView?.isHidden = true
    }

    func expand(animated: Bool) {
        guard let statusItem else { return }
        statusItem.length = Self.expandedLength
        positionArrow()
        arrowView?.toolTip = Self.expandedToolTip
        setArrowRotation(180, animated: animated)
        backupPosition()
    }

    func collapse(animated: Bool) {
        guard let statusItem else { return }
        statusItem.length = MenuBarGeometry.collapsedLength(
            screenWidths: NSScreen.screens.map { $0.frame.width }
        )
        positionArrow()
        arrowView?.toolTip = Self.collapsedToolTip
        setArrowRotation(0, animated: animated)
        backupPosition()
    }

    func backupPosition() {
        let defaults = UserDefaults.standard
        if let position = defaults.object(forKey: Self.preferredPositionKey) {
            defaults.set(position, forKey: Self.backupPositionKey)
            return
        }
        guard let statusItem,
              statusItem.length == Self.expandedLength,
              let arrowView,
              !arrowView.isHidden,
              let window = statusItem.button?.window,
              let screen = window.screen,
              window.frame.width > 0,
              window.frame.width < 100 else {
            return
        }
        let position = Double(screen.frame.maxX - window.frame.minX)
        defaults.set(position, forKey: Self.backupPositionKey)
    }

    func setHighlighted(_ highlighted: Bool) {
        arrowView?.isHighlighted = highlighted
    }

    private func ensureStatusItem() -> NSStatusItem {
        if let statusItem {
            return statusItem
        }
        restorePositionBackupIfNeeded()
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

    private func restorePositionBackupIfNeeded() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.preferredPositionKey) == nil,
           let backup = defaults.object(forKey: Self.backupPositionKey) {
            defaults.set(backup, forKey: Self.preferredPositionKey)
        }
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
              !arrowView.isHidden,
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
        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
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
    override var isHighlighted: Bool {
        didSet { updateTint() }
    }

    override var allowsVibrancy: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTint()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTint()
    }

    private func updateTint() {
        if isHighlighted {
            contentTintColor = .controlAccentColor
            return
        }
        let match = effectiveAppearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
        let isDark = match == .darkAqua || match == .vibrantDark
        contentTintColor = isDark ? .white : .black
    }
}
