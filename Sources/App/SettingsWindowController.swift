import AppKit
import os
import ServiceManagement
import SharedKit
import UpdatesTool

/// Ventana normal de Ajustes de Lurch (sección 15 de docs/SPEC.md).
/// Se crea una sola vez, se centra en la pantalla del mouse, aplica cambios al instante
/// y se cierra con Esc, ⌘W o ⌘Q devolviendo el foco a la app anterior.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private static let windowWidth: CGFloat = 520
    private static let windowHeight: CGFloat = 520
    private static let verticalScreenMargin: CGFloat = 40
    private static let accessibilityPreferencesURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!
    private static let appManagementPreferencesURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles"
    )!
    private static let menuBarPreferencesURL = URL(
        string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension"
    )!
    private static let menuBarDefaultDescription = "Haz clic en el ícono de Lurch para mostrarlos u ocultarlos. Para elegir cuáles, mantén ⌘ con el mouse sobre la barra y arrastra cada ícono a un lado u otro de la línea."
    private static let menuBarMissingIconDescription = "Necesita el ícono de Lurch en la barra de menús (General)."
    private static let menuBarAutoHideOptions: [(title: String, seconds: Int)] = [
        ("A los 5 segundos", 5),
        ("A los 10 segundos", 10),
        ("A los 30 segundos", 30),
        ("Al minuto", 60),
        ("Nunca", 0),
    ]
    private static let relativeDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()
    private static let retentionOptions: [(title: String, days: Int)] = [
        ("24 horas", 1),
        ("7 días", 7),
        ("1 mes", 30),
        ("3 meses", 90),
    ]

    var onShowMenuBarIconChange: ((Bool) -> Void)?
    var onSearchEnabledChange: ((Bool) -> Void)?
    var onAppsGridEnabledChange: ((Bool) -> Void)?
    var onWindowsEnabledChange: ((Bool) -> Void)?
    var onMenuBarEnabledChange: ((Bool) -> Void)?
    var onMenuBarAutoHideChange: ((Int) -> Void)?
    var conflictingMenuBarManagerName: (() -> String?)?
    var onClipboardEnabledChange: ((Bool) -> Void)?
    var onRetentionDaysChange: ((Int) -> Void)?
    var onClearHistory: (() -> Void)?
    var onUpdatesAutoCheckChange: ((Bool) -> Void)?
    var onCheckForUpdates: (() -> Void)?
    var onInstallUpdate: (() -> Void)?
    var onRetryUpdate: (() -> Void)?

    private let settings: AppSettings
    private let logger = Logger(subsystem: logSubsystem, category: "app")

    private var isWindowLoaded = false
    private var currentUpdateState: UpdateState = .idle(lastChecked: nil)
    private var currentReleaseNotesURL: URL?
    private var scrollView: NSScrollView?
    private var documentView: NSView?
    private var contentContainerView: NSView?
    private var updatesSectionView: NSView?

    private lazy var settingsWindow: SettingsWindow = buildWindow()

    private lazy var launchAtLoginSwitch = SettingsLayout.makeSmallSwitch(
        target: self,
        action: #selector(handleLaunchAtLoginToggle)
    )
    private var launchAtLoginDescriptionLabel: NSTextField?
    private lazy var openLoginItemsButton: NSButton = {
        let button = NSButton(
            title: "Abrir Ítems de inicio…",
            target: self,
            action: #selector(handleOpenLoginItemsClick)
        )
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.isHidden = true
        return button
    }()

    private lazy var showMenuBarIconSwitch = SettingsLayout.makeSmallSwitch(
        target: self,
        action: #selector(handleShowMenuBarIconToggle)
    )

    private lazy var accessibilityGrantedView: NSStackView = {
        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        if let symbol = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
            iconView.image = symbol.withSymbolConfiguration(config)
        }
        iconView.contentTintColor = .systemGreen
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)

        let label = NSTextField(labelWithString: "Concedido")
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)

        let stack = NSStackView(views: [iconView, label])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 5
        stack.setContentHuggingPriority(.required, for: .horizontal)
        stack.setContentCompressionResistancePriority(.required, for: .horizontal)
        return stack
    }()

    private lazy var openAccessibilityButton: NSButton = {
        let button = NSButton(
            title: "Abrir Configuración…",
            target: self,
            action: #selector(handleOpenAccessibilityClick)
        )
        button.bezelStyle = .rounded
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }()

    private lazy var accessibilityControlStack: NSStackView = {
        let stack = NSStackView(views: [accessibilityGrantedView, openAccessibilityButton])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 0
        stack.detachesHiddenViews = true
        stack.setContentHuggingPriority(.required, for: .horizontal)
        stack.setContentCompressionResistancePriority(.required, for: .horizontal)
        return stack
    }()

    private lazy var searchEnabledSwitch = SettingsLayout.makeSmallSwitch(
        target: self,
        action: #selector(handleSearchEnabledToggle)
    )
    private lazy var appsGridEnabledSwitch = SettingsLayout.makeSmallSwitch(
        target: self,
        action: #selector(handleAppsGridEnabledToggle)
    )
    private lazy var windowsEnabledSwitch = SettingsLayout.makeSmallSwitch(
        target: self,
        action: #selector(handleWindowsEnabledToggle)
    )
    private lazy var menuBarEnabledSwitch = SettingsLayout.makeSmallSwitch(
        target: self,
        action: #selector(handleMenuBarEnabledToggle)
    )
    private var menuBarEnabledDescriptionLabel: NSTextField?
    private let menuBarAutoHidePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private lazy var openMenuBarSettingsButton: NSButton = {
        let button = NSButton(
            title: "Abrir Barra de menús…",
            target: self,
            action: #selector(handleOpenMenuBarSettingsClick)
        )
        button.bezelStyle = .rounded
        return button
    }()
    private lazy var clipboardEnabledSwitch = SettingsLayout.makeSmallSwitch(
        target: self,
        action: #selector(handleClipboardEnabledToggle)
    )
    private let retentionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private lazy var clearButton: NSButton = {
        let button = NSButton(
            title: "Borrar…",
            target: self,
            action: #selector(handleClearHistoryClick)
        )
        button.bezelStyle = .rounded
        return button
    }()
    private lazy var updatesAutoCheckSwitch = SettingsLayout.makeSmallSwitch(
        target: self,
        action: #selector(handleUpdatesAutoCheckToggle)
    )
    private var updateStatusDescriptionLabel: NSTextField?
    private lazy var updateActionButton: NSButton = {
        let button = NSButton(
            title: "Buscar ahora",
            target: self,
            action: #selector(handleUpdateActionClick)
        )
        button.bezelStyle = .rounded
        return button
    }()
    private lazy var releaseNotesButton: NSButton = {
        let button = NSButton(
            title: "Ver novedades…",
            target: self,
            action: #selector(handleReleaseNotesClick)
        )
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.isHidden = true
        return button
    }()
    private lazy var openAppManagementButton: NSButton = {
        let button = NSButton(
            title: "Abrir Gestión de apps…",
            target: self,
            action: #selector(handleOpenAppManagementClick)
        )
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.isHidden = true
        return button
    }()
    private lazy var updateExtraButtonsStack: NSStackView = {
        let stack = NSStackView(views: [releaseNotesButton, openAppManagementButton])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.alignment = .leading
        stack.spacing = 6
        stack.detachesHiddenViews = true
        stack.isHidden = true
        return stack
    }()

    init(settings: AppSettings) {
        self.settings = settings
        super.init()
    }

    /// Muestra y trae al frente la ventana de Ajustes centrada en la pantalla donde está el mouse.
    func show(scrollToUpdates: Bool = false) {
        let window = settingsWindow
        syncControlsFromSettings()
        updateDocumentSize()
        if !window.isVisible {
            applyWindowSize(window)
            centerOnMouseScreen(window)
        } else {
            keepWindowInVisibleFrame(window)
        }
        scrollContent(toUpdates: scrollToUpdates)
        let wasRegular = (NSApp.activationPolicy() == .regular)
        NSApp.setActivationPolicy(.regular)
        if !wasRegular {
            logger.info("Ajustes abiertos: app visible en el Dock")
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func applyUpdateState(_ state: UpdateState) {
        currentUpdateState = state
        guard isWindowLoaded else { return }
        refreshUpdateStateUI()
        updateDocumentSize()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshSystemStates()
        refreshUpdateStateUI()
        updateDocumentSize()
    }

    func windowWillClose(_ notification: Notification) {
        // Devuelve el foco a la app anterior al cerrar Ajustes (sección 15.2).
        NSApp.hide(nil)
        let wasAccessory = (NSApp.activationPolicy() == .accessory)
        NSApp.setActivationPolicy(.accessory)
        if !wasAccessory {
            logger.info("Ajustes cerrados: app fuera del Dock")
        }
    }

    @objc private func handleLaunchAtLoginToggle() {
        let desired = (launchAtLoginSwitch.state == .on)
        settings.launchAtLogin = desired
        do {
            if desired {
                try LoginItem.register()
            } else {
                try LoginItem.unregister()
            }
            let updatedStatus = LoginItem.describe(LoginItem.status)
            logger.info(
                "Ajustes: abrir al iniciar sesión \(desired ? "activado" : "apagado", privacy: .public) (estado SMAppService: \(updatedStatus, privacy: .public))"
            )
        } catch {
            let currentStatus = LoginItem.describe(LoginItem.status)
            logger.error(
                "Ajustes: error al cambiar abrir al iniciar sesión a \(desired ? "activado" : "apagado", privacy: .public) (estado SMAppService: \(currentStatus, privacy: .public)): \(error.localizedDescription, privacy: .public)"
            )
        }
        refreshLoginItemState()
        updateDocumentSize()
    }

    @objc private func handleOpenLoginItemsClick() {
        LoginItem.openSystemSettings()
    }

    @objc private func handleShowMenuBarIconToggle() {
        let visible = (showMenuBarIconSwitch.state == .on)
        settings.showMenuBarIcon = visible
        logger.info("Ajustes: ícono de la barra de menús \(visible ? "visible" : "oculto", privacy: .public)")
        onShowMenuBarIconChange?(visible)
        refreshMenuBarState()
        updateDocumentSize()
    }

    @objc private func handleOpenAccessibilityClick() {
        NSWorkspace.shared.open(Self.accessibilityPreferencesURL)
    }

    @objc private func handleSearchEnabledToggle() {
        let enabled = (searchEnabledSwitch.state == .on)
        settings.searchEnabled = enabled
        logger.info("Ajustes: búsqueda con ⌘Space \(enabled ? "activada" : "apagada", privacy: .public)")
        onSearchEnabledChange?(enabled)
    }

    @objc private func handleAppsGridEnabledToggle() {
        let enabled = (appsGridEnabledSwitch.state == .on)
        settings.appsGridEnabled = enabled
        logger.info("Ajustes: abrir Apps con fn+F4 \(enabled ? "activado" : "apagado", privacy: .public)")
        onAppsGridEnabledChange?(enabled)
    }

    @objc private func handleWindowsEnabledToggle() {
        let enabled = (windowsEnabledSwitch.state == .on)
        settings.windowsEnabled = enabled
        logger.info("Ajustes: ordenar ventanas \(enabled ? "activado" : "apagado", privacy: .public)")
        onWindowsEnabledChange?(enabled)
    }

    @objc private func handleMenuBarEnabledToggle() {
        let enabled = (menuBarEnabledSwitch.state == .on)
        settings.menuBarEnabled = enabled
        refreshMenuBarState()
        logger.info("Ajustes: ocultar íconos de la barra de menús \(enabled ? "activado" : "apagado", privacy: .public)")
        onMenuBarEnabledChange?(enabled)
    }

    @objc private func handleMenuBarAutoHideChange() {
        let selectedSeconds = AppSettings.sanitizedMenuBarAutoHideSeconds(menuBarAutoHidePopup.selectedTag())
        settings.menuBarAutoHideSeconds = selectedSeconds
        if selectedSeconds == 0 {
            logger.info("Ajustes: volver a ocultar íconos cambiado a nunca")
        } else {
            logger.info("Ajustes: volver a ocultar íconos cambiado a \(selectedSeconds) segundos")
        }
        onMenuBarAutoHideChange?(selectedSeconds)
    }

    @objc private func handleOpenMenuBarSettingsClick() {
        NSWorkspace.shared.open(Self.menuBarPreferencesURL)
    }

    @objc private func handleClipboardEnabledToggle() {
        let enabled = (clipboardEnabledSwitch.state == .on)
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

    @objc private func handleUpdatesAutoCheckToggle() {
        let enabled = (updatesAutoCheckSwitch.state == .on)
        settings.updatesAutoCheck = enabled
        logger.info("Ajustes: buscar actualizaciones automáticamente \(enabled ? "activado" : "apagado", privacy: .public)")
        onUpdatesAutoCheckChange?(enabled)
    }

    @objc private func handleUpdateActionClick() {
        switch currentUpdateState {
        case .idle, .upToDate, .justInstalled:
            onCheckForUpdates?()
        case .available:
            onInstallUpdate?()
        case .error:
            onRetryUpdate?()
        case .checking, .installing:
            break
        }
    }

    @objc private func handleReleaseNotesClick() {
        guard let url = currentReleaseNotesURL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleOpenAppManagementClick() {
        NSWorkspace.shared.open(Self.appManagementPreferencesURL)
    }

    private func buildWindow() -> SettingsWindow {
        isWindowLoaded = true
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.windowWidth, height: Self.windowHeight),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Ajustes de Lurch"
        window.isReleasedWhenClosed = false
        window.delegate = self

        let contentContainer = buildContentView()
        let documentView = FlippedDocumentView(frame: NSRect(x: 0, y: 0, width: Self.windowWidth, height: 0))
        documentView.addSubview(contentContainer)
        NSLayoutConstraint.activate([
            contentContainer.topAnchor.constraint(equalTo: documentView.topAnchor),
            contentContainer.leadingAnchor.constraint(equalTo: documentView.leadingAnchor),
        ])

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: Self.windowWidth, height: Self.windowHeight))
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = documentView

        self.contentContainerView = contentContainer
        self.documentView = documentView
        self.scrollView = scrollView

        window.contentView = scrollView
        syncControlsFromSettings()
        applyWindowSize(window)
        updateDocumentSize()
        scrollContent(toUpdates: false)

        return window
    }

    private func buildContentView() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        menuBarAutoHidePopup.translatesAutoresizingMaskIntoConstraints = false
        menuBarAutoHidePopup.removeAllItems()
        for option in Self.menuBarAutoHideOptions {
            menuBarAutoHidePopup.addItem(withTitle: option.title)
            menuBarAutoHidePopup.lastItem?.tag = option.seconds
        }
        menuBarAutoHidePopup.target = self
        menuBarAutoHidePopup.action = #selector(handleMenuBarAutoHideChange)

        retentionPopup.translatesAutoresizingMaskIntoConstraints = false
        retentionPopup.removeAllItems()
        for option in Self.retentionOptions {
            retentionPopup.addItem(withTitle: option.title)
            retentionPopup.lastItem?.tag = option.days
        }
        retentionPopup.target = self
        retentionPopup.action = #selector(handleRetentionChange)

        let loginRow = SettingsLayout.makeRow(
            title: "Abrir al iniciar sesión",
            description: "Lurch arranca solo al encender el Mac, sin abrir ninguna ventana.",
            control: launchAtLoginSwitch,
            extraLeftView: openLoginItemsButton
        )
        launchAtLoginDescriptionLabel = loginRow.descriptionLabel

        let menuBarRow = SettingsLayout.makeRow(
            title: "Mostrar en la barra de menús",
            description: "Si lo ocultas, abre Lurch otra vez para volver a estos Ajustes.",
            control: showMenuBarIconSwitch
        )

        let accessibilityRow = SettingsLayout.makeRow(
            title: "Permiso de Accesibilidad",
            description: "Lo usan Ventanas, el pegado directo del portapapeles y la guía con ⌘ de la barra de menús.",
            control: accessibilityControlStack
        )

        let generalSection = SettingsLayout.makeSection(
            title: "General",
            rows: [loginRow.container, menuBarRow.container, accessibilityRow.container]
        )

        let searchRow = SettingsLayout.makeRow(
            title: "Buscar con ⌘Space",
            description: "Abre el panel para buscar apps y archivos.",
            control: searchEnabledSwitch
        )

        let appsGridRow = SettingsLayout.makeRow(
            title: "Abrir Apps con fn+F4",
            description: "Abre la cuadrícula de apps de macOS (Apps.app).",
            control: appsGridEnabledSwitch
        )

        let searchSection = SettingsLayout.makeSection(
            title: "Búsqueda",
            rows: [searchRow.container, appsGridRow.container]
        )

        let windowsRow = SettingsLayout.makeRow(
            title: "Ordenar ventanas",
            description: "⌃⌥ + flechas para mitades y cuartos, ⌃⌥↩ para maximizar y arrastrar a los bordes de la pantalla.",
            control: windowsEnabledSwitch
        )

        let windowsSection = SettingsLayout.makeSection(
            title: "Ventanas",
            rows: [windowsRow.container]
        )

        let menuBarEnabledRow = SettingsLayout.makeRow(
            title: "Ocultar íconos de la barra de menús",
            description: Self.menuBarDefaultDescription,
            control: menuBarEnabledSwitch
        )
        menuBarEnabledDescriptionLabel = menuBarEnabledRow.descriptionLabel

        let menuBarAutoHideRow = SettingsLayout.makeRow(
            title: "Volver a ocultarlos",
            control: menuBarAutoHidePopup
        )

        let menuBarCleanRow = SettingsLayout.makeRow(
            title: "Quitar los íconos que nunca usas",
            description: "macOS puede sacarlos de la barra del todo, sin cerrar la app.",
            control: openMenuBarSettingsButton
        )

        let menuBarSection = SettingsLayout.makeSection(
            title: "Barra de menús",
            rows: [menuBarEnabledRow.container, menuBarAutoHideRow.container, menuBarCleanRow.container]
        )

        let clipboardEnabledRow = SettingsLayout.makeRow(
            title: "Guardar el historial del portapapeles",
            description: "Ábrelo con ⌘⇧V. Mientras esté activo, ⌘⇧V no llega a las demás apps. No se guarda lo que las apps de contraseñas marcan como privado.",
            control: clipboardEnabledSwitch
        )

        let retentionRow = SettingsLayout.makeRow(
            title: "Conservar durante",
            control: retentionPopup
        )

        let clearRow = SettingsLayout.makeRow(
            title: "Borrar el historial",
            control: clearButton
        )

        let clipboardSection = SettingsLayout.makeSection(
            title: "Portapapeles",
            rows: [clipboardEnabledRow.container, retentionRow.container, clearRow.container]
        )

        let autoCheckRow = SettingsLayout.makeRow(
            title: "Buscar actualizaciones automáticamente",
            description: "Revisa una vez al día si hay una versión nueva en GitHub. Nunca instala sin preguntarte.",
            control: updatesAutoCheckSwitch
        )

        let versionRow = SettingsLayout.makeRow(
            title: Self.versionRowTitle(),
            description: "Todavía no se buscaron actualizaciones.",
            control: updateActionButton,
            extraLeftView: updateExtraButtonsStack
        )
        updateStatusDescriptionLabel = versionRow.descriptionLabel

        let updatesSection = SettingsLayout.makeSection(
            title: "Actualizaciones",
            rows: [autoCheckRow.container, versionRow.container]
        )
        updatesSectionView = updatesSection

        let sectionsStack = NSStackView(views: [
            generalSection,
            searchSection,
            windowsSection,
            menuBarSection,
            clipboardSection,
            updatesSection,
        ])
        sectionsStack.translatesAutoresizingMaskIntoConstraints = false
        sectionsStack.orientation = .vertical
        sectionsStack.alignment = .leading
        sectionsStack.spacing = 18

        for section in [generalSection, searchSection, windowsSection, menuBarSection, clipboardSection, updatesSection] {
            NSLayoutConstraint.activate([
                section.widthAnchor.constraint(equalTo: sectionsStack.widthAnchor),
            ])
        }

        let footerLabel = NSTextField(labelWithString: Self.versionFooterText())
        footerLabel.translatesAutoresizingMaskIntoConstraints = false
        footerLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        footerLabel.textColor = .tertiaryLabelColor
        footerLabel.alignment = .center

        container.addSubview(sectionsStack)
        container.addSubview(footerLabel)

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: Self.windowWidth),

            sectionsStack.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            sectionsStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            sectionsStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),

            footerLabel.topAnchor.constraint(equalTo: sectionsStack.bottomAnchor, constant: 16),
            footerLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            footerLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20),
        ])

        return container
    }

    private func syncControlsFromSettings() {
        showMenuBarIconSwitch.state = settings.showMenuBarIcon ? .on : .off
        searchEnabledSwitch.state = settings.searchEnabled ? .on : .off
        appsGridEnabledSwitch.state = settings.appsGridEnabled ? .on : .off
        windowsEnabledSwitch.state = settings.windowsEnabled ? .on : .off
        menuBarEnabledSwitch.state = settings.menuBarEnabled ? .on : .off
        let autoHideSeconds = settings.menuBarAutoHideSeconds
        if !menuBarAutoHidePopup.selectItem(withTag: autoHideSeconds) {
            menuBarAutoHidePopup.selectItem(withTag: AppSettings.defaultMenuBarAutoHideSeconds)
        }

        let clipboardEnabled = settings.clipboardEnabled
        clipboardEnabledSwitch.state = clipboardEnabled ? .on : .off
        retentionPopup.isEnabled = clipboardEnabled
        let days = settings.clipboardRetentionDays
        if !retentionPopup.selectItem(withTag: days) {
            retentionPopup.selectItem(withTag: AppSettings.defaultClipboardRetentionDays)
        }
        clearButton.isEnabled = true
        updatesAutoCheckSwitch.state = settings.updatesAutoCheck ? .on : .off

        refreshSystemStates()
        refreshUpdateStateUI()
    }

    private func refreshSystemStates() {
        refreshLoginItemState()
        refreshAccessibilityState()
        refreshMenuBarState()
    }

    private func refreshLoginItemState() {
        guard LoginItem.isEligible() else {
            launchAtLoginSwitch.isEnabled = false
            launchAtLoginSwitch.state = .off
            launchAtLoginDescriptionLabel?.stringValue = "Disponible con la app instalada en Aplicaciones (./scripts/install.sh)."
            openLoginItemsButton.isHidden = true
            return
        }

        let status = LoginItem.status
        launchAtLoginSwitch.isEnabled = true
        switch status {
        case .requiresApproval:
            launchAtLoginSwitch.state = .on
            launchAtLoginDescriptionLabel?.stringValue = "Falta aprobarla en Configuración del Sistema → General → Ítems de inicio."
            openLoginItemsButton.isHidden = false
        case .enabled:
            launchAtLoginSwitch.state = .on
            launchAtLoginDescriptionLabel?.stringValue = "Lurch arranca solo al encender el Mac, sin abrir ninguna ventana."
            openLoginItemsButton.isHidden = true
        default:
            launchAtLoginSwitch.state = .off
            launchAtLoginDescriptionLabel?.stringValue = "Lurch arranca solo al encender el Mac, sin abrir ninguna ventana."
            openLoginItemsButton.isHidden = true
        }
    }

    private func refreshAccessibilityState() {
        let trusted = AccessibilityPermission.isTrusted
        accessibilityGrantedView.isHidden = !trusted
        openAccessibilityButton.isHidden = trusted
    }

    private func refreshMenuBarState() {
        let iconVisible = settings.showMenuBarIcon
        menuBarEnabledSwitch.isEnabled = iconVisible
        menuBarAutoHidePopup.isEnabled = iconVisible && settings.menuBarEnabled

        var description = iconVisible
            ? Self.menuBarDefaultDescription
            : Self.menuBarMissingIconDescription
        if let managerName = conflictingMenuBarManagerName?(), !managerName.isEmpty {
            description += "\nCierra \(managerName): dos gestores de íconos a la vez se estorban."
        }
        menuBarEnabledDescriptionLabel?.stringValue = description
    }

    private func refreshUpdateStateUI() {
        currentReleaseNotesURL = nil
        releaseNotesButton.isHidden = true
        openAppManagementButton.isHidden = true

        switch currentUpdateState {
        case .idle(let lastChecked):
            if let lastChecked {
                updateStatusDescriptionLabel?.stringValue = "Última revisión: \(Self.relativeDateFormatter.string(from: lastChecked))"
            } else {
                updateStatusDescriptionLabel?.stringValue = "Todavía no se buscaron actualizaciones."
            }
            updateActionButton.title = "Buscar ahora"
            updateActionButton.isEnabled = true
        case .checking:
            updateStatusDescriptionLabel?.stringValue = "Buscando actualizaciones…"
            updateActionButton.title = "Buscar ahora"
            updateActionButton.isEnabled = false
        case .upToDate:
            updateStatusDescriptionLabel?.stringValue = "Estás al día."
            updateActionButton.title = "Buscar ahora"
            updateActionButton.isEnabled = true
        case .available(let version, _, let notesURL):
            updateStatusDescriptionLabel?.stringValue = "Hay una versión nueva: \(version)."
            currentReleaseNotesURL = notesURL
            releaseNotesButton.isHidden = (notesURL == nil)
            updateActionButton.title = "Instalar y reiniciar"
            updateActionButton.isEnabled = true
        case .installing(let phase):
            switch phase {
            case .downloading:
                updateStatusDescriptionLabel?.stringValue = "Descargando…"
            case .verifying:
                updateStatusDescriptionLabel?.stringValue = "Verificando…"
            case .installing:
                updateStatusDescriptionLabel?.stringValue = "Instalando…"
            }
            updateActionButton.title = "Instalar y reiniciar"
            updateActionButton.isEnabled = false
        case .error(let message, let needsAppManagementPermission):
            updateStatusDescriptionLabel?.stringValue = message
            openAppManagementButton.isHidden = !needsAppManagementPermission
            updateActionButton.title = "Reintentar"
            updateActionButton.isEnabled = true
        case .justInstalled(let version):
            updateStatusDescriptionLabel?.stringValue = "Se actualizó a la versión \(version)."
            updateActionButton.title = "Buscar ahora"
            updateActionButton.isEnabled = true
        }

        updateExtraButtonsStack.isHidden = releaseNotesButton.isHidden && openAppManagementButton.isHidden
    }

    private func measureContentHeight() -> CGFloat {
        guard let contentContainerView else { return 0 }
        contentContainerView.layoutSubtreeIfNeeded()
        contentContainerView.layoutSubtreeIfNeeded()
        return ceil(contentContainerView.fittingSize.height)
    }

    private func mouseScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func screenForSizing(_ window: NSWindow) -> NSScreen? {
        if window.isVisible, let screen = window.screen {
            return screen
        }
        return mouseScreen() ?? window.screen
    }

    private func maxContentHeight(for window: NSWindow) -> CGFloat? {
        guard let screen = screenForSizing(window) else { return nil }
        let maxWindowHeight = screen.visibleFrame.height - Self.verticalScreenMargin
        let maxHeight = floor(
            window.contentRect(
                forFrameRect: NSRect(x: 0, y: 0, width: Self.windowWidth, height: maxWindowHeight)
            ).height
        )
        return max(1, maxHeight)
    }

    private func targetWindowContentHeight(for window: NSWindow) -> CGFloat {
        guard let maxHeight = maxContentHeight(for: window) else {
            return Self.windowHeight
        }
        return min(Self.windowHeight, maxHeight)
    }

    private func applyWindowSize(_ window: NSWindow) {
        let targetHeight = targetWindowContentHeight(for: window)
        let currentHeight = window.contentLayoutRect.height
        let currentWidth = window.contentLayoutRect.width
        guard abs(targetHeight - currentHeight) > 0.5 || abs(Self.windowWidth - currentWidth) > 0.5 else {
            return
        }
        window.setContentSize(NSSize(width: Self.windowWidth, height: targetHeight))
    }

    private func keepWindowInVisibleFrame(_ window: NSWindow) {
        guard let visibleFrame = screenForSizing(window)?.visibleFrame else { return }
        let targetHeight = targetWindowContentHeight(for: window)
        var frame = window.frame
        if abs(targetHeight - window.contentLayoutRect.height) > 0.5 {
            let newSize = window.frameRect(
                forContentRect: NSRect(x: 0, y: 0, width: Self.windowWidth, height: targetHeight)
            ).size
            frame.origin.y = frame.maxY - newSize.height
            frame.size = newSize
        }
        let maxOriginX = max(visibleFrame.minX, visibleFrame.maxX - frame.width)
        let maxOriginY = max(visibleFrame.minY, visibleFrame.maxY - frame.height)
        frame.origin.x = min(max(frame.origin.x, visibleFrame.minX), maxOriginX)
        frame.origin.y = min(max(frame.origin.y, visibleFrame.minY), maxOriginY)
        if frame != window.frame {
            window.setFrame(frame, display: true)
        }
    }

    private func scrollContent(toUpdates: Bool) {
        guard let scrollView, let documentView else { return }
        scrollView.layoutSubtreeIfNeeded()
        let clipView = scrollView.contentView
        if toUpdates, let updatesSectionView {
            let sectionRect = documentView.convert(updatesSectionView.bounds, from: updatesSectionView)
            let bottomEdge = min(documentView.bounds.maxY, sectionRect.maxY + 20)
            let targetRect = NSRect(
                x: 0,
                y: sectionRect.minY,
                width: documentView.bounds.width,
                height: max(0, bottomEdge - sectionRect.minY)
            )
            documentView.scrollToVisible(targetRect)
        } else {
            clipView.scroll(to: .zero)
        }
        scrollView.reflectScrolledClipView(clipView)
    }

    private func updateDocumentSize() {
        guard let documentView, let scrollView else { return }
        let contentHeight = measureContentHeight()
        guard contentHeight > 0 else { return }

        if abs(documentView.frame.height - contentHeight) > 0.5 || abs(documentView.frame.width - Self.windowWidth) > 0.5 {
            documentView.frame = NSRect(x: 0, y: 0, width: Self.windowWidth, height: contentHeight)
        }
        documentView.layoutSubtreeIfNeeded()
        scrollView.layoutSubtreeIfNeeded()

        let clipView = scrollView.contentView
        let constrainedOrigin = clipView.constrainBoundsRect(clipView.bounds).origin
        if clipView.bounds.origin != constrainedOrigin {
            clipView.scroll(to: constrainedOrigin)
        }
        scrollView.reflectScrolledClipView(clipView)
    }

    private func centerOnMouseScreen(_ window: NSWindow) {
        guard let screen = mouseScreen() else {
            window.center()
            return
        }
        let visibleFrame = screen.visibleFrame
        let size = window.frame.size
        let maxOriginX = max(visibleFrame.minX, visibleFrame.maxX - size.width)
        let maxOriginY = max(visibleFrame.minY, visibleFrame.maxY - size.height)
        let originX = min(max(round(visibleFrame.midX - size.width / 2), visibleFrame.minX), maxOriginX)
        let originY = min(max(round(visibleFrame.midY - size.height / 2), visibleFrame.minY), maxOriginY)
        window.setFrameOrigin(NSPoint(x: originX, y: originY))
    }

    private static func versionRowTitle() -> String {
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !version.isEmpty {
            return "Versión \(version)"
        }
        return "Versión"
    }

    private static func versionFooterText() -> String {
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !version.isEmpty {
            return "Lurch \(version)"
        }
        return "Lurch"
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

@MainActor
private final class FlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}
