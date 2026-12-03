import Foundation

/// Normalización de texto para búsqueda y comparación sin distinción de mayúsculas ni diacríticos.
public enum TextNormalizer {
    /// Convierte el texto a minúsculas y elimina diacríticos.
    public static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Normaliza el texto y lo separa por espacios, omitiendo tokens vacíos.
    public static func tokens(_ text: String) -> [String] {
        normalize(text)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }
}
