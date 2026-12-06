import AppKit
import MenuBarCore
import SharedKit

@MainActor
final class MenuBarGuidePanel: NSPanel {
    private static let panelHeight: CGFloat = 30
    private static let stripHeight: CGFloat = 3
    private static let stripToPillGap: CGFloat = 3
    private static let emptyHiddenSpanWidth: CGFloat = 120
    private static let pillSeparatorGap: CGFloat = 4
    private static let screenEdgeMargin: CGFloat = 4
    private static let labelFont = NSFont.systemFont(ofSize: 11, weight: .medium)

    private let rootView = TransparentRootView()
    private let hiddenStripView = ZoneStripView(color: .systemGray)
    private let visibleStripView = ZoneStripView(color: .controlAccentColor)
    private let hiddenPill = PillLabelView()
    private let visiblePill = PillLabelView()

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: Self.panelHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        ignoresMouseEvents = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isFloatingPanel = false
        isMovable = false
        animationBehavior = .none
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        rootView.autoresizingMask = [.width, .height]
        rootView.addSubview(hiddenStripView)
        rootView.addSubview(visibleStripView)
        rootView.addSubview(hiddenPill)
        rootView.addSubview(visiblePill)
        contentView = rootView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func showGuide(
        zones: MenuBarZones,
        separatorFrame: CGRect,
        menuBarStrip: CGRect,
        screenFrame: CGRect
    ) {
        let hiddenBaseText = zones.hiddenCount > 0 ? "Ocultos" : "← Arrastra aquí para ocultar"
        let hiddenAttributed = Self.makeHiddenLabel(baseText: hiddenBaseText, behindNotchCount: zones.behindNotchCount)
        let visibleAttributed = Self.makePlainLabel("Siempre visibles")

        let hiddenPillSize = hiddenPill.configure(attributedText: hiddenAttributed)
        let visiblePillSize = visiblePill.configure(attributedText: visibleAttributed)

        let rawHiddenMinX = zones.hiddenSpan?.lowerBound ?? (separatorFrame.minX - Self.emptyHiddenSpanWidth)
        let hiddenBarMinX = max(screenFrame.minX, min(rawHiddenMinX, separatorFrame.minX))
        let hiddenBarMaxX = max(hiddenBarMinX, min(separatorFrame.minX, screenFrame.maxX))

        let visibleBarMinX = max(screenFrame.minX, min(zones.visibleSpan.lowerBound, screenFrame.maxX))
        let visibleBarMaxX = max(visibleBarMinX, min(zones.visibleSpan.upperBound, screenFrame.maxX))

        var hiddenPillMinX: CGFloat
        if let hiddenSpan = zones.hiddenSpan, zones.hiddenCount > 0 {
            let center = (hiddenSpan.lowerBound + hiddenSpan.upperBound) / 2
            hiddenPillMinX = round(center - hiddenPillSize.width / 2)
            hiddenPillMinX = min(hiddenPillMinX, separatorFrame.minX - Self.pillSeparatorGap - hiddenPillSize.width)
        } else {
            hiddenPillMinX = round(separatorFrame.minX - Self.pillSeparatorGap - hiddenPillSize.width)
        }
        hiddenPillMinX = max(screenFrame.minX + Self.screenEdgeMargin, hiddenPillMinX)

        let visibleCenter = (visibleBarMinX + visibleBarMaxX) / 2
        var visiblePillMinX = round(visibleCenter - visiblePillSize.width / 2)
        visiblePillMinX = max(visiblePillMinX, separatorFrame.maxX + Self.pillSeparatorGap)
        visiblePillMinX = min(visiblePillMinX, screenFrame.maxX - Self.screenEdgeMargin - visiblePillSize.width)
        visiblePillMinX = max(screenFrame.minX + Self.screenEdgeMargin, visiblePillMinX)

        let panelMinX = max(screenFrame.minX, min(hiddenBarMinX, hiddenPillMinX - Self.screenEdgeMargin))
        let panelMaxX = screenFrame.maxX
        let panelWidth = max(1, panelMaxX - panelMinX)
        let panelFrame = NSRect(
            x: panelMinX,
            y: menuBarStrip.minY - Self.panelHeight,
            width: panelWidth,
            height: Self.panelHeight
        )
        setFrame(panelFrame, display: false, animate: false)

        let stripY = Self.panelHeight - Self.stripHeight
        let hiddenStripWidth = hiddenBarMaxX - hiddenBarMinX
        hiddenStripView.isHidden = hiddenStripWidth <= 0
        hiddenStripView.frame = NSRect(
            x: hiddenBarMinX - panelMinX,
            y: stripY,
            width: max(0, hiddenStripWidth),
            height: Self.stripHeight
        )

        let visibleStripWidth = visibleBarMaxX - visibleBarMinX
        visibleStripView.isHidden = visibleStripWidth <= 0
        visibleStripView.frame = NSRect(
            x: visibleBarMinX - panelMinX,
            y: stripY,
            width: max(0, visibleStripWidth),
            height: Self.stripHeight
        )

        let hiddenPillY = max(0, Self.panelHeight - Self.stripHeight - Self.stripToPillGap - hiddenPillSize.height)
        hiddenPill.isHidden = false
        hiddenPill.frame = NSRect(
            x: hiddenPillMinX - panelMinX,
            y: hiddenPillY,
            width: hiddenPillSize.width,
            height: hiddenPillSize.height
        )

        let visiblePillY = max(0, Self.panelHeight - Self.stripHeight - Self.stripToPillGap - visiblePillSize.height)
        visiblePill.isHidden = false
        visiblePill.frame = NSRect(
            x: visiblePillMinX - panelMinX,
            y: visiblePillY,
            width: visiblePillSize.width,
            height: visiblePillSize.height
        )

        orderFrontRegardless()
    }

