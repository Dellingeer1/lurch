import AppKit
import QuartzCore

/// Panel flotante estilo Spotlight de macOS 26 con animaciones suaves y modo claro/oscuro automático.
@MainActor
final class SearchPanel: NSPanel {
    /// Punto único de entrada para atajos y navegación por teclado del panel.
    var onKeyDown: ((NSEvent) -> Bool)?

    private var anchoredTopY: CGFloat?
    private var currentTargetHeight: CGFloat = Theme.panelHeight(forResultCount: 0)
    private var shouldAnimateNextAppear = false

    init() {
        let initialRect = NSRect(
            x: 0,
            y: 0,
            width: Theme.panelWidth,
            height: Theme.panelHeight(forResultCount: 0)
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

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKeyDown?(event) == true {
            return
        }
        super.sendEvent(event)
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        displayIfNeeded()
        invalidateShadow()
        if shouldAnimateNextAppear {
            shouldAnimateNextAppear = false
            playAppearAnimation()
        }
    }

    override func orderOut(_ sender: Any?) {
        shouldAnimateNextAppear = false
        contentView?.layer?.removeAnimation(forKey: "spotlightAppearScale")
        alphaValue = 1.0
        super.orderOut(sender)
    }

    /// Posiciona el panel en la pantalla donde está el cursor: centrado horizontalmente
    /// y con el borde superior al 22 % del alto de `visibleFrame`.
    func positionOnActiveScreen(height: CGFloat) {
        shouldAnimateNextAppear = !isVisible

        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen else { return }

        let visibleFrame = screen.visibleFrame
        let width = Theme.panelWidth
        let topY = round(visibleFrame.maxY - (visibleFrame.height * 0.22))
        let originX = round(visibleFrame.midX - (width / 2.0))
        let originY = round(topY - height)

        anchoredTopY = topY
        currentTargetHeight = height

        setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true, animate: false)
        invalidateShadow()
    }

    /// Cambia el alto del panel creciendo o encogiendo hacia abajo sin mover el borde superior.
    /// Usa `NSAnimationContext` + `animator().setFrame` (90 ms ease-out), nunca `setFrame(animate: true)`.
    func updateHeight(_ height: CGFloat, animated: Bool = true) {
        guard abs(currentTargetHeight - height) > 0.5 else { return }
        currentTargetHeight = height

        let topY = anchoredTopY ?? frame.maxY
        var nextFrame = frame
        nextFrame.size.height = height
        nextFrame.origin.y = round(topY - height)

        guard Theme.animationsEnabled, animated, isVisible else {
            setFrame(nextFrame, display: true, animate: false)
            invalidateShadow()
            return
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Theme.heightAnimationDuration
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
        guard Theme.animationsEnabled else {
            alphaValue = 1.0
            return
        }

        alphaValue = 0.0

        if let contentView {
            contentView.wantsLayer = true
            if let layer = contentView.layer {
                let cx = contentView.bounds.midX
                let cy = contentView.bounds.midY
                let s = Theme.appearInitialScale
                var startTransform = CATransform3DIdentity
                startTransform = CATransform3DTranslate(startTransform, cx, cy, 0)
                startTransform = CATransform3DScale(startTransform, s, s, 1)
                startTransform = CATransform3DTranslate(startTransform, -cx, -cy, 0)

                let scaleAnim = CABasicAnimation(keyPath: "transform")
                scaleAnim.fromValue = NSValue(caTransform3D: startTransform)
                scaleAnim.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                scaleAnim.duration = Theme.appearDuration
                scaleAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(scaleAnim, forKey: "spotlightAppearScale")
            }
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Theme.appearDuration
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
