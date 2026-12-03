import ApplicationServices

/// Consulta y solicitud del permiso de Accesibilidad de macOS (sección 7 de docs/WINDOWS.md).
/// El estado nunca se guarda en caché: al concederse funciona sin reiniciar la app.
public enum AccessibilityPermission {
    /// Indica si el proceso tiene permiso de Accesibilidad activo en este momento.
    public static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Solicita el permiso de Accesibilidad mostrando el diálogo del sistema que lleva a Configuración del Sistema.
    /// Devuelve `true` si el proceso ya cuenta con el permiso.
    @discardableResult
    public static func requestIfNeeded() -> Bool {
        // Valor de kAXTrustedCheckOptionPrompt sin acceder a la variable global mutable de C en Swift 6.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}
