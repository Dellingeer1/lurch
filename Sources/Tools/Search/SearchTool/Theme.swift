import AppKit
import SharedKit

/// Constantes visuales y de animación del estilo Spotlight de macOS 26 (sección 4 de docs/SPEC.md).
/// Las constantes compartidas con otros paneles apuntan a `PanelStyle` en `SharedKit`.
@MainActor
enum Theme {
    // Animaciones (duraciones cortas, suaves pero rápidas)
    static let animationsEnabled = PanelStyle.animationsEnabled
    static let appearDuration: TimeInterval = PanelStyle.appearDuration
    static let appearInitialScale: CGFloat = PanelStyle.appearInitialScale
    static let heightAnimationDuration: TimeInterval = PanelStyle.heightAnimationDuration
    static let selectionAnimationDuration: TimeInterval = PanelStyle.selectionAnimationDuration
    static let rowFadeInDuration: TimeInterval = PanelStyle.rowFadeInDuration
    static let shrinkDelayMilliseconds = 300

    // Panel (fondo sólido claro, esquinas continuas de 26 pt, apariencia .aqua fija)
    static let panelWidth: CGFloat = 640
    static let panelCornerRadius: CGFloat = PanelStyle.cornerRadius
    static let panelBackgroundColor = PanelStyle.backgroundColor

    // Barra de búsqueda
    static let searchBarHeight: CGFloat = PanelStyle.searchBarHeight
    static let searchIconLeading: CGFloat = PanelStyle.searchIconLeading
    static let searchIconSize: CGFloat = PanelStyle.searchIconSize
    static let searchIconColor = PanelStyle.searchIconColor
    static let searchTextLeading: CGFloat = PanelStyle.searchTextLeading
    static let searchFont = PanelStyle.searchFont
    static let searchTextColor = PanelStyle.primaryTextColor
    static let placeholderText = "Buscar apps y archivos"
    static let placeholderColor = PanelStyle.placeholderColor
    static let inlineHintSuffix = " — Abrir"
    static let inlineHintColor = PanelStyle.placeholderColor
    static let topResultIconSize: CGFloat = 26
    static let topResultIconTrailing: CGFloat = 18
    static let searchTextTrailingPadding: CGFloat = 12

    // Separador y lista
    static let separatorHeight: CGFloat = PanelStyle.separatorHeight
    static let separatorColor = PanelStyle.separatorColor
    static let resultsTopSpacing: CGFloat = PanelStyle.listTopSpacing
    static let resultsBottomMargin: CGFloat = PanelStyle.listBottomMargin
    static let maxVisibleRows = 8
    static let maxResults = 50

    // Fila
    static let rowHeight: CGFloat = PanelStyle.rowHeight
    static let rowIconSize: CGFloat = PanelStyle.rowIconSize
    static let rowIconLeading: CGFloat = PanelStyle.rowIconLeading
    static let rowTextLeading: CGFloat = 71
    static let rowTitleFont = NSFont.systemFont(ofSize: 17, weight: .regular)
    static let rowTitleColor = PanelStyle.primaryTextColor
    static let rowSubtitleFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    static let rowSubtitleColor = PanelStyle.secondaryTextColor
    static let rowShortcutFont = PanelStyle.rowShortcutFont
    static let rowShortcutColor = PanelStyle.tertiaryTextColor
    static let rowShortcutTrailing: CGFloat = 20
    static let rowTextShortcutSpacing: CGFloat = 12

    // Selección deslizante
    static let selectionHorizontalInset: CGFloat = PanelStyle.selectionHorizontalInset
    static let selectionCornerRadius: CGFloat = PanelStyle.selectionCornerRadius
    static let selectedRowBackgroundColor = PanelStyle.selectedRowBackgroundColor

    // Cuadrícula de apps (sección 13.2)
    static let gridColumns = 6
    static let gridCellWidth: CGFloat = 100
    static let gridCellHeight: CGFloat = 96
    static let gridCellSize = NSSize(width: gridCellWidth, height: gridCellHeight)
    static let gridHorizontalMargin: CGFloat = 20
    static let gridTopMargin: CGFloat = 10
    static let gridBottomMargin: CGFloat = 10
    static let gridIconSize: CGFloat = 56
    static let gridIconTopInset: CGFloat = 10
    static let gridNameTopSpacing: CGFloat = 6
    static let gridNameHorizontalMargin: CGFloat = 6
    static let gridItemFont = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let gridItemTextColor = PanelStyle.primaryTextColor
    static let gridFrequentSeparatorVerticalPadding: CGFloat = 8
    static let gridFrequentSeparatorHorizontalMargin: CGFloat = 20
    static let gridFrequentSeparatorHeight: CGFloat = gridFrequentSeparatorVerticalPadding * 2 + separatorHeight
    static let gridSelectionInset: CGFloat = 2
    static let gridPanelHeight: CGFloat = 526
    static let gridContentHeight: CGFloat = gridPanelHeight - searchBarHeight - separatorHeight

    /// Altura total del panel para `resultCount` resultados (máximo 8 filas visibles).
    static func panelHeight(forResultCount resultCount: Int) -> CGFloat {
        guard resultCount > 0 else {
            return searchBarHeight
        }
        let visibleRows = min(resultCount, maxVisibleRows)
        return searchBarHeight
            + separatorHeight
            + resultsTopSpacing
            + CGFloat(visibleRows) * rowHeight
            + resultsBottomMargin
    }

    /// Altura de la lista visible para `resultCount` resultados.
    static func resultsListHeight(forResultCount resultCount: Int) -> CGFloat {
        guard resultCount > 0 else { return 0 }
        return CGFloat(min(resultCount, maxVisibleRows)) * rowHeight
    }
}