    func showMessage(
        _ message: String,
        underSeparator separatorFrame: CGRect,
        menuBarStrip: CGRect,
        screenFrame: CGRect
    ) {
        let attributed = Self.makePlainLabel(message)
        let pillSize = hiddenPill.configure(attributedText: attributed)

        let desiredMinX = round(separatorFrame.midX - pillSize.width / 2)
        let maxMinX = max(screenFrame.minX + Self.screenEdgeMargin, screenFrame.maxX - Self.screenEdgeMargin - pillSize.width)
        let pillMinX = min(max(screenFrame.minX + Self.screenEdgeMargin, desiredMinX), maxMinX)

        let panelFrame = NSRect(
            x: pillMinX,
            y: menuBarStrip.minY - Self.panelHeight,
            width: pillSize.width,
            height: Self.panelHeight
        )
        setFrame(panelFrame, display: false, animate: false)

        hiddenStripView.isHidden = true
        visibleStripView.isHidden = true
        visiblePill.isHidden = true

        let pillY = max(0, floor((Self.panelHeight - pillSize.height) / 2))
        hiddenPill.isHidden = false
        hiddenPill.frame = NSRect(
            x: 0,
            y: pillY,
            width: pillSize.width,
            height: pillSize.height
        )

        orderFrontRegardless()
    }

    func hide() {
        guard isVisible else { return }
        orderOut(nil)
    }

    private static func makePlainLabel(_ text: String) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: labelFont,
                .foregroundColor: NSColor.labelColor,
            ]
        )
    }

    private static func makeHiddenLabel(baseText: String, behindNotchCount: Int) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: makePlainLabel(baseText))
        if behindNotchCount > 0 {
            let suffix = behindNotchCount == 1
                ? " · 1 no cabe por el notch"
                : " · \(behindNotchCount) no caben por el notch"
            let warning = NSAttributedString(
                string: suffix,
                attributes: [
                    .font: labelFont,
                    .foregroundColor: NSColor.systemOrange,
                ]
            )
            result.append(warning)
        }
        return result
    }
}

@MainActor
private final class ZoneStripView: NSView {
    private let color: NSColor

    init(color: NSColor) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.backgroundColor = color.cgColor
        layer.cornerRadius = 1.5
        layer.cornerCurve = .continuous
    }
}

@MainActor
private final class PillLabelView: NSVisualEffectView {
    private static let verticalPadding: CGFloat = 4
    private static let horizontalPadding: CGFloat = 8

    private let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        label.isBezeled = false
        label.drawsBackground = false
        label.isEditable = false
        label.isSelectable = false
        label.lineBreakMode = .byClipping
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(attributedText: NSAttributedString) -> NSSize {
        label.attributedStringValue = attributedText
        label.sizeToFit()
        let textWidth = ceil(label.frame.width)
        let textHeight = ceil(label.frame.height)
        label.frame = NSRect(
            x: Self.horizontalPadding,
            y: Self.verticalPadding,
            width: textWidth,
            height: textHeight
        )
        return NSSize(
            width: textWidth + Self.horizontalPadding * 2,
            height: textHeight + Self.verticalPadding * 2
        )
    }
}
