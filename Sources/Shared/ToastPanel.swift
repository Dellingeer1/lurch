import AppKit
import QuartzCore

@MainActor
public final class ToastPanel: NSPanel {
    private static let panelHeight: CGFloat = 48
    private static let horizontalMargin: CGFloat = 16
    private static let maxPanelWidth: CGFloat = 480
    private static let topOffset: CGFloat = 64
    private static let symbolSpacing: CGFloat = 10
    private static let symbolPointSize: CGFloat = 18
    private static let messageFont = NSFont.systemFont(ofSize: 15, weight: .medium)
    private static let fadeInDuration: TimeInterval = 0.2
    private static let displayDurationSeconds: Double = 4.0
    private static let fadeOutDuration: TimeInterval = 0.3

    private let rootView = TransparentRootView()
    private let surfaceView = RoundedPanelSurfaceView()
    private let contentStackView = NSStackView()
    private let iconView = NSImageView()
    private let messageLabel = NSTextField(labelWithString: "")

    private var dismissTask: Task<Void, Never>?
    private var presentationGeneration: UInt64 = 0

    public init() {
        let initialRect = NSRect(x: 0, y: 0, width: 240, height: Self.panelHeight)
        super.init(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        appearance = NSAppearance(named: .aqua)
        isFloatingPanel = true
        ignoresMouseEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        animationBehavior = .none

        configureContentView(frame: initialRect)
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public func show(
        message: String,
        symbolName: String,
        symbolTintColor: NSColor = .systemGreen
    ) {
        dismissTask?.cancel()
        dismissTask = nil
        presentationGeneration &+= 1
        let generation = presentationGeneration

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: Self.symbolPointSize, weight: .medium)
        let symbolImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfig)
        iconView.image = symbolImage
        iconView.contentTintColor = symbolTintColor
        iconView.isHidden = (symbolImage == nil)

        messageLabel.stringValue = message

        let width = targetPanelWidth(hasSymbol: symbolImage != nil)
        positionOnActiveScreen(width: width)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let wasVisible = isVisible

        if reduceMotion {
            alphaValue = 1.0
            orderFrontRegardless()
            displayIfNeeded()
            invalidateShadow()
        } else {
            if !wasVisible {
                alphaValue = 0.0
            }
            orderFrontRegardless()
            displayIfNeeded()
            invalidateShadow()

            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Self.fadeInDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.animator().alphaValue = 1.0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.presentationGeneration == generation else { return }
                    self.displayIfNeeded()
                    self.invalidateShadow()
                }
            })
        }

        announceForVoiceOver(message)

        let waitBeforeDismiss = (reduceMotion || wasVisible)
            ? Self.displayDurationSeconds
            : Self.fadeInDuration + Self.displayDurationSeconds

        dismissTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(waitBeforeDismiss))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.presentationGeneration == generation else { return }
            self.dismissTask = nil
            self.dismissAnimated(generation: generation)
        }
    }

    public func hide() {
        dismissTask?.cancel()
        dismissTask = nil
        presentationGeneration &+= 1
        orderOut(nil)
        alphaValue = 1.0
    }

    private func configureContentView(frame: NSRect) {
        rootView.frame = frame
        rootView.autoresizingMask = [.width, .height]

        surfaceView.frame = frame
        surfaceView.autoresizingMask = [.width, .height]

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleNone
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)

        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.font = Self.messageFont
        messageLabel.textColor = PanelStyle.primaryTextColor
        messageLabel.maximumNumberOfLines = 1
        messageLabel.lineBreakMode = .byTruncatingTail
        messageLabel.usesSingleLineMode = true
        messageLabel.cell?.truncatesLastVisibleLine = true
        messageLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        contentStackView.translatesAutoresizingMaskIntoConstraints = false
        contentStackView.orientation = .horizontal
        contentStackView.alignment = .centerY
        contentStackView.spacing = Self.symbolSpacing
        contentStackView.detachesHiddenViews = true
        contentStackView.addArrangedSubview(iconView)
        contentStackView.addArrangedSubview(messageLabel)

        surfaceView.addSubview(contentStackView)
        rootView.addSubview(surfaceView)

        NSLayoutConstraint.activate([
            contentStackView.leadingAnchor.constraint(
                equalTo: surfaceView.leadingAnchor,
                constant: Self.horizontalMargin
            ),
            contentStackView.trailingAnchor.constraint(
                equalTo: surfaceView.trailingAnchor,
                constant: -Self.horizontalMargin
            ),
            contentStackView.centerYAnchor.constraint(equalTo: surfaceView.centerYAnchor),
        ])

        contentView = rootView
    }

    private func targetPanelWidth(hasSymbol: Bool) -> CGFloat {
        let iconWidth = hasSymbol ? ceil(iconView.fittingSize.width) + Self.symbolSpacing : 0
        let textWidth = ceil(messageLabel.fittingSize.width)
        let desiredWidth = Self.horizontalMargin * 2 + iconWidth + textWidth
        return min(Self.maxPanelWidth, max(Self.panelHeight, desiredWidth))
    }

    private func positionOnActiveScreen(width: CGFloat) {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen else { return }

        let visibleFrame = screen.visibleFrame
        let topY = round(visibleFrame.maxY - Self.topOffset)
        let originX = round(visibleFrame.midX - (width / 2.0))
        let originY = round(topY - Self.panelHeight)

        setFrame(
            NSRect(x: originX, y: originY, width: width, height: Self.panelHeight),
            display: true,
            animate: false
        )
        invalidateShadow()
    }

    private func dismissAnimated(generation: UInt64) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            orderOut(nil)
            alphaValue = 1.0
            return
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.fadeOutDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.presentationGeneration == generation else { return }
                self.orderOut(nil)
                self.alphaValue = 1.0
            }
        })
    }

    private func announceForVoiceOver(_ message: String) {
        guard let application = NSApp else { return }
        NSAccessibility.post(
            element: application,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }
}
