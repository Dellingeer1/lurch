import AppKit
import ClipboardCore
import QuartzCore
import SharedKit

/// Vista principal del panel del historial del portapapeles: barra de filtro, lista izquierda (320 pt),
/// vista previa derecha (479 pt), estados vacíos y manejo único de teclado (sección 7 de docs/CLIPBOARD.md).
@MainActor
final class ClipboardViewController: NSViewController, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onQueryChange: ((String) -> Void)?
    var onPaste: ((ClipEntry) -> Void)?
    var onCopyOnly: ((ClipEntry) -> Void)?
    var onDelete: ((ClipEntry, Int) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onEscape: (() -> Void)?
    /// Borrar todo el historial, ya confirmado con el segundo clic o ⌘⇧⌫ (sección 7.3).
    var onClearAll: (() -> Void)?

    private let store: ClipStore
    private let thumbnailCache = ClipThumbnailCache()

    private let rootView = TransparentRootView()
    private let containerView = RoundedPanelSurfaceView()
    private let topBarView = NSView()
    private let clipboardIconView = NSImageView()
    private let searchField = NSTextField()
    private let clearButton = NSButton()
    private var isConfirmingClear = false
    private var clearConfirmationGeneration = 0
    private let topSeparatorView = NSView()

    // Área principal dividida (lista izquierda + divisor vertical + vista previa derecha)
    private let splitContainerView = NSView()
    private let listScrollView = NSScrollView()
    private let tableView = NSTableView()
    private let selectionPillView = SelectionPillView()
    private let verticalDividerView = NSView()
    private let previewView = ClipPreviewView()

    // Estado vacío (sin historial o sin coincidencias de filtro)
    private let emptyStateView = NSView()
    private let emptyTitleLabel = NSTextField(labelWithString: "")
    private let emptySubtitleLabel = NSTextField(labelWithString: "")

    private var filteredEntries: [ClipEntry] = []
    private var selectedIndex: Int?
    private var currentQuery = ""
    private var presentationDate = Date()

    init(store: ClipStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }

    override func loadView() {
        let initialFrame = NSRect(
            x: 0,
            y: 0,
            width: ClipboardTheme.panelWidth,
            height: ClipboardTheme.panelHeight
        )

        rootView.frame = initialFrame
        rootView.autoresizingMask = [.width, .height]

        containerView.frame = initialFrame
        containerView.autoresizingMask = [.width, .height]

        configureTopBar()
        configureTopSeparator()
        configureSplitContent()
        configureEmptyState()

        containerView.addSubview(topBarView)
        containerView.addSubview(topSeparatorView)
        containerView.addSubview(splitContainerView)
        containerView.addSubview(emptyStateView)

        NSLayoutConstraint.activate([
            topBarView.topAnchor.constraint(equalTo: containerView.topAnchor),
            topBarView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            topBarView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            topBarView.heightAnchor.constraint(equalToConstant: ClipboardTheme.searchBarHeight),

            topSeparatorView.topAnchor.constraint(equalTo: topBarView.bottomAnchor),
            topSeparatorView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            topSeparatorView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            topSeparatorView.heightAnchor.constraint(equalToConstant: ClipboardTheme.separatorHeight),

            splitContainerView.topAnchor.constraint(equalTo: topSeparatorView.bottomAnchor),
            splitContainerView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            splitContainerView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            splitContainerView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),

            emptyStateView.topAnchor.constraint(equalTo: topSeparatorView.bottomAnchor),
            emptyStateView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            emptyStateView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            emptyStateView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
        ])

        rootView.addSubview(containerView)
        view = rootView
    }

    /// Prepara el panel al abrirse: campo vacío, lista arriba y primer elemento seleccionado (sección 7.2).
    func resetForPresentation(entries: [ClipEntry], now: Date) {
        _ = view // Asegura que las subvistas estén cargadas antes del primer mostrado.
        currentQuery = ""
        searchField.stringValue = ""
        updateEntries(entries, totalHistoryCount: entries.count, preferredSelectionIndex: 0, now: now)
        if !entries.isEmpty {
            tableView.scrollRowToVisible(0)
        }
    }

    /// Actualiza la lista visible tras filtrar, borrar o recibir una copia mientras el panel está abierto.
    func updateEntries(
        _ entries: [ClipEntry],
        totalHistoryCount: Int,
        preferredSelectionIndex: Int?,
        now: Date
    ) {
        presentationDate = now
        filteredEntries = entries
        clearButton.isHidden = (totalHistoryCount == 0)
        if totalHistoryCount == 0 {
            resetClearConfirmation()
        }

        if entries.isEmpty {
            selectedIndex = nil
            tableView.reloadData()
            selectionPillView.isHidden = true
            previewView.clear()
            splitContainerView.isHidden = true
            emptyStateView.isHidden = false

            if totalHistoryCount == 0 {
                emptyTitleLabel.stringValue = "Todavía no hay nada en el historial"
                emptySubtitleLabel.stringValue = "Lo que copies con ⌘C aparecerá aquí."
                emptySubtitleLabel.isHidden = false
            } else {
                emptyTitleLabel.stringValue = "Sin resultados para «\(currentQuery)»"
                emptySubtitleLabel.stringValue = ""
                emptySubtitleLabel.isHidden = true
            }
            return
        }

        emptyStateView.isHidden = true
        splitContainerView.isHidden = false

        let targetIndex: Int
        if let preferredSelectionIndex {
            targetIndex = max(0, min(entries.count - 1, preferredSelectionIndex))
        } else {
            targetIndex = 0
        }
        selectedIndex = targetIndex

        tableView.reloadData()
        ensureSelectionPillAttached()
        updateSelectionPill(animated: false)
        tableView.scrollRowToVisible(targetIndex)
        updatePreviewForSelection()
    }

    /// Da el foco de teclado al campo de filtro.
    func focusSearchField() {
        view.window?.makeFirstResponder(searchField)
        if let editor = searchField.currentEditor() {
            let length = (searchField.stringValue as NSString).length
            editor.selectedRange = NSRange(location: length, length: 0)
        }
    }

    /// Libera la imagen de vista previa y limpia el filtro al ocultar el panel (secciones 7.2 y 9).
    func clearTransientState() {
        resetClearConfirmation()
        currentQuery = ""
        searchField.stringValue = ""
        previewView.clear()
    }

    /// Suelta también las filas visibles y la caché de miniaturas al apagar o vaciar el historial.
    func releaseMemory() {
        clearTransientState()
        filteredEntries = []
        selectedIndex = nil
        thumbnailCache.clearAll()
        if isViewLoaded {
            tableView.reloadData()
            selectionPillView.isHidden = true
        }
    }

    func removeCachedThumbnail(forFileName fileName: String) {
        thumbnailCache.removeThumbnail(forFileName: fileName)
    }

    var activeQuery: String { currentQuery }

    /// Punto único de manejo de teclado del panel del portapapeles (sección 7.2).
    func handleKeyDown(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        // Esc, ⌘Q o ⌘⇧V → ocultar
        if (event.keyCode == 53 && modifiers.isEmpty)
            || (modifiers == .command && chars == "q")
            || (modifiers == [.command, .shift] && chars == "v") {
            onEscape?()
            return true
        }

        // ⌘, → abrir Ajustes
        if modifiers == .command, chars == "," {
            onOpenSettings?()
            return true
        }

        // Tab no saca el foco del campo
        if event.keyCode == 48, modifiers.isEmpty {
            return true
        }

        // ↑ o ⌃P → selección anterior
        if (event.keyCode == 126 && modifiers.isEmpty) || (modifiers == .control && chars == "p") {
            moveSelection(by: -1)
            return true
        }

        // ↓ o ⌃N → selección siguiente
        if (event.keyCode == 125 && modifiers.isEmpty) || (modifiers == .control && chars == "n") {
            moveSelection(by: 1)
            return true
        }

        // ↩ → pegar; ⌘↩ → solo copiar
        if event.keyCode == 36 || event.keyCode == 76 {
            if modifiers == .command {
                if let entry = selectedEntry() {
                    onCopyOnly?(entry)
                }
                return true
            }
            if modifiers.isEmpty {
                if let entry = selectedEntry() {
                    onPaste?(entry)
                }
                return true
            }
        }

        // ⌘⇧⌫ → igual que el botón "Borrar historial": pide confirmar y la segunda vez borra todo (sección 7.3)
        if modifiers == [.command, .shift], event.keyCode == 51 || event.keyCode == 117 {
            if !clearButton.isHidden {
                handleClearButton()
            }
            return true
        }

        // ⌘⌫ → borrar el seleccionado sin confirmación
        if modifiers == .command, event.keyCode == 51 || event.keyCode == 117 {
            if let index = selectedIndex, let entry = selectedEntry() {
                onDelete?(entry, index)
            }
            return true
        }

        // ⌘1…⌘9 → pegar el elemento N de la lista visible
        if modifiers == .command, chars.count == 1, let digit = Int(chars), (1...9).contains(digit) {
            let targetIndex = digit - 1
            if targetIndex < filteredEntries.count {
                onPaste?(filteredEntries[targetIndex])
            }
            return true
        }

        // Atajos estándar de edición en el campo (app LSUIElement sin menú Edición)
        if modifiers == .command, let editor = searchField.currentEditor() {
            switch chars {
            case "a":
                editor.selectAll(nil)
                return true
            case "c":
                editor.copy(nil)
                return true
            case "v":
                editor.paste(nil)
                return true
            case "x":
                editor.cut(nil)
                return true
            case "z":
                editor.undoManager?.undo()
                return true
            default:
                break
            }
        }

        return false
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        resetClearConfirmation()
        currentQuery = searchField.stringValue
        onQueryChange?(currentQuery)
    }

    // MARK: - NSTableViewDataSource / NSTableViewDelegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        filteredEntries.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < filteredEntries.count else { return nil }
        let rowView = (tableView.makeView(withIdentifier: ClipRowView.reuseIdentifier, owner: nil) as? ClipRowView)
            ?? {
                let view = ClipRowView()
                view.identifier = ClipRowView.reuseIdentifier
                return view
            }()

        let entry = filteredEntries[row]
        let icon = thumbnailCache.rowIcon(for: entry, store: store)
        rowView.configure(
            entry: entry,
            index: row,
            now: presentationDate,
            calendar: .current,
            timeZone: .current,
            icon: icon
        )
        return rowView
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        ClipboardTheme.rowHeight
    }

    // MARK: - Selección y mouse

    @objc private func handleTableSingleClick() {
        let clickedRow = tableView.clickedRow
        guard clickedRow >= 0, clickedRow < filteredEntries.count else { return }
        setSelectedIndex(clickedRow, animated: true)
        focusSearchField()
    }

    @objc private func handleTableDoubleClick() {
        let clickedRow = tableView.clickedRow
        guard clickedRow >= 0, clickedRow < filteredEntries.count else { return }
        setSelectedIndex(clickedRow, animated: false)
        onPaste?(filteredEntries[clickedRow])
    }

    private func moveSelection(by delta: Int) {
        guard !filteredEntries.isEmpty else { return }
        let current = selectedIndex ?? 0
        let next = max(0, min(filteredEntries.count - 1, current + delta))
        setSelectedIndex(next, animated: true)
        tableView.scrollRowToVisible(next)
    }

    private func setSelectedIndex(_ newIndex: Int, animated: Bool) {
        guard selectedIndex != newIndex else { return }
        selectedIndex = newIndex
        updateSelectionPill(animated: animated)
        updatePreviewForSelection()
    }

    private func selectedEntry() -> ClipEntry? {
        guard let selectedIndex, selectedIndex >= 0, selectedIndex < filteredEntries.count else {
            return nil
        }
        return filteredEntries[selectedIndex]
    }

    private func ensureSelectionPillAttached() {
        if selectionPillView.superview !== tableView {
            tableView.addSubview(selectionPillView, positioned: .below, relativeTo: nil)
        }
    }

    private func updateSelectionPill(animated: Bool) {
        guard let selectedIndex, selectedIndex >= 0, selectedIndex < filteredEntries.count else {
            selectionPillView.isHidden = true
            return
        }

        let rowRect = tableView.rect(ofRow: selectedIndex)
        let tableWidth = tableView.bounds.width > 0 ? tableView.bounds.width : ClipboardTheme.listWidth
        let targetFrame = NSRect(
            x: ClipboardTheme.selectionHorizontalInset,
            y: rowRect.origin.y,
            width: max(0, tableWidth - ClipboardTheme.selectionHorizontalInset * 2),
            height: rowRect.height
        )

        if selectionPillView.isHidden || !animated || !ClipboardTheme.animationsEnabled {
            selectionPillView.frame = targetFrame
            selectionPillView.isHidden = false
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = ClipboardTheme.selectionAnimationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.selectionPillView.animator().frame = targetFrame
        }
    }

    private func updatePreviewForSelection() {
        previewView.display(
            entry: selectedEntry(),
            store: store,
            now: presentationDate,
            calendar: .current,
            timeZone: .current
        )
    }

    // MARK: - Configuración de subvistas

    private func configureTopBar() {
        topBarView.translatesAutoresizingMaskIntoConstraints = false

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: ClipboardTheme.searchIconSize, weight: .regular)
        clipboardIconView.translatesAutoresizingMaskIntoConstraints = false
        clipboardIconView.image = NSImage(
            systemSymbolName: "doc.on.clipboard",
            accessibilityDescription: "Portapapeles"
        )?.withSymbolConfiguration(symbolConfig)
        clipboardIconView.contentTintColor = ClipboardTheme.searchIconColor
        clipboardIconView.imageScaling = .scaleNone

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.isBordered = false
        searchField.isBezeled = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = ClipboardTheme.searchFont
        searchField.textColor = ClipboardTheme.searchTextColor
        searchField.placeholderAttributedString = NSAttributedString(
            string: ClipboardTheme.placeholderText,
            attributes: [
                .font: ClipboardTheme.searchFont,
                .foregroundColor: ClipboardTheme.placeholderColor,
            ]
        )
        searchField.usesSingleLineMode = true
        searchField.lineBreakMode = .byClipping
        if let cell = searchField.cell as? NSTextFieldCell {
            cell.isScrollable = true
            cell.wraps = false
        }
        searchField.delegate = self

        clearButton.translatesAutoresizingMaskIntoConstraints = false
        clearButton.isBordered = false
        clearButton.setButtonType(.momentaryChange)
        clearButton.imagePosition = .imageLeading
        clearButton.imageHugsTitle = true
        clearButton.refusesFirstResponder = true
        clearButton.target = self
        clearButton.action = #selector(handleClearButton)
        clearButton.setContentHuggingPriority(.required, for: .horizontal)
        clearButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        applyClearButtonStyle()

        topBarView.addSubview(clipboardIconView)
        topBarView.addSubview(searchField)
        topBarView.addSubview(clearButton)

        NSLayoutConstraint.activate([
            clipboardIconView.leadingAnchor.constraint(
                equalTo: topBarView.leadingAnchor,
                constant: ClipboardTheme.searchIconLeading
            ),
            clipboardIconView.centerYAnchor.constraint(equalTo: topBarView.centerYAnchor),

            searchField.leadingAnchor.constraint(
                equalTo: topBarView.leadingAnchor,
                constant: ClipboardTheme.searchTextLeading
            ),
            searchField.trailingAnchor.constraint(
                equalTo: clearButton.leadingAnchor,
                constant: -ClipboardTheme.clearButtonSpacing
            ),
            searchField.centerYAnchor.constraint(equalTo: topBarView.centerYAnchor),

            clearButton.trailingAnchor.constraint(
                equalTo: topBarView.trailingAnchor,
                constant: -ClipboardTheme.clearButtonTrailing
            ),
            clearButton.centerYAnchor.constraint(equalTo: topBarView.centerYAnchor),
        ])
    }

    // MARK: - Botón "Borrar historial" (sección 7.3)

    /// Primer clic: pide confirmar durante 4 s. Segundo clic dentro de ese plazo: borra todo.
    @objc private func handleClearButton() {
        if isConfirmingClear {
            resetClearConfirmation()
            onClearAll?()
            return
        }

        isConfirmingClear = true
        clearConfirmationGeneration += 1
        let generation = clearConfirmationGeneration
        applyClearButtonStyle()

        // Tarea de una sola vez en el hilo principal: si no llega el segundo clic, vuelve al estado normal.
        DispatchQueue.main.asyncAfter(deadline: .now() + ClipboardTheme.clearConfirmationSeconds) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.clearConfirmationGeneration == generation else { return }
                self.resetClearConfirmation()
            }
        }
    }

    /// Vuelve el botón a "Borrar historial" sin borrar nada (al vencer el plazo, escribir u ocultar el panel).
    private func resetClearConfirmation() {
        clearConfirmationGeneration += 1
        guard isConfirmingClear else { return }
        isConfirmingClear = false
        applyClearButtonStyle()
    }

    private func applyClearButtonStyle() {
        let title = isConfirmingClear ? ClipboardTheme.clearButtonConfirmTitle : ClipboardTheme.clearButtonTitle
        let color = isConfirmingClear ? ClipboardTheme.clearButtonConfirmColor : ClipboardTheme.clearButtonColor
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: ClipboardTheme.clearButtonSymbolSize, weight: .regular)
        clearButton.image = NSImage(
            systemSymbolName: "trash",
            accessibilityDescription: title
        )?.withSymbolConfiguration(symbolConfig)
        clearButton.contentTintColor = color
        clearButton.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: ClipboardTheme.clearButtonFont,
                .foregroundColor: color,
            ]
        )
    }

    private func configureTopSeparator() {
        topSeparatorView.translatesAutoresizingMaskIntoConstraints = false
        topSeparatorView.wantsLayer = true
        topSeparatorView.layer?.backgroundColor = ClipboardTheme.separatorColor.cgColor
    }

    private func configureSplitContent() {
        splitContainerView.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ClipColumn"))
        column.resizingMask = .autoresizingMask

        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = ClipboardTheme.rowHeight
        tableView.intercellSpacing = .zero
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .none
        tableView.style = .plain
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.focusRingType = .none
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(handleTableSingleClick)
        tableView.doubleAction = #selector(handleTableDoubleClick)

        selectionPillView.isHidden = true
        tableView.addSubview(selectionPillView, positioned: .below, relativeTo: nil)

        listScrollView.translatesAutoresizingMaskIntoConstraints = false
        listScrollView.documentView = tableView
        listScrollView.drawsBackground = false
        listScrollView.backgroundColor = .clear
        listScrollView.contentView.drawsBackground = false
        listScrollView.borderType = .noBorder
        listScrollView.hasVerticalScroller = true
        listScrollView.hasHorizontalScroller = false
        listScrollView.horizontalScrollElasticity = .none
        listScrollView.autohidesScrollers = true
        listScrollView.scrollerStyle = .overlay

        verticalDividerView.translatesAutoresizingMaskIntoConstraints = false
        verticalDividerView.wantsLayer = true
        verticalDividerView.layer?.backgroundColor = ClipboardTheme.separatorColor.cgColor

        previewView.translatesAutoresizingMaskIntoConstraints = false

        splitContainerView.addSubview(listScrollView)
        splitContainerView.addSubview(verticalDividerView)
        splitContainerView.addSubview(previewView)

        NSLayoutConstraint.activate([
            listScrollView.topAnchor.constraint(
                equalTo: splitContainerView.topAnchor,
                constant: ClipboardTheme.listTopSpacing
            ),
            listScrollView.leadingAnchor.constraint(equalTo: splitContainerView.leadingAnchor),
            listScrollView.widthAnchor.constraint(equalToConstant: ClipboardTheme.listWidth),
            listScrollView.bottomAnchor.constraint(
                equalTo: splitContainerView.bottomAnchor,
                constant: -ClipboardTheme.listBottomMargin
            ),

            verticalDividerView.topAnchor.constraint(equalTo: splitContainerView.topAnchor),
            verticalDividerView.leadingAnchor.constraint(equalTo: listScrollView.trailingAnchor),
            verticalDividerView.widthAnchor.constraint(equalToConstant: ClipboardTheme.dividerWidth),
            verticalDividerView.bottomAnchor.constraint(equalTo: splitContainerView.bottomAnchor),

            previewView.topAnchor.constraint(equalTo: splitContainerView.topAnchor),
            previewView.leadingAnchor.constraint(equalTo: verticalDividerView.trailingAnchor),
            previewView.trailingAnchor.constraint(equalTo: splitContainerView.trailingAnchor),
            previewView.bottomAnchor.constraint(equalTo: splitContainerView.bottomAnchor),
        ])
    }

    private func configureEmptyState() {
        emptyStateView.translatesAutoresizingMaskIntoConstraints = false
        emptyStateView.isHidden = true

        emptyTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyTitleLabel.font = ClipboardTheme.emptyTitleFont
        emptyTitleLabel.textColor = ClipboardTheme.emptyTitleColor
        emptyTitleLabel.alignment = .center

        emptySubtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        emptySubtitleLabel.font = ClipboardTheme.emptySubtitleFont
        emptySubtitleLabel.textColor = ClipboardTheme.emptySubtitleColor
        emptySubtitleLabel.alignment = .center

        let stack = NSStackView(views: [emptyTitleLabel, emptySubtitleLabel])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6

        emptyStateView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: emptyStateView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: emptyStateView.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: emptyStateView.leadingAnchor, constant: 40),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: emptyStateView.trailingAnchor, constant: -40),
        ])
    }
}
