import AppKit
import QuartzCore

/// Vista raíz 100 % transparente para que el respaldo de la ventana no pinte las esquinas exteriores.
@MainActor
public final class TransparentRootView: NSView {
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = CGColor.clear
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }

    public override var isOpaque: Bool { false }
}

/// Superficie sólida redondeada del panel (`#F2F2F4`, esquinas continuas de 26 pt).
/// Dibuja únicamente dentro del rectángulo redondeado para que WindowServer ajuste la sombra a la curva.
@MainActor
public final class RoundedPanelSurfaceView: NSView {
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = PanelStyle.backgroundColor.cgColor
        layer?.cornerRadius = PanelStyle.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }

    public override var isOpaque: Bool { false }
}

/// Fondo de selección redondeado con color fijo `#DADADC`.
@MainActor
public final class SelectionPillView: NSView {
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.zPosition = -1
        layer?.backgroundColor = PanelStyle.selectedRowBackgroundColor.cgColor
        layer?.cornerRadius = PanelStyle.selectionCornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }
}
