import AppKit
import os
import SharedKit

/// Ventana normal de Ajustes de Spotlight Light (sección 15 de docs/SPEC.md).
/// Se crea una sola vez, se centra en la pantalla del mouse, aplica cambios al instante
/// y se cierra con Esc, ⌘W o ⌘Q devolviendo el foco a la app anterior.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private static let windowWidth: CGFloat = 460
    private static let retentionOptions: [(title: String, days: Int)] = [
        ("24 horas", 1),
        ("7 días", 7),
        ("1 mes", 30),
        ("3 meses", 90),
    ]

    var onClipboardEnabledChange: ((Bool) -> Void)?
    var onRetentionDaysChange: ((Int) -> Void)?
    var onClearHistory: (() -> Void)?

    private let settings: AppSettings
    private let logger = Logger(subsystem: logSubsystem, category: "app")

    private lazy var settingsWindow: SettingsWindow = buildWindow()
    private let enabledCheckbox = NSButton(
        checkboxWithTitle: "Guardar el historial del portapapeles",
        target: nil,
        action: nil
    )
    private let retentionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let clearButton = NSButton(title: "Borrar historial…", target: nil, action: nil)

    init(settings: AppSettings) {
        self.settings = settings
        super.init()
    }

    /// Muestra y trae al frente la ventana de Ajustes centrada en la pantalla donde está el mouse.
    func show() {
        let window = settingsWindow
        syncControlsFromSettings()
        if !window.isVisible {
            centerOnMouseScreen(window)
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    public func windowWillClose(_ notification: Notification) {
        // Devuelve el foco a la app anterior al cerrar Ajustes (sección 15.2).
        NSApp.hide(nil)
    }

    // MARK: - Acciones

    @objc private func handleEnabledToggle() {
        let enabled = (enabledCheckbox.state == .on)
        settings.clipboardEnabled = enabled
        retentionPopup.isEnabled = enabled
        logger.info("Ajustes: historial del portapapeles \(enabled ? "activado" : "apagado", privacy: .public)")
        onClipboardEnabledChange?(enabled)
    }

    @objc private func handleRetentionChange() {
        let selectedDays = AppSettings.sanitizedRetentionDays(retentionPopup.selectedTag())
        settings.clipboardRetentionDays = selectedDays
        logger.info("Ajustes: plazo del historial cambiado a \(selectedDays) días")
        onRetentionDaysChange?(selectedDays)
    }

    @objc private func handleClearHistoryClick() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "¿Borrar todo el historial del portapapeles?"
        alert.informativeText = "Se borran todos los textos, imágenes y archivos guardados. No se puede deshacer."

        let deleteButton = alert.addButton(withTitle: "Borrar")
        deleteButton.hasDestructiveAction = true
        alert.addButton(withTitle: "Cancelar")

        alert.beginSheetModal(for: settingsWindow) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self, response == .alertFirstButtonReturn else { return }
                self.logger.info("Ajustes: historial del portapapeles borrado por el usuario")
                self.onClearHistory?()
            }
        }
    }

    // MARK: - Construcción de ventana y diseño

    private func buildWindow() -> SettingsWindow {
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.windowWidth, height: 220),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Ajustes de Spotlight Light"
        window.isReleasedWhenClosed = false
        window.delegate = self

        let contentView = buildContentView()
        window.contentView = contentView
        contentView.layoutSubtreeIfNeeded()
        let fittingHeight = max(180, ceil(contentView.fittingSize.height))
        window.setContentSize(NSSize(width: Self.windowWidth, height: fittingHeight))

        return window
    }

    private func buildContentView() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let sectionLabel = NSTextField(labelWithString: "Portapapeles")
        sectionLabel.translatesAutoresizingMaskIntoConstraints = false
        sectionLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        sectionLabel.textColor = .labelColor

        enabledCheckbox.translatesAutoresizingMaskIntoConstraints = false
        enabledCheckbox.target = self
        enabledCheckbox.action = #selector(handleEnabledToggle)

        let captionLabel = NSTextField(
            wrappingLabelWithString: "Ábrelo con ⌘⇧V. Mientras esté activo, ⌘⇧V no llega a las demás apps. No se guarda lo que las apps de contraseñas marcan como privado."
        )
        captionLabel.translatesAutoresizingMaskIntoConstraints = false
        captionLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        captionLabel.textColor = .secondaryLabelColor
        captionLabel.preferredMaxLayoutWidth = Self.windowWidth - 40 - 18

        let retentionLabel = NSTextField(labelWithString: "Conservar durante:")
        retentionLabel.translatesAutoresizingMaskIntoConstraints = false
        retentionLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        retentionLabel.textColor = .labelColor

        retentionPopup.translatesAutoresizingMaskIntoConstraints = false
        retentionPopup.removeAllItems()
        for option in Self.retentionOptions {
            retentionPopup.addItem(withTitle: option.title)
            retentionPopup.lastItem?.tag = option.days
        }
        retentionPopup.target = self
        retentionPopup.action = #selector(handleRetentionChange)

        clearButton.translatesAutoresizingMaskIntoConstraints = false
        clearButton.bezelStyle = .rounded
        clearButton.target = self
        clearButton.action = #selector(handleClearHistoryClick)

        container.addSubview(sectionLabel)
        container.addSubview(enabledCheckbox)
        container.addSubview(captionLabel)
        container.addSubview(retentionLabel)
        container.addSubview(retentionPopup)
        container.addSubview(clearButton)

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: Self.windowWidth),

            sectionLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            sectionLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            sectionLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -20),

            enabledCheckbox.topAnchor.constraint(equalTo: sectionLabel.bottomAnchor, constant: 12),
            enabledCheckbox.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            enabledCheckbox.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -20),

            captionLabel.topAnchor.constraint(equalTo: enabledCheckbox.bottomAnchor, constant: 6),
            captionLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 38),
            captionLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),

            retentionLabel.topAnchor.constraint(equalTo: captionLabel.bottomAnchor, constant: 16),
            retentionLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),

            retentionPopup.centerYAnchor.constraint(equalTo: retentionLabel.centerYAnchor),
            retentionPopup.leadingAnchor.constraint(equalTo: retentionLabel.trailingAnchor, constant: 10),
            retentionPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 130),

            clearButton.topAnchor.constraint(equalTo: retentionLabel.bottomAnchor, constant: 18),
            clearButton.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            clearButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20),
        ])

        return container
    }

    private func syncControlsFromSettings() {
        let enabled = settings.clipboardEnabled
        enabledCheckbox.state = enabled ? .on : .off
        retentionPopup.isEnabled = enabled
        let days = settings.clipboardRetentionDays
        if !retentionPopup.selectItem(withTag: days) {
            retentionPopup.selectItem(withTag: AppSettings.defaultClipboardRetentionDays)
        }
        clearButton.isEnabled = true
    }

    private func centerOnMouseScreen(_ window: NSWindow) {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else {
            window.center()
            return
        }
        let visibleFrame = screen.visibleFrame
        let size = window.frame.size
        let originX = round(visibleFrame.midX - size.width / 2)
        let originY = round(visibleFrame.midY - size.height / 2)
        window.setFrameOrigin(NSPoint(x: originX, y: originY))
    }
}

/// Subclase de `NSWindow` que maneja Esc, ⌘W y ⌘Q para cerrar la ventana sin barra de menú (sección 15.2).
@MainActor
private final class SettingsWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, attachedSheet == nil {
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let isEscape = (event.keyCode == 53 && modifiers.isEmpty)
            let isCloseShortcut = (modifiers == .command && (chars == "w" || chars == "q"))
            if isEscape || isCloseShortcut {
                close()
                return
            }
        }
        super.sendEvent(event)
    }
}
