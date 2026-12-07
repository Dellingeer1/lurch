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

    private func ensureStatusItem() -> NSStatusItem {
        if let statusItem {
            return statusItem
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = menu
        if let button = item.button {
            button.image = loadMenuBarImage()
            button.toolTip = "Lurch"
            button.setAccessibilityLabel("Lurch")
        }
        statusItem = item
        return item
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
