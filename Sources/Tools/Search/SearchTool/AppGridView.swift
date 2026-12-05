import AppKit
import QuartzCore
import SearchCore
import SharedKit

/// Direcciones de navegación 2D por teclado en la cuadrícula de apps (sección 13.3).
enum AppGridDirection {
    case up
    case down
    case left
    case right
}

/// Cuadrícula desplazable de apps (secciones 13.2–13.4): 2 secciones (frecuentes + todas),
/// separador entre secciones, fondo de selección `#DADADC` deslizante, navegación 2D y clic único.
@MainActor
final class AppGridView: NSView, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    private static let frequentSection = 0
    private static let allSection = 1

    var onOpen: ((SearchCandidate) -> Void)?

    private var content: AppGridContent = .empty
    private var selectedIndexPath: IndexPath?

    private let scrollView = NSScrollView()
    private let flowLayout = NSCollectionViewFlowLayout()
    private let collectionView = AppGridCollectionView()
    private let selectionPillView = SelectionPillView()

    override init(frame frameRect: NSRect) {
        let initialFrame = frameRect.size == .zero
            ? NSRect(x: 0, y: 0, width: Theme.panelWidth, height: Theme.gridContentHeight)
            : frameRect
        super.init(frame: initialFrame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }

    /// Reemplaza el contenido solo si cambió, conservando la selección por ruta si existe (sección 13.4).
    func updateContent(_ newContent: AppGridContent) {
        guard newContent != content else { return }

        let previousPath = selectedCandidate()?.path
        let previousSection = selectedIndexPath?.section

        content = newContent
        flowLayout.invalidateLayout()
        collectionView.reloadData()
        collectionView.layoutSubtreeIfNeeded()

        if let previousPath {
            selectedIndexPath = indexPath(forPath: previousPath, preferredSection: previousSection)
        } else {
            selectedIndexPath = nil
        }

        ensureSelectionPillAttached()
        updateSelectionPill(animated: false)
    }

    /// Restablece la cuadrícula al abrir el panel o al vaciar la búsqueda: sin selección y scroll arriba.
    func resetForPresentation() {
        clearSelection()
        scrollToTop()
    }

    /// Quita la selección actual y oculta el fondo deslizante.
    func clearSelection() {
        selectedIndexPath = nil
        selectionPillView.isHidden = true
    }

    /// Devuelve el scroll al borde superior.
    func scrollToTop() {
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Devuelve la app actualmente seleccionada en la cuadrícula, si hay alguna.
    func selectedCandidate() -> SearchCandidate? {
        guard let selectedIndexPath else { return nil }
        return candidate(at: selectedIndexPath)
    }

    /// Devuelve la app frecuente en el índice 0-based indicado (para `⌘1`…`⌘6`).
    func frequentCandidate(at index: Int) -> SearchCandidate? {
        guard index >= 0, index < content.frequent.count else { return nil }
        return content.frequent[index]
    }

    /// Mueve la selección en 2D según la sección 13.3.
    func moveSelection(_ direction: AppGridDirection) {
        let rows = buildGridRows()
        guard !rows.isEmpty else { return }

        let selectionWasNil = (selectedIndexPath == nil)
        let target: IndexPath

        if let current = selectedIndexPath,
           let (row, col) = findPosition(of: current, in: rows) {
            switch direction {
            case .down:
                if row + 1 < rows.count {
                    let nextRow = rows[row + 1]
                    target = nextRow[min(col, nextRow.count - 1)]
                } else {
                    target = current
                }
            case .up:
                if row > 0 {
                    let prevRow = rows[row - 1]
                    target = prevRow[min(col, prevRow.count - 1)]
                } else {
                    target = current
                }
            case .right:
                if col + 1 < rows[row].count {
                    target = rows[row][col + 1]
                } else if row + 1 < rows.count {
                    target = rows[row + 1][0]
                } else {
                    target = current
                }
            case .left:
                if col > 0 {
                    target = rows[row][col - 1]
                } else if row > 0 {
                    let prevRow = rows[row - 1]
                    target = prevRow[prevRow.count - 1]
                } else {
                    target = current
                }
            }
        } else {
            // La primera flecha selecciona la primera frecuente (o la primera app si no hay frecuentes).
            target = rows[0][0]
        }

        guard selectedIndexPath != target else { return }
        selectedIndexPath = target
        ensureSelectionPillAttached()
        updateSelectionPill(animated: !selectionWasNil)
        scrollSelectionToVisible()
    }

    // MARK: - NSCollectionViewDataSource

    func numberOfSections(in collectionView: NSCollectionView) -> Int {
        2
    }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        switch section {
        case Self.frequentSection:
            return content.frequent.count
        case Self.allSection:
            return content.all.count
        default:
            return 0
        }
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        itemForRepresentedObjectAt indexPath: IndexPath
    ) -> NSCollectionViewItem {
        let item = collectionView.makeItem(
            withIdentifier: AppGridItem.reuseIdentifier,
            for: indexPath
        )
        if let gridItem = item as? AppGridItem, let candidate = candidate(at: indexPath) {
            gridItem.configure(with: candidate)
        }
        return item
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
        at indexPath: IndexPath
    ) -> NSView {
        guard kind == NSCollectionView.elementKindSectionFooter else {
            return NSView()
        }
        return collectionView.makeSupplementaryView(
            ofKind: kind,
            withIdentifier: AppGridSeparatorView.reuseIdentifier,
            for: indexPath
        )
    }

    // MARK: - NSCollectionViewDelegateFlowLayout

    func collectionView(
        _ collectionView: NSCollectionView,
        layout collectionViewLayout: NSCollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> NSSize {
        Theme.gridCellSize
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        layout collectionViewLayout: NSCollectionViewLayout,
        insetForSectionAt section: Int
    ) -> NSEdgeInsets {
        switch section {
        case Self.frequentSection:
            guard !content.frequent.isEmpty else { return NSEdgeInsetsZero }
            return NSEdgeInsets(
                top: Theme.gridTopMargin,
                left: Theme.gridHorizontalMargin,
                bottom: 0,
                right: Theme.gridHorizontalMargin
            )
        case Self.allSection:
            let topInset = content.frequent.isEmpty ? Theme.gridTopMargin : 0
            return NSEdgeInsets(
                top: topInset,
                left: Theme.gridHorizontalMargin,
                bottom: Theme.gridBottomMargin,
                right: Theme.gridHorizontalMargin
            )
        default:
            return NSEdgeInsetsZero
        }
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        layout collectionViewLayout: NSCollectionViewLayout,
        minimumInteritemSpacingForSectionAt section: Int
    ) -> CGFloat {
        0
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        layout collectionViewLayout: NSCollectionViewLayout,
        minimumLineSpacingForSectionAt section: Int
    ) -> CGFloat {
        0
    }

    func collectionView(
        _ collectionView: NSCollectionView,
        layout collectionViewLayout: NSCollectionViewLayout,
        referenceSizeForFooterInSection section: Int
    ) -> NSSize {
        guard section == Self.frequentSection,
              !content.frequent.isEmpty,
              !content.all.isEmpty else {
            return .zero
        }
        let width = collectionView.bounds.width > 0 ? collectionView.bounds.width : Theme.panelWidth
        return NSSize(width: width, height: Theme.gridFrequentSeparatorHeight)
    }

    // MARK: - Privado

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = CGColor.clear

        flowLayout.itemSize = Theme.gridCellSize
        flowLayout.minimumInteritemSpacing = 0
        flowLayout.minimumLineSpacing = 0
        flowLayout.scrollDirection = .vertical

        collectionView.frame = bounds
        collectionView.autoresizingMask = [.width]
        collectionView.collectionViewLayout = flowLayout
        collectionView.backgroundColors = [.clear]
        collectionView.isSelectable = false
        collectionView.wantsLayer = true
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(AppGridItem.self, forItemWithIdentifier: AppGridItem.reuseIdentifier)
        collectionView.register(
            AppGridSeparatorView.self,
            forSupplementaryViewOfKind: NSCollectionView.elementKindSectionFooter,
            withIdentifier: AppGridSeparatorView.reuseIdentifier
        )
        collectionView.onItemClick = { [weak self] indexPath in
            guard let self, let candidate = self.candidate(at: indexPath) else { return }
            self.onOpen?(candidate)
        }

        selectionPillView.isHidden = true
        collectionView.addSubview(selectionPillView, positioned: .below, relativeTo: nil)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = collectionView
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.contentView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private func candidate(at indexPath: IndexPath) -> SearchCandidate? {
        switch indexPath.section {
        case Self.frequentSection:
            guard indexPath.item >= 0, indexPath.item < content.frequent.count else { return nil }
            return content.frequent[indexPath.item]
        case Self.allSection:
            guard indexPath.item >= 0, indexPath.item < content.all.count else { return nil }
            return content.all[indexPath.item]
        default:
            return nil
        }
    }

    private func indexPath(forPath path: String, preferredSection: Int?) -> IndexPath? {
        if preferredSection == Self.frequentSection {
            if let idx = content.frequent.firstIndex(where: { $0.path == path }) {
                return IndexPath(item: idx, section: Self.frequentSection)
            }
            if let idx = content.all.firstIndex(where: { $0.path == path }) {
                return IndexPath(item: idx, section: Self.allSection)
            }
            return nil
        }

        if let idx = content.all.firstIndex(where: { $0.path == path }) {
            return IndexPath(item: idx, section: Self.allSection)
        }
        if let idx = content.frequent.firstIndex(where: { $0.path == path }) {
            return IndexPath(item: idx, section: Self.frequentSection)
        }
        return nil
    }

    private func buildGridRows() -> [[IndexPath]] {
        var rows: [[IndexPath]] = []
        if !content.frequent.isEmpty {
            rows.append((0..<content.frequent.count).map {
                IndexPath(item: $0, section: Self.frequentSection)
            })
        }
        if !content.all.isEmpty {
            let columns = Theme.gridColumns
            var start = 0
            while start < content.all.count {
                let end = min(start + columns, content.all.count)
                rows.append((start..<end).map {
                    IndexPath(item: $0, section: Self.allSection)
                })
                start = end
            }
        }
        return rows
    }

    private func findPosition(of indexPath: IndexPath, in rows: [[IndexPath]]) -> (row: Int, col: Int)? {
        for (rowIndex, row) in rows.enumerated() {
            if let colIndex = row.firstIndex(of: indexPath) {
                return (rowIndex, colIndex)
            }
        }
        return nil
    }

    private func ensureSelectionPillAttached() {
        if selectionPillView.superview !== collectionView {
            collectionView.addSubview(selectionPillView, positioned: .below, relativeTo: nil)
        }
    }

    private func updateSelectionPill(animated: Bool) {
        guard let selectedIndexPath,
              let itemFrame = collectionView.layoutAttributesForItem(at: selectedIndexPath)?.frame else {
            selectionPillView.isHidden = true
            return
        }

        let targetFrame = itemFrame.insetBy(dx: Theme.gridSelectionInset, dy: Theme.gridSelectionInset)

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

    private func scrollSelectionToVisible() {
        guard let selectedIndexPath,
              var itemRect = collectionView.layoutAttributesForItem(at: selectedIndexPath)?.frame else {
            return
        }

        let isFirstRow = (selectedIndexPath.section == Self.frequentSection)
            || (content.frequent.isEmpty && selectedIndexPath.item < Theme.gridColumns)
        if isFirstRow {
            itemRect.origin.y = 0
            itemRect.size.height += Theme.gridTopMargin
        }

        if selectedIndexPath.section == Self.allSection, !content.all.isEmpty {
            let lastRowStart = ((content.all.count - 1) / Theme.gridColumns) * Theme.gridColumns
            if selectedIndexPath.item >= lastRowStart {
                itemRect.size.height += Theme.gridBottomMargin
            }
        }

        collectionView.scrollToVisible(itemRect)
    }
}

/// Subclase de `NSCollectionView` que no roba el foco del campo de búsqueda y abre una app con un clic.
@MainActor
private final class AppGridCollectionView: NSCollectionView {
    var onItemClick: ((IndexPath) -> Void)?
    private var mouseDownIndexPath: IndexPath?

    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, frame.contains(point) else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        mouseDownIndexPath = itemIndexPath(at: point)
    }

    override func mouseUp(with event: NSEvent) {
        let downPath = mouseDownIndexPath
        mouseDownIndexPath = nil
        guard event.clickCount <= 1, let downPath else { return }

        let point = convert(event.locationInWindow, from: nil)
        if itemIndexPath(at: point) == downPath {
            onItemClick?(downPath)
        }
    }

    /// Calcula la celda bajo `point` usando el layout, evitando `indexPathForItem(at:)` que depende de `hitTest`.
    private func itemIndexPath(at point: NSPoint) -> IndexPath? {
        indexPathsForVisibleItems().first { indexPath in
            layoutAttributesForItem(at: indexPath)?.frame.contains(point) == true
        }
    }
}

/// Separador horizontal de 1 pt (`#DCDCDE`) con 20 pt de margen lateral entre frecuentes y todas (sección 13.1/13.2).
@MainActor
private final class AppGridSeparatorView: NSView, NSCollectionViewElement {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("AppGridSeparatorView")

    private let lineView = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = CGColor.clear

        lineView.translatesAutoresizingMaskIntoConstraints = false
        lineView.wantsLayer = true
        lineView.layer?.backgroundColor = Theme.separatorColor.cgColor

        addSubview(lineView)
        NSLayoutConstraint.activate([
            lineView.leadingAnchor.constraint(
                equalTo: leadingAnchor,
                constant: Theme.gridFrequentSeparatorHorizontalMargin
            ),
            lineView.trailingAnchor.constraint(
                equalTo: trailingAnchor,
                constant: -Theme.gridFrequentSeparatorHorizontalMargin
            ),
            lineView.centerYAnchor.constraint(equalTo: centerYAnchor),
            lineView.heightAnchor.constraint(equalToConstant: Theme.separatorHeight),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no está soportado")
    }
}
