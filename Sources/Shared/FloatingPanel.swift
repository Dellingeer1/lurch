import AppKit
import QuartzCore

/// Panel flotante compartido estilo Spotlight de macOS 26 con animaciones suaves y apariencia `.aqua` fija.
@MainActor
public final class FloatingPanel: NSPanel {
    /// Punto único de entrada para atajos y navegación por teclado del panel.
    public var onKeyDown: ((NSEvent) -> Bool)?

    public let panelWidth: CGFloat

    private var anchoredTopY: CGFloat?
    private var currentTargetHeight: CGFloat
    private var shouldAnimateNextAppear = false
    private var literalFieldEditor: LiteralFieldEditor?

    public init(width: CGFloat, initialHeight: CGFloat = PanelStyle.searchBarHeight) {
        self.panelWidth = width
        self.currentTargetHeight = initialHeight
        let initialRect = NSRect(
            x: 0,
            y: 0,
            width: width,
            height: initialHeight
        )
        super.init(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // Siempre claro: apariencia .aqua fija independientemente del modo oscuro del sistema.
        appearance = NSAppearance(named: .aqua)
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // Nivel por encima de la barra de menú y de apps a pantalla completa.
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        animationBehavior = .none
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        if object is NSTextField {
            if let literalFieldEditor {
                return literalFieldEditor
            }
            guard createFlag else {
                return nil
            }
            let editor = LiteralFieldEditor.fieldEditor()
            literalFieldEditor = editor
            return editor
        }
        return super.fieldEditor(createFlag, for: object)
    }

    public override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKeyDown?(event) == true {
            return
        }
        super.sendEvent(event)
    }

    public override func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        displayIfNeeded()
        invalidateShadow()
        if shouldAnimateNextAppear {
            shouldAnimateNextAppear = false
            playAppearAnimation()
        }
    }

    public override func orderOut(_ sender: Any?) {
        shouldAnimateNextAppear = false
        contentView?.layer?.removeAnimation(forKey: "spotlightAppearScale")
        alphaValue = 1.0
        super.orderOut(sender)
    }

    /// Posiciona el panel en la pantalla donde está el cursor: centrado horizontalmente
    /// y con el borde superior al 22 % del alto de `visibleFrame`.
    public func positionOnActiveScreen(height: CGFloat) {
        shouldAnimateNextAppear = !isVisible

        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen else { return }

        let visibleFrame = screen.visibleFrame
        let width = panelWidth
        let topY = round(visibleFrame.maxY - (visibleFrame.height * PanelStyle.topScreenOffsetFraction))
        let originX = round(visibleFrame.midX - (width / 2.0))
        let originY = round(topY - height)

        anchoredTopY = topY
        currentTargetHeight = height

        setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true, animate: false)
        invalidateShadow()
    }

    /// Cambia el alto del panel creciendo o encogiendo hacia abajo sin mover el borde superior.
    /// Usa `NSAnimationContext` + `animator().setFrame` (90 ms ease-out), nunca `setFrame(animate: true)`.
    public func updateHeight(_ height: CGFloat, animated: Bool = true) {
        guard abs(currentTargetHeight - height) > 0.5 else { return }
        currentTargetHeight = height

        let topY = anchoredTopY ?? frame.maxY
        var nextFrame = frame
        nextFrame.size.height = height
        nextFrame.origin.y = round(topY - height)

        guard PanelStyle.animationsEnabled, animated, isVisible else {
            setFrame(nextFrame, display: true, animate: false)
            invalidateShadow()
            return
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = PanelStyle.heightAnimationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            self.animator().setFrame(nextFrame, display: true)
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                self?.displayIfNeeded()
                self?.invalidateShadow()
            }
        })
    }

    private func playAppearAnimation() {
        guard PanelStyle.animationsEnabled else {
            alphaValue = 1.0
            return
        }

        alphaValue = 0.0

        if let contentView {
            contentView.wantsLayer = true
            if let layer = contentView.layer {
                let cx = contentView.bounds.midX
                let cy = contentView.bounds.midY
                let s = PanelStyle.appearInitialScale
                var startTransform = CATransform3DIdentity
                startTransform = CATransform3DTranslate(startTransform, cx, cy, 0)
                startTransform = CATransform3DScale(startTransform, s, s, 1)
                startTransform = CATransform3DTranslate(startTransform, -cx, -cy, 0)

                let scaleAnim = CABasicAnimation(keyPath: "transform")
                scaleAnim.fromValue = NSValue(caTransform3D: startTransform)
                scaleAnim.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                scaleAnim.duration = PanelStyle.appearDuration
                scaleAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(scaleAnim, forKey: "spotlightAppearScale")
            }
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = PanelStyle.appearDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.animator().alphaValue = 1.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                self?.displayIfNeeded()
                self?.invalidateShadow()
            }
        })
    }
}
