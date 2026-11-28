import AppKit

/// Panel flotante sin borde ni animaciones que aloja la barra de búsqueda y la lista de resultados.
@MainActor
final class SearchPanel: NSPanel {
    /// Punto único de entrada para atajos y navegación por teclado del panel.
    var onKeyDown: ((NSEvent) -> Bool)?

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

        // Tema claro fijo: no sigue el modo oscuro del sistema.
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

    /// Posiciona el panel en la pantalla donde está el cursor: centrado horizontalmente
    /// y con el borde superior al 22 % del alto de `visibleFrame`.
    func positionOnActiveScreen(height: CGFloat) {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen else { return }

        let visibleFrame = screen.visibleFrame
        let width = Theme.panelWidth
        let topY = visibleFrame.maxY - (visibleFrame.height * 0.22)
        let originX = round(visibleFrame.midX - (width / 2.0))
        let originY = round(topY - height)

        setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true, animate: false)
        invalidateShadow()
    }

    /// Cambia el alto del panel creciendo o encogiendo hacia abajo sin mover el borde superior.
    func updateHeight(_ height: CGFloat) {
        guard abs(frame.size.height - height) > 0.5 else { return }
        var nextFrame = frame
        let topY = nextFrame.maxY
        nextFrame.size.height = height
        nextFrame.origin.y = topY - height
        setFrame(nextFrame, display: true, animate: false)
        invalidateShadow()
    }
}
