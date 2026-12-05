import AppKit
import ClipboardCore
import Foundation

/// Formato crudo de imagen leído desde `NSPasteboard`.
enum PasteboardImageFormat: Sendable {
    case png
    case tiff
}

/// Evento emitido en el hilo principal cuando cambia el portapapeles y se evaluó la política de captura.
struct PasteboardEvent: Sendable {
    let snapshot: PasteboardSnapshot
    let decision: ClipCaptureDecision
    let rawImageData: Data?
    let imageFormat: PasteboardImageFormat?
    let readDurationMilliseconds: Double
}

/// Vigila `NSPasteboard.general.changeCount` cada 0,5 s (con tolerancia de 0,25 s) en el run loop principal,
/// pausando cuando la pantalla duerme o cambia la sesión de usuario (sección 2 de docs/CLIPBOARD.md).
@MainActor
final class PasteboardMonitor {
    private static let pollInterval: TimeInterval = 0.5
    private static let pollTolerance: TimeInterval = 0.25

    var onEvent: ((PasteboardEvent) -> Void)?

    private var timer: Timer?
    private var lastChangeCount: Int?
    private var isRunning = false
    private var isScreenAsleep = false
    private var isSessionResigned = false
    private var workspaceObservers: [NSObjectProtocol] = []

    /// Inicia la vigilancia: registra pausas por reposo/sesión, arranca el timer y revisa al instante.
    func start() {
        guard !isRunning else { return }
        isRunning = true
        isScreenAsleep = false
        isSessionResigned = false
        installWorkspaceObservers()
        startTimerIfActive()
        checkNow()
    }

    /// Detiene el timer y quita los observadores del sistema.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        stopTimer()
        removeWorkspaceObservers()
    }

    /// Anota el `changeCount` producido por un pegado nuestro para no volver a capturarlo (sección 3.1).
    func markIgnoredChangeCount(_ changeCount: Int) {
        lastChangeCount = changeCount
    }

    /// Revisa el portapapeles al instante si el `changeCount` cambió desde la última lectura.
    func checkNow() {
        guard isRunning else { return }
        poll()
    }

    private func poll() {
        // Camino rápido en reposo: una sola lectura y comparación de entero, sin reservar memoria.
        let current = NSPasteboard.general.changeCount
        if lastChangeCount == current {
            return
        }
        lastChangeCount = current
        readCurrentPasteboard()
    }

    private func readCurrentPasteboard() {
        let startTime = CFAbsoluteTimeGetCurrent()
        let pasteboard = NSPasteboard.general
        let rawTypes = pasteboard.types ?? []
        var typeSet = Set<String>()
        typeSet.reserveCapacity(rawTypes.count)
        for type in rawTypes {
            typeSet.insert(type.rawValue)
        }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier
        let appName = frontApp?.localizedName

        // 1. Prechequeo de privacidad/app excluida sin leer ningún dato del portapapeles.
        if let ignoreReason = ClipCapturePolicy.precheckIgnoreReason(
            pasteboardTypes: typeSet,
            sourceAppBundleID: bundleID
        ) {
            let snapshot = PasteboardSnapshot(
                pasteboardTypes: typeSet,
                sourceAppBundleID: bundleID,
                sourceAppName: appName
            )
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1_000
            onEvent?(
                PasteboardEvent(
                    snapshot: snapshot,
                    decision: .ignore(ignoreReason),
                    rawImageData: nil,
                    imageFormat: nil,
                    readDurationMilliseconds: elapsedMs
                )
            )
            return
        }

        // 2. Archivos (URLs de archivo).
        let fileURLs = (pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        let filePaths = fileURLs.map(\.path).filter { !$0.isEmpty }

        // 3. Texto plano (solo si no hubo archivos).
        let text: String? = filePaths.isEmpty ? pasteboard.string(forType: .string) : nil
        let hasValidText = text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false

        // 4. Imagen (.png o .tiff) SOLO si no hubo ni archivos ni texto válido (sección 3.2).
        var rawImageData: Data?
        var imageFormat: PasteboardImageFormat?
        if filePaths.isEmpty && !hasValidText {
            if typeSet.contains(NSPasteboard.PasteboardType.png.rawValue),
               let pngData = pasteboard.data(forType: .png) {
                rawImageData = pngData
                imageFormat = .png
            } else if typeSet.contains(NSPasteboard.PasteboardType.tiff.rawValue),
                      let tiffData = pasteboard.data(forType: .tiff) {
                rawImageData = tiffData
                imageFormat = .tiff
            }
        }

        let snapshot = PasteboardSnapshot(
            pasteboardTypes: typeSet,
            text: text,
            filePaths: filePaths,
            imageByteCount: rawImageData?.count,
            sourceAppBundleID: bundleID,
            sourceAppName: appName
        )
        let decision = ClipCapturePolicy.evaluate(snapshot)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1_000

        onEvent?(
            PasteboardEvent(
                snapshot: snapshot,
                decision: decision,
                rawImageData: rawImageData,
                imageFormat: imageFormat,
                readDurationMilliseconds: elapsedMs
            )
        )
    }

    private func startTimerIfActive() {
        guard isRunning, !isScreenAsleep, !isSessionResigned, timer == nil else { return }
        let newTimer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.poll()
            }
        }
        newTimer.tolerance = Self.pollTolerance
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func installWorkspaceObservers() {
        removeWorkspaceObservers()
        let center = NSWorkspace.shared.notificationCenter

        let sleepObserver = center.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isScreenAsleep = true
                self?.stopTimer()
            }
        }

        let wakeObserver = center.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isScreenAsleep = false
                self.startTimerIfActive()
                if !self.isSessionResigned {
                    self.checkNow()
                }
            }
        }

        let resignObserver = center.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isSessionResigned = true
                self?.stopTimer()
            }
        }

        let activeObserver = center.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isSessionResigned = false
                self.startTimerIfActive()
                if !self.isScreenAsleep {
                    self.checkNow()
                }
            }
        }

        workspaceObservers = [sleepObserver, wakeObserver, resignObserver, activeObserver]
    }

    private func removeWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }
}
