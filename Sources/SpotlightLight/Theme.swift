import AppKit

/// Constantes visuales y de animación del estilo Spotlight de macOS 26 (sección 4 de docs/SPEC.md).
/// Todos los colores son sRGB fijos (sin colores semánticos ni vibrantes) sobre fondo sólido `#F2F2F4`.
@MainActor
enum Theme {
    // Animaciones (duraciones cortas, suaves pero rápidas)
    static let animationsEnabled = true
    static let appearDuration: TimeInterval = 0.12
    static let appearInitialScale: CGFloat = 0.97
    static let heightAnimationDuration: TimeInterval = 0.09
    static let selectionAnimationDuration: TimeInterval = 0.08
    static let rowFadeInDuration: TimeInterval = 0.06
    static let shrinkDelayMilliseconds = 300

    // Panel (fondo sólido claro, esquinas continuas de 26 pt, apariencia .aqua fija)
    static let panelWidth: CGFloat = 640
    static let panelCornerRadius: CGFloat = 26
    static let panelBackgroundColor = color(hex: 0xF2F2F4)

    // Barra de búsqueda
    static let searchBarHeight: CGFloat = 56
    static let searchIconLeading: CGFloat = 20
    static let searchIconSize: CGFloat = 22
    static let searchIconColor = color(hex: 0x67696A)
    static let searchTextLeading: CGFloat = 61
    static let searchFont = NSFont.systemFont(ofSize: 26, weight: .regular)
    static let searchTextColor = color(hex: 0x1D1D1F)
    static let placeholderText = "Buscar apps y archivos"
    static let placeholderColor = color(hex: 0xA1A1A6)
    static let inlineHintSuffix = " — Abrir"
    static let inlineHintColor = color(hex: 0xA1A1A6)
    static let topResultIconSize: CGFloat = 26
    static let topResultIconTrailing: CGFloat = 18
    static let searchTextTrailingPadding: CGFloat = 12

    // Separador y lista
    static let separatorHeight: CGFloat = 1
    static let separatorColor = color(hex: 0xDCDCDE)
    static let resultsTopSpacing: CGFloat = 11
    static let resultsBottomMargin: CGFloat = 10
    static let maxVisibleRows = 8
    static let maxResults = 50

    // Fila
    static let rowHeight: CGFloat = 56
    static let rowIconSize: CGFloat = 32
    static let rowIconLeading: CGFloat = 21
    static let rowTextLeading: CGFloat = 71
    static let rowTitleFont = NSFont.systemFont(ofSize: 17, weight: .regular)
    static let rowTitleColor = color(hex: 0x1D1D1F)
    static let rowSubtitleFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    static let rowSubtitleColor = color(hex: 0x616465)
    static let rowShortcutFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    static let rowShortcutColor = color(hex: 0xA7A7A9)
    static let rowShortcutTrailing: CGFloat = 20
    static let rowTextShortcutSpacing: CGFloat = 12

    // Selección deslizante
    static let selectionHorizontalInset: CGFloat = 10
    static let selectionCornerRadius: CGFloat = 12
    static let selectedRowBackgroundColor = color(hex: 0xDADADC)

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
    static let gridItemTextColor = color(hex: 0x1D1D1F)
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

    private static func color(hex: UInt32) -> NSColor {
        let red = CGFloat((hex >> 16) & 0xFF) / 255.0
        let green = CGFloat((hex >> 8) & 0xFF) / 255.0
        let blue = CGFloat(hex & 0xFF) / 255.0
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: 1.0)
    }
}
