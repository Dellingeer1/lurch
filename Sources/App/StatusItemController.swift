import AppKit
import os
import SharedKit

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let logger = Logger(subsystem: logSubsystem, category: "app")

    private let onSearch: () -> Void
    private let onClipboard: () -> Void
    private let onOpenSettings: () -> Void
    private let onOpenUpdates: () -> Void
    private let onQuit: () -> Void
    private let isSearchEnabled: () -> Bool
    private let isClipboardEnabled: () -> Bool

    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private let updateItem: NSMenuItem
    private let updateSeparator = NSMenuItem.separator()
    private let searchItem: NSMenuItem
    private let clipboardItem: NSMenuItem

    private static let defaultToolTip = "Lurch"
    private static let toggleToolTip = "Lurch: clic para mostrar u ocultar íconos, clic derecho para el menú"

    var onToggleHiddenIcons: (() -> Void)?

    var togglesHiddenIcons = false {
        didSet {
            guard togglesHiddenIcons != oldValue else { return }
            applyInteractionMode()
        }
    }

    var buttonFrameOnScreen: NSRect? {
        guard let statusItem, statusItem.isVisible, let window = statusItem.button?.window else {
            return nil
        }
        return window.frame
    }

    var availableUpdateVersion: String? {
        didSet {
            updateAvailableUpdateItem()
        }
    }

    init(
        onSearch: @escaping () -> Void,
        onClipboard: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onOpenUpdates: @escaping () -> Void,
        onQuit: @escaping () -> Void,
        isSearchEnabled: @escaping () -> Bool,
        isClipboardEnabled: @escaping () -> Bool
    ) {
        self.onSearch = onSearch
        self.onClipboard = onClipboard
        self.onOpenSettings = onOpenSettings
        self.onOpenUpdates = onOpenUpdates
        self.onQuit = onQuit
        self.isSearchEnabled = isSearchEnabled
        self.isClipboardEnabled = isClipboardEnabled

        self.updateItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        self.searchItem = NSMenuItem(title: "Buscar", action: nil, keyEquivalent: " ")
        self.clipboardItem = NSMenuItem(title: "Historial del portapapeles", action: nil, keyEquivalent: "v")
        super.init()

        configureMenu()
    }

    var isVisible: Bool {
        get { statusItem?.isVisible ?? false }
        set {
            if newValue {
                let item = ensureStatusItem()
                item.isVisible = true
            } else {
                statusItem?.isVisible = false
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateItem.isEnabled = true
        searchItem.isEnabled = isSearchEnabled()
        clipboardItem.isEnabled = isClipboardEnabled()
    }

    func menuDidClose(_ menu: NSMenu) {
        if togglesHiddenIcons {
            statusItem?.menu = nil
        }
    }

    private func ensureStatusItem() -> NSStatusItem {
        if let statusItem {
            return statusItem
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = loadMenuBarImage()
            button.toolTip = Self.defaultToolTip
            button.setAccessibilityLabel("Lurch")
        }
        statusItem = item
        applyInteractionMode()
        return item
    }

    private func applyInteractionMode() {
        guard let statusItem else { return }
        if togglesHiddenIcons {
            statusItem.menu = nil
            if let button = statusItem.button {
                button.target = self
                button.action = #selector(handleStatusButtonClick)
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                button.toolTip = Self.toggleToolTip
            }
        } else {
            if let button = statusItem.button {
                button.target = nil
                button.action = nil
                button.toolTip = Self.defaultToolTip
            }
            statusItem.menu = menu
        }
    }

    private func configureMenu() {
        menu.autoenablesItems = false
        menu.delegate = self

        updateItem.target = self
        updateItem.action = #selector(handleOpenUpdates)

        searchItem.keyEquivalentModifierMask = [.command]
        searchItem.target = self
        searchItem.action = #selector(handleSearch)

        clipboardItem.keyEquivalentModifierMask = [.command, .shift]
        clipboardItem.target = self
        clipboardItem.action = #selector(handleClipboard)

        let settingsItem = NSMenuItem(title: "Ajustes…", action: #selector(handleOpenSettings), keyEquivalent: ",")
        settingsItem.keyEquivalentModifierMask = [.command]
        settingsItem.target = self

        let quitItem = NSMenuItem(title: "Salir de Lurch", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self

        menu.addItem(searchItem)
        menu.addItem(clipboardItem)
        menu.addItem(.separator())
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)
        updateAvailableUpdateItem()
    }

    private func updateAvailableUpdateItem() {
        if let version = availableUpdateVersion, !version.isEmpty {
            updateItem.title = "Actualizar a la versión \(version)…"
            if updateItem.menu == nil {
                menu.insertItem(updateSeparator, at: 0)
                menu.insertItem(updateItem, at: 0)
            }
        } else {
            if updateItem.menu != nil {
                menu.removeItem(updateItem)
            }
            if updateSeparator.menu != nil {
                menu.removeItem(updateSeparator)
            }
        }
    }

    private func loadMenuBarImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg"),
           let image = NSImage(contentsOf: url) {
            image.size = NSSize(width: 18, height: 18)
            image.isTemplate = true
            image.accessibilityDescription = "Lurch"
            return image
        }
        logger.info("No se encontró MenuBarIcon.svg en el bundle; usando símbolo magnifyingglass")
        let fallback = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Lurch")
        fallback?.isTemplate = true
        return fallback
    }

    @objc private func handleStatusButtonClick() {
        guard let statusItem, let button = statusItem.button else { return }
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            statusItem.menu = menu
            button.performClick(nil)
            return
        }
        onToggleHiddenIcons?()
    }

    @objc private func handleSearch() {
        onSearch()
    }

    @objc private func handleClipboard() {
        onClipboard()
    }

    @objc private func handleOpenSettings() {
        onOpenSettings()
    }

    @objc private func handleOpenUpdates() {
        onOpenUpdates()
    }

    @objc private func handleQuit() {
        onQuit()
    }
}
