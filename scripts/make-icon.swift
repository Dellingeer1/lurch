#!/usr/bin/env swift
// Genera el ícono de la app a partir de Resources/AppIcon.svg (la fuente del diseño).
// Produce build/AppIcon.iconset/, Resources/AppIcon.icns (con iconutil) y build/AppIcon-preview.png.
// Uso: swift scripts/make-icon.swift   (desde la raíz del repositorio)
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let svgURL = root.appendingPathComponent("Resources/AppIcon.svg")
let iconsetURL = root.appendingPathComponent("build/AppIcon.iconset")
let icnsURL = root.appendingPathComponent("Resources/AppIcon.icns")
let previewURL = root.appendingPathComponent("build/AppIcon-preview.png")

guard let svg = NSImage(contentsOf: svgURL) else {
    FileHandle.standardError.write("No se pudo leer \(svgURL.path)\n".data(using: .utf8)!)
    exit(1)
}

/// Dibuja el SVG en un bitmap cuadrado de `pixels` px con transparencia y lo guarda como PNG.
func renderPNG(pixels: Int, to url: URL) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { throw CocoaError(.fileWriteUnknown) }
    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    svg.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try data.write(to: url)
}

let fileManager = FileManager.default
try? fileManager.removeItem(at: iconsetURL)
try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

// Tamaños que pide iconutil: 16, 32, 128, 256 y 512 pt, cada uno en @1x y @2x.
for points in [16, 32, 128, 256, 512] {
    try renderPNG(pixels: points, to: iconsetURL.appendingPathComponent("icon_\(points)x\(points).png"))
    try renderPNG(pixels: points * 2, to: iconsetURL.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
try renderPNG(pixels: 1024, to: previewURL)

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", "-o", icnsURL.path, iconsetURL.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil falló (código \(iconutil.terminationStatus))\n".data(using: .utf8)!)
    exit(1)
}

print("Generado: \(icnsURL.path)")
print("Vista previa: \(previewURL.path)")
