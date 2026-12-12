import AppKit
import QuartzCore
import SearchCore
import SharedKit

/// Vista principal del panel estilo Spotlight de macOS 26: fondo sólido claro con esquinas continuas,
/// autocompletado en línea, fondo de selección deslizante, actualización sin parpadeo y manejo único de teclado.
@MainActor
final class SearchViewController: NSViewController, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onQueryChange: ((String) -> Void)?
    var onHeightChange: ((CGFloat) -> Void)?
    var onImmediateHeightChange: ((CGFloat) -> Void)?
    var onEscape: (() -> Void)?
    var onOpen: ((SearchCandidate) -> Void)?
    var onRevealInFinder: ((SearchCandidate) -> Void)?
    var onCopyPath: ((SearchCandidate) -> Void)?
    var onOpenSettings: (() -> Void)?

    let searchField = NSTextField()

    private let rootView = TransparentRootView()
    private let containerView = RoundedPanelSurfaceView()
    private let topBarView = NSView()
    private let searchIconView = NSImageView()
    private let inlineHintLabel = NSTextField(labelWithString: Theme.inlineHintSuffix)
    private let topResultIconView = NSImageView()
    private let separatorView = NSView()
    private let appGridView = AppGridView()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private let selectionPillView = SelectionPillView()

    private var resultsHeightConstraint: NSLayoutConstraint?
    private var inlineHintLeadingConstraint: NSLayoutConstraint?

    private let homeDirectory = NSHomeDirectory()
    private var results: [RankedResult] = []
    private var selectedIndex: Int?
    private var pendingFadeInPaths = Set<String>()
    private var displayedPanelHeight: CGFloat = Theme.gridPanelHeight
    private var pendingShrinkTask: Task<Void, Never>?

    // Estado de autocompletado en línea: `typedQuery` es siempre la única fuente de consulta.
    private var typedQuery: String = ""
    private var completedText: String?
    private var lastEditWasInsertion = false
    private var isApplyingAutocomplete = false

    private var isShowingAppGrid: Bool {
        typedQuery.isEmpty
    }

    override func loadView() {
        let initialFrame = NSRect(
            x: 0,
            y: 0,
            width: Theme.panelWidth,
            height: Theme.gridPanelHeight
        )

        rootView.frame = initialFrame
        rootView.autoresizingMask = [.width, .height]

        containerView.frame = initialFrame
        containerView.autoresizingMask = [.width, .height]

        configureTopBar()
        configureSeparator()
        configureAppGrid()
        configureResultsList()

        containerView.addSubview(topBarView)
        containerView.addSubview(separatorView)
        containerView.addSubview(appGridView)
        containerView.addSubview(scrollView)

        let heightConstraint = scrollView.heightAnchor.constraint(equalToConstant: 0)
        resultsHeightConstraint = heightConstraint

        NSLayoutConstraint.activate([
            topBarView.topAnchor.constraint(equalTo: containerView.topAnchor),
            topBarView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            topBarView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            topBarView.heightAnchor.constraint(equalToConstant: Theme.searchBarHeight),

            separatorView.topAnchor.constraint(equalTo: topBarView.bottomAnchor),
            separatorView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            separatorView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            separatorView.heightAnchor.constraint(equalToConstant: Theme.separatorHeight),

            appGridView.topAnchor.constraint(equalTo: separatorView.bottomAnchor),
            appGridView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            appGridView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            appGridView.heightAnchor.constraint(equalToConstant: Theme.gridContentHeight),

            scrollView.topAnchor.constraint(equalTo: separatorView.bottomAnchor, constant: Theme.resultsTopSpacing),
            scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            heightConstraint,
        ])

        rootView.addSubview(containerView)
        view = rootView
    }

    /// Actualiza el contenido en memoria de la cuadrícula de apps (solo recarga si cambió).
    func updateAppGrid(_ content: AppGridContent) {
        appGridView.updateContent(content)
    }

    /// Limpia campo, autocompletado y lista antes de mostrar el panel (opcionalmente precarga `initialQuery`).
    func resetForPresentation(initialQuery: String = "") {
        pendingShrinkTask?.cancel()
        pendingShrinkTask = nil

        isApplyingAutocomplete = true
        searchField.stringValue = initialQuery
        isApplyingAutocomplete = false

        typedQuery = initialQuery
        completedText = nil
        lastEditWasInsertion = !initialQuery.isEmpty
        hideInlineHint()

        pendingFadeInPaths.removeAll()
        results = []
        selectedIndex = nil
        tableView.reloadData()

        selectionPillView.isHidden = true
        scrollView.isHidden = true
        resultsHeightConstraint?.constant = 0
        updateTopResultIcon(nil)

        if initialQuery.isEmpty {
            displayedPanelHeight = Theme.gridPanelHeight
            appGridView.resetForPresentation()
            appGridView.isHidden = false
            separatorView.isHidden = false
        } else {
            displayedPanelHeight = Theme.panelHeight(forResultCount: 0)
            appGridView.clearSelection()
            appGridView.isHidden = true
            separatorView.isHidden = true
        }
    }

    /// Cancela tareas diferidas (como el encogimiento pendiente) al ocultar el panel.
    func cancelPendingTasks() {
        pendingShrinkTask?.cancel()
        pendingShrinkTask = nil
    }

    /// Da el foco de teclado al campo de búsqueda y deja el cursor al final.
    func focusSearchField() {
        view.window?.makeFirstResponder(searchField)
        if let editor = searchField.currentEditor() {
            if let textView = editor as? NSTextView {
                textView.enabledTextCheckingTypes = 0
                textView.isAutomaticSpellingCorrectionEnabled = false
                textView.isAutomaticTextReplacementEnabled = false
                textView.isContinuousSpellCheckingEnabled = false
                textView.inlinePredictionType = .no
            }
            let length = (searchField.stringValue as NSString).length
            editor.selectedRange = NSRange(location: length, length: 0)
        }
    }

    /// Actualiza los resultados sin parpadeo: actualiza todas las filas con vista (`enumerateAvailableRowViews`),
    /// aplica fade-in de 60 ms a las nuevas y mantiene altura estable hasta el resultado final o 300 ms.
    func updateResults(_ newResults: [RankedResult], preserveSelection: Bool, isFinal: Bool = true) {
        if isShowingAppGrid {
            if !results.isEmpty || selectedIndex != nil {
                results = []
                selectedIndex = nil
                tableView.reloadData()
            }
            selectionPillView.isHidden = true
            updateTopResultIcon(nil)
            return
        }

        let oldResults = results
        let oldPaths = oldResults.map(\.candidate.path)
        let oldPathSet = Set(oldPaths)
        let previousSelectedPath: String? = if let selectedIndex, selectedIndex < oldResults.count {
            oldResults[selectedIndex].candidate.path
        } else {
            nil
        }

        let newPaths = newResults.map(\.candidate.path)
        let newSelectedIndex: Int?
        if newResults.isEmpty {
            newSelectedIndex = nil
        } else if preserveSelection,
                  let previousSelectedPath,
                  let matchingIndex = newResults.firstIndex(where: { $0.candidate.path == previousSelectedPath }) {
            newSelectedIndex = matchingIndex
        } else {
            newSelectedIndex = 0
        }

        let selectionWasNil = (selectedIndex == nil)
        results = newResults
        selectedIndex = newSelectedIndex

        if oldPaths != newPaths {
            let newPathSet = Set(newPaths)
            let newlyAdded = newPathSet.subtracting(oldPathSet)
            pendingFadeInPaths = newlyAdded

            let oldCount = oldResults.count
            let newCount = newResults.count

            tableView.beginUpdates()
            if newCount > oldCount {
                tableView.insertRows(at: IndexSet(oldCount..<newCount), withAnimation: [])
            } else if newCount < oldCount {
                tableView.removeRows(at: IndexSet(newCount..<oldCount), withAnimation: [])
            }
            tableView.endUpdates()

            // Actualizar TODAS las filas que ya tienen vista (no solo visibleRect) para evitar datos viejos al hacer scroll.
            tableView.enumerateAvailableRowViews { [weak self] rowView, row in
                guard let self,
                      row >= 0,
                      row < newCount,
                      let cellView = rowView.view(atColumn: 0) as? ResultRowView else {
                    return
                }
                let candidate = newResults[row].candidate
                if cellView.currentPath == candidate.path {
                    if candidate.webSearch != nil {
                        cellView.configure(candidate: candidate, index: row, homeDirectory: self.homeDirectory)
                    } else {
                        cellView.updateShortcut(index: row)
                    }
                } else {
                    cellView.configure(candidate: candidate, index: row, homeDirectory: self.homeDirectory)
                    if newlyAdded.contains(candidate.path) {
                        cellView.playFadeIn()
                    }
                }
            }

            pendingFadeInPaths.removeAll()
        } else if oldResults.map(\.candidate.name) != newResults.map(\.candidate.name) {
            let newCount = newResults.count
            tableView.enumerateAvailableRowViews { [weak self] rowView, row in
                guard let self,
                      row >= 0,
                      row < newCount,
                      let cellView = rowView.view(atColumn: 0) as? ResultRowView else {
                    return
                }
                let candidate = newResults[row].candidate
                if candidate.webSearch != nil {
                    cellView.configure(candidate: candidate, index: row, homeDirectory: self.homeDirectory)
                }
            }
        }

        updateTopResultIcon(newResults.first?.candidate)
        updateSelectionPill(animated: !selectionWasNil && !newResults.isEmpty)

        if let newSelectedIndex {
            tableView.scrollRowToVisible(newSelectedIndex)
        }

        applyInlineAutocompleteIfNeeded()
        updateStableHeight(forResultCount: newResults.count, isFinal: isFinal)
    }

    private func updateStableHeight(forResultCount count: Int, isFinal: Bool) {
        let desiredHeight = Theme.panelHeight(forResultCount: count)

        if desiredHeight > displayedPanelHeight {
            // Crecer siempre al instante.
            pendingShrinkTask?.cancel()
            pendingShrinkTask = nil
            applyPanelHeight(desiredHeight, resultCount: count)
        } else if desiredHeight < displayedPanelHeight {
            if isFinal {
                // Encoger cuando el resultado es final para la consulta.
                pendingShrinkTask?.cancel()
                pendingShrinkTask = nil
                applyPanelHeight(desiredHeight, resultCount: count)
            } else {
                // Pendiente de Spotlight: mantener altura actual con filas sobrantes vacías
                // y reiniciar el temporizador de encogimiento de 300 ms en cada actualización no final.
                let listHeight = Theme.resultsListHeight(forResultCount: count)
                resultsHeightConstraint?.constant = listHeight
                scrollView.isHidden = (count == 0)
                separatorView.isHidden = (displayedPanelHeight <= Theme.searchBarHeight)

                pendingShrinkTask?.cancel()
                pendingShrinkTask = Task { @MainActor [weak self] in
                    do {
                        try await Task.sleep(for: .milliseconds(Theme.shrinkDelayMilliseconds))
                    } catch {
                        return
                    }
                    guard let self, !Task.isCancelled, !self.isShowingAppGrid else { return }
                    self.pendingShrinkTask = nil
                    let currentCount = self.results.count
                    self.applyPanelHeight(
                        Theme.panelHeight(forResultCount: currentCount),
                        resultCount: currentCount
                    )
                }
            }
        } else {
            // Misma altura: cancelar cualquier encogimiento pendiente y sincronizar subvistas.
            pendingShrinkTask?.cancel()
            pendingShrinkTask = nil
            let isEmpty = (count == 0)
            separatorView.isHidden = isEmpty
            scrollView.isHidden = isEmpty
            resultsHeightConstraint?.constant = Theme.resultsListHeight(forResultCount: count)
        }
    }

    private func applyPanelHeight(_ height: CGFloat, resultCount: Int) {
        displayedPanelHeight = height
        let isEmpty = (resultCount == 0)
        separatorView.isHidden = isEmpty
        scrollView.isHidden = isEmpty
        resultsHeightConstraint?.constant = Theme.resultsListHeight(forResultCount: resultCount)
        onHeightChange?(height)
    }

    /// Punto único de manejo de teclado para toda la ventana (sección 7).
    func handleKeyDown(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        // Esc o ⌘Q → ocultar el panel (sección 3: ⌘Q no cierra la app)
        if (event.keyCode == 53 && modifiers.isEmpty) || (modifiers == .command && chars == "q") {
            onEscape?()
            return true
        }

        // ⌘, → abrir Ajustes (secciones 7 y 15.1)
        if modifiers == .command, chars == "," {
            onOpenSettings?()
            return true
        }

        if isShowingAppGrid {
            return handleGridKeyDown(event, modifiers: modifiers, chars: chars)
        }

        // Tab (48) o → (124) con autocompletado visible → aceptar autocompletado
        if modifiers.isEmpty, (event.keyCode == 48 || event.keyCode == 124) {
            if let accepted = completedText {
                acceptInlineAutocomplete(accepted)
                return true
            }
            // Tab sin autocompletado no saca el foco de la barra.
            if event.keyCode == 48 {
                return true
            }
            return false
        }

        // Borrar (⌫ = 51, ⌦ = 117): quita el autocompletado sin volver a ponerlo hasta la próxima inserción.
        if event.keyCode == 51 || event.keyCode == 117 {
            lastEditWasInsertion = false
            if completedText != nil {
                clearInlineAutocompleteRestoringTypedQuery()
                return true
            }
            return false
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

        // ⌘C → si hay texto seleccionado (y no es solo autocompletado), copia texto; si no, copia la ruta
        if modifiers == .command, chars == "c" {
            if completedText == nil, let editor = searchField.currentEditor(), editor.selectedRange.length > 0 {
                editor.copy(nil)
                return true
            }
            if let candidate = selectedCandidate() {
                onCopyPath?(candidate)
                return true
            }
            return true
        }

        // Atajos estándar de edición en el campo (app LSUIElement sin menú Edición)
        if modifiers == .command, let editor = searchField.currentEditor() {
            switch chars {
            case "a":
                completedText = nil
                hideInlineHint()
                editor.selectAll(nil)
                return true
            case "v":
                lastEditWasInsertion = true
                editor.paste(nil)
                return true
            case "x":
                lastEditWasInsertion = false
                completedText = nil
                hideInlineHint()
                editor.cut(nil)
                return true
            case "z":
                lastEditWasInsertion = false
                completedText = nil
                hideInlineHint()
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

    /// Teclado específico del modo cuadrícula de apps (sección 13.3).
    private func handleGridKeyDown(
        _ event: NSEvent,
        modifiers: NSEvent.ModifierFlags,
        chars: String
    ) -> Bool {
        // Tab no hace nada en modo cuadrícula (mantiene el foco en el campo).
        if event.keyCode == 48, modifiers.isEmpty {
            return true
        }

        // Flechas 2D y ⌃N / ⌃P
        if (event.keyCode == 126 && modifiers.isEmpty) || (modifiers == .control && chars == "p") {
            appGridView.moveSelection(.up)
            return true
        }
        if (event.keyCode == 125 && modifiers.isEmpty) || (modifiers == .control && chars == "n") {
            appGridView.moveSelection(.down)
            return true
        }
        if event.keyCode == 123, modifiers.isEmpty {
            appGridView.moveSelection(.left)
            return true
        }
        if event.keyCode == 124, modifiers.isEmpty {
            appGridView.moveSelection(.right)
            return true
        }

        // ↩ / ⌘↩ → abrir o mostrar en Finder la app seleccionada
        if event.keyCode == 36 || event.keyCode == 76 {
            if modifiers == .command {
                if let candidate = appGridView.selectedCandidate() {
                    onRevealInFinder?(candidate)
                }
                return true
            }
            if modifiers.isEmpty {
                if let candidate = appGridView.selectedCandidate() {
                    onOpen?(candidate)
                }
                return true
            }
        }

        // ⌘C → copiar ruta de la app seleccionada
        if modifiers == .command, chars == "c" {
            if let candidate = appGridView.selectedCandidate() {
                onCopyPath?(candidate)
            }
            return true
        }

        // ⌘1…⌘6 → abrir la frecuente N (sin indicadores visuales)
        if modifiers == .command, chars.count == 1, let digit = Int(chars), (1...9).contains(digit) {
            if digit <= AppGrid.maxFrequentCount, let candidate = appGridView.frequentCandidate(at: digit - 1) {
                onOpen?(candidate)
            }
            return true
        }

        // Atajos estándar de edición en el campo vacío (p. ej. ⌘V para pegar una consulta)
        if modifiers == .command, let editor = searchField.currentEditor() {
            switch chars {
            case "a":
                editor.selectAll(nil)
                return true
            case "v":
                lastEditWasInsertion = true
                editor.paste(nil)
                return true
            case "x":
                lastEditWasInsertion = false
                editor.cut(nil)
                return true
            case "z":
                lastEditWasInsertion = false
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
        guard !isApplyingAutocomplete else { return }

        let newText = searchField.stringValue
        let previousTyped = typedQuery

        if newText.count > previousTyped.count {
            lastEditWasInsertion = true
        } else if newText.count < previousTyped.count {
            lastEditWasInsertion = false
        }

        completedText = nil
        hideInlineHint()
        typedQuery = newText

        if typedQuery.isEmpty {
            // Volver a la cuadrícula en el mismo frame: sin selección, scroll arriba y alto 526 pt al instante.
            pendingShrinkTask?.cancel()
            pendingShrinkTask = nil

            results = []
            selectedIndex = nil
            tableView.reloadData()
            selectionPillView.isHidden = true
            scrollView.isHidden = true
            resultsHeightConstraint?.constant = 0
            updateTopResultIcon(nil)

            appGridView.resetForPresentation()
            appGridView.isHidden = false
            separatorView.isHidden = false

            displayedPanelHeight = Theme.gridPanelHeight
            if let onImmediateHeightChange {
                onImmediateHeightChange(Theme.gridPanelHeight)
            } else {
                onHeightChange?(Theme.gridPanelHeight)
            }

            onQueryChange?(typedQuery)
            return
        }

        // Cambio inmediato de cuadrícula a lista en el mismo frame, sin animación de cruce.
        if !appGridView.isHidden {
            appGridView.clearSelection()
            appGridView.isHidden = true
        }

        // Siempre se busca únicamente lo escrito por el usuario, nunca el texto autocompletado.
        onQueryChange?(typedQuery)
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

        let candidate = results[row].candidate
        rowView.configure(
            candidate: candidate,
            index: row,
            homeDirectory: homeDirectory
        )
        if pendingFadeInPaths.contains(candidate.path) {
            rowView.playFadeIn()
        }
        return rowView
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        Theme.rowHeight
    }

    // MARK: - Autocompletado en línea

    private func applyInlineAutocompleteIfNeeded() {
        guard lastEditWasInsertion,
              !typedQuery.isEmpty,
              let firstCandidate = results.first?.candidate,
              firstCandidate.webSearch == nil,
              let editor = searchField.currentEditor(),
              let prefixUTF16Length = matchingNormalizedPrefixUTF16Length(
                typed: typedQuery,
                candidateName: firstCandidate.name
              ) else {
            if completedText != nil {
                clearInlineAutocompleteRestoringTypedQuery()
            } else {
                hideInlineHint()
            }
            return
        }

        let firstName = firstCandidate.name

        let totalUTF16Length = (firstName as NSString).length
        guard totalUTF16Length > prefixUTF16Length else {
            if completedText != nil {
                clearInlineAutocompleteRestoringTypedQuery()
            } else {
                hideInlineHint()
            }
            return
        }

        // Solo autocompletar si el cursor está al final de lo escrito (o seleccionando la cola anterior).
        let currentSelection = editor.selectedRange
        let typedUTF16Length = (typedQuery as NSString).length
        guard currentSelection.location == typedUTF16Length || currentSelection.location == prefixUTF16Length else {
            hideInlineHint()
            return
        }

        isApplyingAutocomplete = true
        searchField.stringValue = firstName
        editor.selectedRange = NSRange(
            location: prefixUTF16Length,
            length: totalUTF16Length - prefixUTF16Length
        )
        completedText = firstName
        isApplyingAutocomplete = false

        showInlineHint(afterText: firstName)
    }

    private func acceptInlineAutocomplete(_ accepted: String) {
        completedText = nil
        lastEditWasInsertion = false
        typedQuery = accepted

        isApplyingAutocomplete = true
        searchField.stringValue = accepted
        isApplyingAutocomplete = false

        if let editor = searchField.currentEditor() {
            let end = (accepted as NSString).length
            editor.selectedRange = NSRange(location: end, length: 0)
        }

        hideInlineHint()
        onQueryChange?(typedQuery)
    }

    private func clearInlineAutocompleteRestoringTypedQuery() {
        completedText = nil
        isApplyingAutocomplete = true
        searchField.stringValue = typedQuery
        isApplyingAutocomplete = false

        if let editor = searchField.currentEditor() {
            let end = (typedQuery as NSString).length
            editor.selectedRange = NSRange(location: end, length: 0)
        }
        hideInlineHint()
    }

    /// Si `candidateName` empieza por `typed` (comparación normalizada), devuelve el largo UTF-16 del prefijo en `candidateName`.
    private func matchingNormalizedPrefixUTF16Length(typed: String, candidateName: String) -> Int? {
        let normalizedTyped = TextNormalizer.normalize(typed)
        guard !normalizedTyped.isEmpty else { return nil }
        let normalizedName = TextNormalizer.normalize(candidateName)
        guard normalizedName.hasPrefix(normalizedTyped) else { return nil }

        var accumulated = ""
        var utf16Count = 0
        for ch in candidateName {
            let folded = TextNormalizer.normalize(String(ch))
            accumulated.append(folded)
            utf16Count += String(ch).utf16.count
            if accumulated == normalizedTyped {
                return utf16Count
            }
            if accumulated.count > normalizedTyped.count {
                return nil
            }
        }
        return nil
    }

    private func showInlineHint(afterText text: String) {
        let textWidth = (text as NSString).size(withAttributes: [.font: Theme.searchFont]).width
        let hintWidth = (Theme.inlineHintSuffix as NSString).size(withAttributes: [.font: Theme.searchFont]).width
        let leading = Theme.searchTextLeading + ceil(textWidth) + 2
        let maxRight = Theme.panelWidth
            - Theme.topResultIconTrailing
            - Theme.topResultIconSize
            - Theme.searchTextTrailingPadding

        if leading + hintWidth <= maxRight {
            inlineHintLeadingConstraint?.constant = leading
            inlineHintLabel.isHidden = false
        } else {
            inlineHintLabel.isHidden = true
        }
    }

    private func hideInlineHint() {
        inlineHintLabel.isHidden = true
    }

    // MARK: - Acciones de mouse y selección deslizante

    @objc private func handleTableSingleClick() {
        let clickedRow = tableView.clickedRow
        guard clickedRow >= 0, clickedRow < results.count else { return }
        setSelectedIndex(clickedRow, animated: true)
        focusSearchField()
    }

    @objc private func handleTableDoubleClick() {
        let clickedRow = tableView.clickedRow
        guard clickedRow >= 0, clickedRow < results.count else { return }
        setSelectedIndex(clickedRow, animated: false)
        onOpen?(results[clickedRow].candidate)
    }

    private func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        let current = selectedIndex ?? 0
        let next = max(0, min(results.count - 1, current + delta))
        setSelectedIndex(next, animated: true)
        tableView.scrollRowToVisible(next)
    }

    private func setSelectedIndex(_ newIndex: Int, animated: Bool) {
        guard selectedIndex != newIndex else { return }
        selectedIndex = newIndex
        updateSelectionPill(animated: animated)
    }

    private func updateSelectionPill(animated: Bool) {
        guard let selectedIndex, selectedIndex >= 0, selectedIndex < results.count else {
            selectionPillView.isHidden = true
            return
        }

        let rowRect = tableView.rect(ofRow: selectedIndex)
        let tableWidth = tableView.bounds.width > 0 ? tableView.bounds.width : Theme.panelWidth
        let targetFrame = NSRect(
            x: Theme.selectionHorizontalInset,
            y: rowRect.origin.y,
            width: max(0, tableWidth - Theme.selectionHorizontalInset * 2),
            height: rowRect.height
        )

        if selectionPillView.isHidden || !animated || !Theme.animationsEnabled {
            selectionPillView.frame = targetFrame
            selectionPillView.isHidden = false
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = Theme.selectionAnimationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.selectionPillView.animator().frame = targetFrame
        }
    }

    private func updateTopResultIcon(_ candidate: SearchCandidate?) {
        guard let candidate else {
            topResultIconView.image = nil
            topResultIconView.isHidden = true
            return
        }
        if candidate.webSearch != nil {
            let icon = DefaultBrowser.icon()
            topResultIconView.image = icon
            topResultIconView.isHidden = (icon == nil)
        } else {
            topResultIconView.image = IconCache.shared.icon(forPath: candidate.path)
            topResultIconView.isHidden = false
        }
    }

    private func selectedCandidate() -> SearchCandidate? {
        guard let selectedIndex, selectedIndex < results.count else { return nil }
        return results[selectedIndex].candidate
    }

    // MARK: - Configuración de subvistas

    private func configureTopBar() {
        topBarView.translatesAutoresizingMaskIntoConstraints = false

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: Theme.searchIconSize, weight: .regular)
        searchIconView.translatesAutoresizingMaskIntoConstraints = false
        searchIconView.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Buscar")?
            .withSymbolConfiguration(symbolConfig)
        searchIconView.contentTintColor = Theme.searchIconColor
        searchIconView.imageScaling = .scaleNone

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

        inlineHintLabel.translatesAutoresizingMaskIntoConstraints = false
        inlineHintLabel.font = Theme.searchFont
        inlineHintLabel.textColor = Theme.inlineHintColor
        inlineHintLabel.isHidden = true
        inlineHintLabel.setContentHuggingPriority(.required, for: .horizontal)

        topResultIconView.translatesAutoresizingMaskIntoConstraints = false
        topResultIconView.imageScaling = .scaleProportionallyUpOrDown
        topResultIconView.isHidden = true

        topBarView.addSubview(searchIconView)
        topBarView.addSubview(searchField)
        topBarView.addSubview(inlineHintLabel)
        topBarView.addSubview(topResultIconView)

        let hintLeading = inlineHintLabel.leadingAnchor.constraint(
            equalTo: topBarView.leadingAnchor,
            constant: Theme.searchTextLeading
        )
        inlineHintLeadingConstraint = hintLeading

        NSLayoutConstraint.activate([
            searchIconView.leadingAnchor.constraint(equalTo: topBarView.leadingAnchor, constant: Theme.searchIconLeading),
            searchIconView.centerYAnchor.constraint(equalTo: topBarView.centerYAnchor),

            topResultIconView.trailingAnchor.constraint(
                equalTo: topBarView.trailingAnchor,
                constant: -Theme.topResultIconTrailing
            ),
            topResultIconView.centerYAnchor.constraint(equalTo: topBarView.centerYAnchor),
            topResultIconView.widthAnchor.constraint(equalToConstant: Theme.topResultIconSize),
            topResultIconView.heightAnchor.constraint(equalToConstant: Theme.topResultIconSize),

            searchField.leadingAnchor.constraint(equalTo: topBarView.leadingAnchor, constant: Theme.searchTextLeading),
            searchField.trailingAnchor.constraint(
                equalTo: topResultIconView.leadingAnchor,
                constant: -Theme.searchTextTrailingPadding
            ),
            searchField.centerYAnchor.constraint(equalTo: topBarView.centerYAnchor),

            hintLeading,
            inlineHintLabel.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
        ])
    }

    private func configureSeparator() {
        separatorView.translatesAutoresizingMaskIntoConstraints = false
        separatorView.wantsLayer = true
        separatorView.layer?.backgroundColor = Theme.separatorColor.cgColor
        separatorView.isHidden = false
    }

    private func configureAppGrid() {
        appGridView.translatesAutoresizingMaskIntoConstraints = false
        appGridView.onOpen = { [weak self] candidate in
            self?.onOpen?(candidate)
        }
        appGridView.isHidden = false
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

        // Un único fondo de selección detrás de las filas que se desliza en 80 ms ease-out.
        selectionPillView.isHidden = true
        tableView.addSubview(selectionPillView, positioned: .below, relativeTo: nil)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.contentView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.isHidden = true
    }
}
