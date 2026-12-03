import AppKit
import QuartzCore

/// Ventana flotante reutilizable que muestra la vista previa translúcida durante el arrastre a bordes o esquinas (sección 3 de docs/WINDOWS.md).
@MainActor
final class SnapPreviewPanel: NSPanel {
    private static let animationDuration: TimeInterval = 0.10

    private let previewView = SnapPreviewView()

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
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
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        level = .normal

        previewView.autoresizingMask = [.width, .height]
        contentView = previewView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Muestra la vista previa en `targetFrame`, ordenada justo debajo de la ventana arrastrada (`belowWindowNumber`).
    /// Aparece con fundido de 100 ms y se desliza en 100 ms ease-out al cambiar de zona.
    func show(frame targetFrame: NSRect, belowWindowNumber: Int) {
        if !isVisible {
            setFrame(targetFrame, display: true, animate: false)
            alphaValue = 0.0
            order(.below, relativeTo: belowWindowNumber)

            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.animationDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.animator().alphaValue = 1.0
            }
            return
        }

        order(.below, relativeTo: belowWindowNumber)

        guard abs(frame.minX - targetFrame.minX) > 0.5 ||
              abs(frame.minY - targetFrame.minY) > 0.5 ||
              abs(frame.width - targetFrame.width) > 0.5 ||
              abs(frame.height - targetFrame.height) > 0.5 else {
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.animationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            self.animator().setFrame(targetFrame, display: true)
        }
    }

    /// Oculta la vista previa al instante.
    func hide() {
        guard isVisible else { return }
        orderOut(nil)
        alphaValue = 1.0
    }
}

/// Superficie visual de la vista previa: esquinas continuas de 12 pt, relleno blanco al 22 %,
/// borde blanco de 1 pt al 70 % y borde exterior negro de 1 pt al 18 % para leerse sobre fondos claros y oscuros.
@MainActor
private final class SnapPreviewView: NSView {
    private let innerView = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = CGColor.clear
        layer?.cornerRadius = 12.0
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1.0
        layer?.borderColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.18).cgColor

        innerView.translatesAutoresizingMaskIntoConstraints = false
        innerView.wantsLayer = true
        innerView.layer?.backgroundColor = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22).cgColor
        innerView.layer?.cornerRadius = 11.0
        innerView.layer?.cornerCurve = .continuous
        innerView.layer?.borderWidth = 1.0
        innerView.layer?.borderColor = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.70).cgColor

        addSubview(innerView)
        NSLayoutConstraint.activate([
            innerView.topAnchor.constraint(equalTo: topAnchor, constant: 1.0),
            innerView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 1.0),
            innerView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1.0),
            innerView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1.0),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }

    override var isOpaque: Bool { false }
}
