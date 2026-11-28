import AppKit

/// Constantes visuales del tema claro fijo (sección 4 de docs/SPEC.md).
@MainActor
enum Theme {
    // Panel
    static let panelWidth: CGFloat = 720
    static let panelCornerRadius: CGFloat = 14
    static let panelPadding: CGFloat = 10
    static let panelBackgroundColor = color(hex: 0xC4C5C8)

    // Caja de búsqueda
    static let searchBoxCornerRadius: CGFloat = 8
    static let searchBoxHeight: CGFloat = 53
    static let searchBoxBackgroundColor = color(hex: 0xB3B4B7)
    static let searchIconAreaWidth: CGFloat = 44
    static let searchIconSize: CGFloat = 24
    static let searchIconColor = color(hex: 0x6E6E70)

    // Texto de búsqueda
    static let searchTextLeadingPadding: CGFloat = 9
    static let searchTextTrailingPadding: CGFloat = 9
    static let searchFont = NSFont.systemFont(ofSize: 36, weight: .light)
    static let searchTextColor = color(hex: 0x000000)
    static let placeholderText = "Buscar apps y archivos"
    static let placeholderColor = color(hex: 0x6E6E70)

    // Lista de resultados
    static let resultsTopSpacing: CGFloat = 9
    static let maxVisibleRows = 9
    static let maxResults = 50

    // Fila
    static let rowHeight: CGFloat = 46
    static let rowIconSize: CGFloat = 36
    static let rowIconLeading: CGFloat = 6
    static let rowTextLeading: CGFloat = 55
    static let rowTitleFont = NSFont.systemFont(ofSize: 18, weight: .regular)
    static let rowTitleColor = color(hex: 0x000000)
    static let rowSubtitleFont = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let rowSubtitleColor = color(hex: 0x3D3D3E)
    static let rowShortcutFont = NSFont.systemFont(ofSize: 16, weight: .regular)
    static let rowShortcutColor = color(hex: 0x460067)
    static let rowShortcutTrailing: CGFloat = 18
    static let rowTextShortcutSpacing: CGFloat = 12

    // Fila seleccionada
    static let selectedRowBackgroundColor = color(hex: 0x561673)
    static let selectedRowCornerRadius: CGFloat = 6
    static let selectedRowTextColor = color(hex: 0xFFFFFF)

    /// Altura total del panel para `resultCount` resultados (máximo 9 filas visibles).
    static func panelHeight(forResultCount resultCount: Int) -> CGFloat {
        guard resultCount > 0 else {
            return panelPadding + searchBoxHeight + panelPadding
        }
        let visibleRows = min(resultCount, maxVisibleRows)
        return panelPadding + searchBoxHeight + resultsTopSpacing + CGFloat(visibleRows) * rowHeight + panelPadding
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
