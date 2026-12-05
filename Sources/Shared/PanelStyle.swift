import AppKit

/// Constantes visuales y de animación compartidas por los paneles flotantes (búsqueda y portapapeles).
/// Todos los colores son sRGB fijos (sin colores semánticos ni vibrantes) sobre fondo sólido `#F2F2F4`.
@MainActor
public enum PanelStyle {
    // Animaciones (duraciones cortas, suaves pero rápidas)
    public static let animationsEnabled = true
    public static let appearDuration: TimeInterval = 0.12
    public static let appearInitialScale: CGFloat = 0.97
    public static let heightAnimationDuration: TimeInterval = 0.09
    public static let selectionAnimationDuration: TimeInterval = 0.08
    public static let rowFadeInDuration: TimeInterval = 0.06

    // Panel (fondo sólido claro, esquinas continuas de 26 pt, apariencia .aqua fija)
    public static let cornerRadius: CGFloat = 26
    public static let backgroundColor = color(hex: 0xF2F2F4)
    public static let topScreenOffsetFraction: CGFloat = 0.22

    // Barra superior de búsqueda / filtro
    public static let searchBarHeight: CGFloat = 56
    public static let searchIconLeading: CGFloat = 20
    public static let searchIconSize: CGFloat = 22
    public static let searchIconColor = color(hex: 0x67696A)
    public static let searchTextLeading: CGFloat = 61
    public static let searchFont = NSFont.systemFont(ofSize: 26, weight: .regular)
    public static let placeholderColor = color(hex: 0xA1A1A6)

    // Colores de texto fijos
    public static let primaryTextColor = color(hex: 0x1D1D1F)
    public static let secondaryTextColor = color(hex: 0x616465)
    public static let tertiaryTextColor = color(hex: 0xA7A7A9)

    // Separador y lista
    public static let separatorHeight: CGFloat = 1
    public static let separatorColor = color(hex: 0xDCDCDE)
    public static let listTopSpacing: CGFloat = 11
    public static let listBottomMargin: CGFloat = 10
    public static let rowHeight: CGFloat = 56
    public static let rowIconSize: CGFloat = 32
    public static let rowIconLeading: CGFloat = 21
    public static let rowShortcutFont = NSFont.systemFont(ofSize: 13, weight: .regular)

    // Selección deslizante
    public static let selectionHorizontalInset: CGFloat = 10
    public static let selectionCornerRadius: CGFloat = 12
    public static let selectedRowBackgroundColor = color(hex: 0xDADADC)

    /// Crea un `NSColor` sRGB opaco a partir de un valor hexadecimal `0xRRGGBB`.
    public static func color(hex: UInt32) -> NSColor {
        let red = CGFloat((hex >> 16) & 0xFF) / 255.0
        let green = CGFloat((hex >> 8) & 0xFF) / 255.0
        let blue = CGFloat(hex & 0xFF) / 255.0
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: 1.0)
    }
}
