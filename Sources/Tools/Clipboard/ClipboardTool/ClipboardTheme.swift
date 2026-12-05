import AppKit
import SharedKit

/// Constantes visuales propias del panel del historial del portapapeles (sección 7.1 de docs/CLIPBOARD.md).
/// Lo compartido con la búsqueda apunta a `PanelStyle` en `SharedKit`.
@MainActor
enum ClipboardTheme {
    // Animaciones
    static let animationsEnabled = PanelStyle.animationsEnabled
    static let selectionAnimationDuration: TimeInterval = PanelStyle.selectionAnimationDuration

    // Panel (800 × 526 pt, alto fijo)
    static let panelWidth: CGFloat = 800
    static let panelHeight: CGFloat = 526
    static let contentHeight: CGFloat = panelHeight - searchBarHeight - separatorHeight

    // Barra superior
    static let searchBarHeight: CGFloat = PanelStyle.searchBarHeight
    static let searchIconLeading: CGFloat = PanelStyle.searchIconLeading
    static let searchIconSize: CGFloat = PanelStyle.searchIconSize
    static let searchIconColor = PanelStyle.searchIconColor
    static let searchTextLeading: CGFloat = PanelStyle.searchTextLeading
    static let searchFont = PanelStyle.searchFont
    static let searchTextColor = PanelStyle.primaryTextColor
    static let placeholderText = "Buscar en el portapapeles"
    static let placeholderColor = PanelStyle.placeholderColor

    // Botón "Borrar historial" de la barra (sección 7.3)
    static let clearButtonTitle = "Borrar historial"
    static let clearButtonConfirmTitle = "Confirmar borrado"
    static let clearButtonFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    static let clearButtonSymbolSize: CGFloat = 13
    static let clearButtonColor = PanelStyle.secondaryTextColor
    static let clearButtonConfirmColor = PanelStyle.color(hex: 0xD70015)
    static let clearButtonTrailing: CGFloat = 20
    static let clearButtonSpacing: CGFloat = 12
    static let clearConfirmationSeconds: TimeInterval = 4

    // Separadores
    static let separatorHeight: CGFloat = PanelStyle.separatorHeight
    static let dividerWidth: CGFloat = 1
    static let separatorColor = PanelStyle.separatorColor

    // Lista izquierda (320 pt de ancho; 11 + 8×56 + 10 = 469 pt)
    static let listWidth: CGFloat = 320
    static let listTopSpacing: CGFloat = PanelStyle.listTopSpacing
    static let listBottomMargin: CGFloat = PanelStyle.listBottomMargin

    // Fila (56 pt)
    static let rowHeight: CGFloat = PanelStyle.rowHeight
    static let rowIconSize: CGFloat = PanelStyle.rowIconSize
    static let rowIconLeading: CGFloat = PanelStyle.rowIconLeading
    static let rowTextLeading: CGFloat = 63
    static let rowTitleFont = NSFont.systemFont(ofSize: 15, weight: .regular)
    static let rowTitleColor = PanelStyle.primaryTextColor
    static let rowSubtitleFont = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let rowSubtitleColor = PanelStyle.secondaryTextColor
    static let rowShortcutFont = PanelStyle.rowShortcutFont
    static let rowShortcutColor = PanelStyle.tertiaryTextColor
    static let rowShortcutTrailing: CGFloat = 16
    static let rowTextShortcutSpacing: CGFloat = 8

    // Selección deslizante
    static let selectionHorizontalInset: CGFloat = PanelStyle.selectionHorizontalInset

    // Vista previa derecha (479 pt restantes, margen 20 pt)
    static let previewMargin: CGFloat = 20
    static let previewTextFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    static let previewTextColor = PanelStyle.primaryTextColor
    static let previewFileIconSize: CGFloat = 64
    static let previewFilePathFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    static let previewFooterHeight: CGFloat = 36
    static let previewFooterFont = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let previewFooterColor = PanelStyle.secondaryTextColor

    // Estados vacíos
    static let emptyTitleFont = NSFont.systemFont(ofSize: 17, weight: .regular)
    static let emptyTitleColor = PanelStyle.primaryTextColor
    static let emptySubtitleFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    static let emptySubtitleColor = PanelStyle.secondaryTextColor

    // Caché de miniaturas (sección 9)
    static let thumbnailMaxPixelSize = 64
    static let thumbnailCacheLimit = 64
}
