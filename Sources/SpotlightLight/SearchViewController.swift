import AppKit
import SpotlightLightCore

/// Vista principal del panel con tema claro fijo, barra de búsqueda, lista de resultados y manejo único de teclado.
@MainActor
final class SearchViewController: NSViewController, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onQueryChange: ((String) -> Void)?
    var onHeightChange: ((CGFloat) -> Void)?
    var onEscape: (() -> Void)?
    var onQuit: (() -> Void)?
    var onOpen: ((SearchCandidate) -> Void)?
    var onRevealInFinder: ((SearchCandidate) -> Void)?
    var onCopyPath: ((SearchCandidate) -> Void)?

    let searchField = NSTextField()

    private let rootView = NSView()
    private let topBarView = NSView()
    private let searchBoxView = NSView()
    private let iconContainerView = NSView()
    private let iconView = NSImageView()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private var resultsHeightConstraint: NSLayoutConstraint?

    private let homeDirectory = NSHomeDirectory()
    private var results: [RankedResult] = []
    private var selectedIndex: Int?

    override func loadView() {
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = Theme.panelBackgroundColor.cgColor
        rootView.layer?.cornerRadius = Theme.panelCornerRadius
        rootView.layer?.cornerCurve = .continuous
        rootView.layer?.masksToBounds = true
        rootView.frame = NSRect(
            x: 0,
            y: 0,
            width: Theme.panelWidth,
            height: Theme.panelHeight(forResultCount: 0)
        )

        configureTopBar()
        configureResultsList()

        rootView.addSubview(topBarView)
        rootView.addSubview(scrollView)

        let heightConstraint = scrollView.heightAnchor.constraint(equalToConstant: 0)
        self.resultsHeightConstraint = heightConstraint

        NSLayoutConstraint.activate([
            topBarView.topAnchor.constraint(equalTo: rootView.topAnchor, constant: Theme.panelPadding),
            topBarView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor, constant: Theme.panelPadding),
            topBarView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor, constant: -Theme.panelPadding),
            topBarView.heightAnchor.constraint(equalToConstant: Theme.searchBoxHeight),

            scrollView.topAnchor.constraint(equalTo: topBarView.bottomAnchor, constant: Theme.resultsTopSpacing),
            scrollView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor, constant: Theme.panelPadding),
            scrollView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor, constant: -Theme.panelPadding),
            heightConstraint,
        ])

        view = rootView
    }

    /// Limpia campo y lista antes de mostrar el panel (opcionalmente precarga `initialQuery`).
    func resetForPresentation(initialQuery: String = "") {
        searchField.stringValue = initialQuery
        results = []
        selectedIndex = nil
        tableView.reloadData()
        scrollView.isHidden = true
        resultsHeightConstraint?.constant = 0
    }

    /// Da el foco de teclado al campo de búsqueda y deja el cursor al final.
    func focusSearchField() {
        view.window?.makeFirstResponder(searchField)
        if let editor = searchField.currentEditor() {
            let length = (searchField.stringValue as NSString).length
            editor.selectedRange = NSRange(location: length, length: 0)
        }
    }

    /// Actualiza los resultados visibles conservando la selección cuando `preserveSelection` es true.
    func updateResults(_ newResults: [RankedResult], preserveSelection: Bool) {
        let previousSelectedPath: String? = if let selectedIndex, selectedIndex < results.count {
            results[selectedIndex].candidate.path
        } else {
            nil
        }

        results = newResults

        if newResults.isEmpty {
            selectedIndex = nil
        } else if preserveSelection,
                  let previousSelectedPath,
                  let matchingIndex = newResults.firstIndex(where: { $0.candidate.path == previousSelectedPath }) {
            selectedIndex = matchingIndex
        } else {
            selectedIndex = 0
        }

        tableView.reloadData()

        let listHeight = Theme.resultsListHeight(forResultCount: newResults.count)
        scrollView.isHidden = newResults.isEmpty
        resultsHeightConstraint?.constant = listHeight

        if let selectedIndex {
            tableView.scrollRowToVisible(selectedIndex)
        }

        onHeightChange?(Theme.panelHeight(forResultCount: newResults.count))
    }

    /// Punto único de manejo de teclado para toda la ventana (sección 7).
    func handleKeyDown(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        // Esc → ocultar
        if event.keyCode == 53, modifiers.isEmpty {
            onEscape?()
            return true
        }

        // ⌘Q → cerrar la app
        if modifiers == .command, chars == "q" {
            onQuit?()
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

        // ↩ / ⌘↩ → abrir o mostrar en Finder
        if event.keyCode == 36 || event.keyCode == 76 {
            if modifiers == .command {
                if let candidate = selectedCandidate() {
                    onRevealInFinder?(candidate)
                }
                return true
            }
            if modifiers.isEmpty {
                if let candidate = selectedCandidate() {
                    onOpen?(candidate)
                }
                return true
            }
        }

        // ⌘C → si hay texto seleccionado copia el texto; si no, copia la ruta del resultado seleccionado
        if modifiers == .command, chars == "c" {
            if let editor = searchField.currentEditor(), editor.selectedRange.length > 0 {
                editor.copy(nil)
                return true
            }
            if let candidate = selectedCandidate() {
                onCopyPath?(candidate)
                return true
            }
            return true
        }

        // Atajos estándar de edición en el campo (al ser app LSUIElement sin menú Edición)
        if modifiers == .command, let editor = searchField.currentEditor() {
            switch chars {
            case "a":
                editor.selectAll(nil)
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

        // ⌘1…⌘9 → abrir el resultado N
        if modifiers == .command, chars.count == 1, let digit = Int(chars), (1...9).contains(digit) {
            let targetIndex = digit - 1
            if targetIndex < results.count {
                onOpen?(results[targetIndex].candidate)
            }
            return true
        }

        return false
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        onQueryChange?(searchField.stringValue)
    }

    // MARK: - NSTableViewDataSource / NSTableViewDelegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        results.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < results.count else { return nil }
        let rowView = (tableView.makeView(withIdentifier: ResultRowView.reuseIdentifier, owner: nil) as? ResultRowView)
            ?? {
                let view = ResultRowView()
                view.identifier = ResultRowView.reuseIdentifier
                return view
            }()

        rowView.configure(
            candidate: results[row].candidate,
            index: row,
            isSelected: row == selectedIndex,
            homeDirectory: homeDirectory
        )
        return rowView
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        Theme.rowHeight
    }

    // MARK: - Acciones de mouse y selección

    @objc private func handleTableSingleClick() {
        let clickedRow = tableView.clickedRow
        guard clickedRow >= 0, clickedRow < results.count else { return }
        setSelectedIndex(clickedRow)
        focusSearchField()
    }

    @objc private func handleTableDoubleClick() {
        let clickedRow = tableView.clickedRow
        guard clickedRow >= 0, clickedRow < results.count else { return }
        setSelectedIndex(clickedRow)
        onOpen?(results[clickedRow].candidate)
    }

    private func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        let current = selectedIndex ?? 0
        let next = max(0, min(results.count - 1, current + delta))
        setSelectedIndex(next)
        tableView.scrollRowToVisible(next)
    }

    private func setSelectedIndex(_ newIndex: Int) {
        let previous = selectedIndex
        guard previous != newIndex else { return }
        selectedIndex = newIndex

        if let previous, previous < results.count,
           let oldRow = tableView.view(atColumn: 0, row: previous, makeIfNecessary: false) as? ResultRowView {
            oldRow.updateSelection(isSelected: false, index: previous)
        }
        if newIndex < results.count,
           let newRow = tableView.view(atColumn: 0, row: newIndex, makeIfNecessary: false) as? ResultRowView {
            newRow.updateSelection(isSelected: true, index: newIndex)
        }
    }

    private func selectedCandidate() -> SearchCandidate? {
        guard let selectedIndex, selectedIndex < results.count else { return nil }
        return results[selectedIndex].candidate
    }

    // MARK: - Configuración de subvistas

    private func configureTopBar() {
        topBarView.translatesAutoresizingMaskIntoConstraints = false

        searchBoxView.translatesAutoresizingMaskIntoConstraints = false
        searchBoxView.wantsLayer = true
        searchBoxView.layer?.backgroundColor = Theme.searchBoxBackgroundColor.cgColor
        searchBoxView.layer?.cornerRadius = Theme.searchBoxCornerRadius
        searchBoxView.layer?.masksToBounds = true

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.isBordered = false
        searchField.isBezeled = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = Theme.searchFont
        searchField.textColor = Theme.searchTextColor
        searchField.placeholderAttributedString = NSAttributedString(
            string: Theme.placeholderText,
            attributes: [
                .font: Theme.searchFont,
                .foregroundColor: Theme.placeholderColor,
            ]
        )
        searchField.usesSingleLineMode = true
        searchField.lineBreakMode = .byClipping
        if let cell = searchField.cell as? NSTextFieldCell {
            cell.isScrollable = true
            cell.wraps = false
        }
        searchField.delegate = self

        searchBoxView.addSubview(searchField)

        iconContainerView.translatesAutoresizingMaskIntoConstraints = false
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: Theme.searchIconSize, weight: .regular)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Buscar")?
            .withSymbolConfiguration(symbolConfig)
        iconView.contentTintColor = Theme.searchIconColor
        iconView.imageScaling = .scaleNone

        iconContainerView.addSubview(iconView)

        topBarView.addSubview(searchBoxView)
        topBarView.addSubview(iconContainerView)

        NSLayoutConstraint.activate([
            searchBoxView.topAnchor.constraint(equalTo: topBarView.topAnchor),
            searchBoxView.bottomAnchor.constraint(equalTo: topBarView.bottomAnchor),
            searchBoxView.leadingAnchor.constraint(equalTo: topBarView.leadingAnchor),
            searchBoxView.trailingAnchor.constraint(
                equalTo: topBarView.trailingAnchor,
                constant: -Theme.searchIconAreaWidth
            ),

            searchField.leadingAnchor.constraint(
                equalTo: searchBoxView.leadingAnchor,
                constant: Theme.searchTextLeadingPadding
            ),
            searchField.trailingAnchor.constraint(
                equalTo: searchBoxView.trailingAnchor,
                constant: -Theme.searchTextTrailingPadding
            ),
            searchField.centerYAnchor.constraint(equalTo: searchBoxView.centerYAnchor),

            iconContainerView.topAnchor.constraint(equalTo: topBarView.topAnchor),
            iconContainerView.bottomAnchor.constraint(equalTo: topBarView.bottomAnchor),
            iconContainerView.trailingAnchor.constraint(equalTo: topBarView.trailingAnchor),
            iconContainerView.widthAnchor.constraint(equalToConstant: Theme.searchIconAreaWidth),

            iconView.centerXAnchor.constraint(equalTo: iconContainerView.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconContainerView.centerYAnchor),
        ])
    }

    private func configureResultsList() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ResultColumn"))
        column.resizingMask = .autoresizingMask

        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = Theme.rowHeight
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

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.isHidden = true
    }
}
