import AppKit
import Carbon.HIToolbox
import ClipboardCore
import ImageIO
import os
import SharedKit
import UniformTypeIdentifiers

/// Herramienta de historial del portapapeles: vigilancia, atajo ⌘⇧V, panel 800×526, pegado directo y guardado agrupado.
@MainActor
public final class ClipboardTool: NSObject, NSWindowDelegate {
    private static let hotKeyID: UInt32 = 40
    private static let groupedSaveDelaySeconds: TimeInterval = 1.0
    private static let pasteSimulationDelaySeconds: TimeInterval = 0.05

    public var onOpenSettings: (() -> Void)?

    /// Plazo de conservación actual; cambiarlo recorta el historial al instante si la herramienta está activa.
    public var retention: ClipRetention {
        didSet {
            guard retention != oldValue else { return }
            applyRetentionChange()
        }
    }

    /// Acceso conveniente por cantidad de días (1, 7, 30 o 90) para que `App` no necesite importar `ClipboardCore`.
    public var retentionDays: Int {
        get { retention.rawValue }
        set { retention = ClipRetention(days: newValue) }
    }

    private let logger = Logger(subsystem: logSubsystem, category: "clipboard")
    private let debugMode: Bool
    private let showOnLaunch: Bool
    private let isTestDirectoryMode: Bool
    private let store: ClipStore
    private let ioQueue = DispatchQueue(label: "local.spotlight-light.clipboard.io", qos: .utility)

    private var hasHandledInitialLaunchShow = false
    private var isStarted = false
    private var sessionID: UInt64 = 0
    private var history = ClipHistory()
    private var hasUnsavedChanges = false
    private var saveGeneration: UInt64 = 0
    private var pendingSaveWorkItem: DispatchWorkItem?

    private var hotKey: HotKey?
    private lazy var monitor = PasteboardMonitor()
    private lazy var viewController = ClipboardViewController(store: store)
    private lazy var panel: FloatingPanel = {
        let panel = FloatingPanel(
            width: ClipboardTheme.panelWidth,
            initialHeight: ClipboardTheme.panelHeight
        )
        panel.contentViewController = viewController
        panel.delegate = self
        panel.onKeyDown = { [weak self] event in
            self?.viewController.handleKeyDown(event) ?? false
        }
        return panel
    }()
    private var globalClickMonitor: Any?
    private var lastPanelShowTime: CFAbsoluteTime = 0
    private var bindingsConfigured = false

    public init(
        debugMode: Bool = false,
        showOnLaunch: Bool = false,
        dataDirectory: URL? = nil,
        retentionDays: Int = ClipRetention.defaultRetention.rawValue
    ) {
        self.debugMode = debugMode
        self.showOnLaunch = showOnLaunch
        self.isTestDirectoryMode = (dataDirectory != nil)
        self.store = ClipStore(directoryURL: dataDirectory ?? ClipStore.defaultDirectoryURL())
        self.retention = ClipRetention(days: retentionDays)
        super.init()
    }

    /// Inicia la herramienta: carga el historial, registra ⌘⇧V y arranca el monitor (salvo en modo `--clipboard-dir`).
    /// Idempotente y repetible desde Ajustes.
    public func start() {
        guard !isStarted else { return }
        isStarted = true
        sessionID &+= 1
        configureBindingsIfNeeded()

        let now = Date()
        let loadResult = store.load(now: now)
        if let backupURL = loadResult.corruptedBackupURL {
            logger.error(
                "JSON del historial dañado; renombrado a \(backupURL.lastPathComponent, privacy: .public) e iniciando vacío"
            )
        }
        if loadResult.discardedMissingImageEntryCount > 0 || !loadResult.removedOrphanImageFiles.isEmpty {
            logger.info(
                "Limpieza al cargar: \(loadResult.discardedMissingImageEntryCount) entradas sin PNG descartadas, \(loadResult.removedOrphanImageFiles.count) PNG huérfanos borrados"
            )
        }

        history = ClipHistory(entries: loadResult.entries)
        let pruned = history.prune(retention: retention, now: now)
        if !pruned.isEmpty {
            deleteImagesInBackground(for: pruned)
            scheduleSave()
        } else if loadResult.discardedMissingImageEntryCount > 0 {
            scheduleSave()
        }

        let clipboardHotKey = HotKey(
            keyCode: UInt32(kVK_ANSI_V),
            modifiers: UInt32(cmdKey | shiftKey),
            id: Self.hotKeyID
        ) { [weak self] in
            self?.togglePanel()
        }
        let status = clipboardHotKey.register()
        if status == noErr {
            self.hotKey = clipboardHotKey
            logger.info("Historial del portapapeles activo (\(self.history.count) elementos); ⌘⇧V registrado")
        } else {
            logger.error(
                "Historial del portapapeles activo (\(self.history.count) elementos); no se pudo registrar ⌘⇧V (OSStatus \(status))"
            )
        }

        if isTestDirectoryMode {
            logger.info("Modo de prueba (--clipboard-dir): vigilancia y escritura en el portapapeles desactivadas")
        } else {
            monitor.start()
        }

        if showOnLaunch && !hasHandledInitialLaunchShow {
            hasHandledInitialLaunchShow = true
            showPanel()
        }
    }

    /// Detiene la herramienta: oculta el panel, quita atajo/timer/monitores, guarda al instante y libera memoria.
    /// Idempotente y repetible desde Ajustes.
    public func stop() {
        guard isStarted else { return }
        isStarted = false
        sessionID &+= 1

        hidePanel(reason: "stop")
        removeGlobalClickMonitor()

        hotKey?.unregister()
        hotKey = nil

        monitor.stop()
        flushPendingSaveSynchronously()

        history = ClipHistory()
        viewController.releaseMemory()
        logger.info("Historial del portapapeles apagado")
    }

    /// Muestra el panel del historial en la pantalla del cursor, revisando el portapapeles y vencimientos al instante.
    public func showPanel() {
        guard isStarted else { return }

        if !isTestDirectoryMode {
            monitor.checkNow()
        }

        let now = Date()
        let pruned = history.prune(retention: retention, now: now)
        if !pruned.isEmpty {
            deleteImagesInBackground(for: pruned)
            scheduleSave()
        }

        viewController.resetForPresentation(entries: history.entries, now: now)
        panel.positionOnActiveScreen(height: ClipboardTheme.panelHeight)
        lastPanelShowTime = CFAbsoluteTimeGetCurrent()
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        viewController.focusSearchField()
        installGlobalClickMonitor()

        if debugMode {
            logger.info("Panel del portapapeles mostrado (\(self.history.count) elementos)")
        }
    }

    /// Borra el historial en memoria y en disco (`history.json` e `images/`), incluso si la herramienta está detenida.
    public func clearHistory() {
        sessionID &+= 1
        saveGeneration &+= 1
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        hasUnsavedChanges = false

        _ = history.removeAll()
        let storeRef = store
        ioQueue.sync { @Sendable in
            try? storeRef.clearAll()
        }

        viewController.releaseMemory()
        if panel.isVisible {
            viewController.updateEntries([], totalHistoryCount: 0, preferredSelectionIndex: nil, now: Date())
        }
        logger.info("Historial del portapapeles borrado")
    }

    public func windowDidResignKey(_ notification: Notification) {
        // Igual que SearchTool: ignora resignKey espurio en los primeros 0,25 s tras mostrar.
        guard CFAbsoluteTimeGetCurrent() - lastPanelShowTime >= 0.25 else { return }
        hidePanel(reason: "windowDidResignKey")
    }

    // MARK: - Panel y bindings

    private func configureBindingsIfNeeded() {
        guard !bindingsConfigured else { return }
        bindingsConfigured = true

        monitor.onEvent = { [weak self] event in
            self?.handlePasteboardEvent(event)
        }

        viewController.onQueryChange = { [weak self] query in
            self?.applyFilter(query: query, preferredSelectionIndex: 0)
        }
        viewController.onPaste = { [weak self] entry in
            self?.activateEntry(entry, shouldPaste: true)
        }
        viewController.onCopyOnly = { [weak self] entry in
            self?.activateEntry(entry, shouldPaste: false)
        }
        viewController.onDelete = { [weak self] entry, index in
            self?.deleteEntry(entry, atVisibleIndex: index)
        }
        viewController.onOpenSettings = { [weak self] in
            self?.hidePanel(reason: "settings")
            self?.onOpenSettings?()
        }
        viewController.onEscape = { [weak self] in
            self?.hidePanel(reason: "escape")
        }
        viewController.onClearAll = { [weak self] in
            self?.clearHistory()
        }
    }

    private func togglePanel() {
        if panel.isVisible {
            hidePanel(reason: "toggle")
        } else {
            showPanel()
        }
    }

    private func hidePanel(reason: String) {
        removeGlobalClickMonitor()
        viewController.clearTransientState()
        guard panel.isVisible else { return }
        if debugMode {
            logger.info("Panel del portapapeles ocultado (\(reason, privacy: .public))")
        }
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
    }

    private func applyFilter(query: String, preferredSelectionIndex: Int?) {
        let filtered = history.filter(query: query)
        viewController.updateEntries(
            filtered,
            totalHistoryCount: history.count,
            preferredSelectionIndex: preferredSelectionIndex,
            now: Date()
        )
    }

    private func applyRetentionChange() {
        guard isStarted else { return }
        let now = Date()
        let removed = history.prune(retention: retention, now: now)
        guard !removed.isEmpty else { return }
        deleteImagesInBackground(for: removed)
        scheduleSave()
        if panel.isVisible {
            applyFilter(query: viewController.activeQuery, preferredSelectionIndex: 0)
        }
    }

    // MARK: - Captura del portapapeles

    private func handlePasteboardEvent(_ event: PasteboardEvent) {
        guard isStarted, !isTestDirectoryMode else { return }

        switch event.decision {
        case .ignore(let reason):
            logIgnored(reason: reason, readMs: event.readDurationMilliseconds)

        case .capture(.files(let paths)):
            let now = Date()
            let entry = ClipEntry(
                kind: .files(paths),
                sourceAppBundleID: event.snapshot.sourceAppBundleID,
                sourceAppName: event.snapshot.sourceAppName,
                firstCopiedAt: now
            )
            let result = history.add(entry, retention: retention, now: now)
            finishCaptureMutation(
                removed: result.removed,
                wasDuplicate: result.wasDuplicate,
                kindLabel: "files",
                sizeLabel: "\(paths.count) rutas",
                elapsedMs: event.readDurationMilliseconds
            )

        case .capture(.text(let text)):
            let now = Date()
            let entry = ClipEntry(
                kind: .text(text),
                sourceAppBundleID: event.snapshot.sourceAppBundleID,
                sourceAppName: event.snapshot.sourceAppName,
                firstCopiedAt: now
            )
            let result = history.add(entry, retention: retention, now: now)
            finishCaptureMutation(
                removed: result.removed,
                wasDuplicate: result.wasDuplicate,
                kindLabel: "text",
                sizeLabel: "\(text.utf8.count) B",
                elapsedMs: event.readDurationMilliseconds
            )

        case .capture(.image):
            guard let rawData = event.rawImageData, let format = event.imageFormat else { return }
            processCapturedImage(
                rawData: rawData,
                format: format,
                bundleID: event.snapshot.sourceAppBundleID,
                appName: event.snapshot.sourceAppName,
                capturedAt: Date(),
                startedAt: CFAbsoluteTimeGetCurrent() - (event.readDurationMilliseconds / 1_000)
            )
        }
    }

    private func finishCaptureMutation(
        removed: [ClipEntry],
        wasDuplicate: Bool,
        kindLabel: String,
        sizeLabel: String,
        elapsedMs: Double
    ) {
        if !removed.isEmpty {
            deleteImagesInBackground(for: removed)
        }
        scheduleSave()
        if panel.isVisible {
            applyFilter(query: viewController.activeQuery, preferredSelectionIndex: 0)
        }
        if debugMode {
            let dupText = wasDuplicate ? "duplicado promovido" : "nueva"
            let msFormatted = String(format: "%.2f", elapsedMs)
            logger.info(
                "Copia guardada (\(dupText, privacy: .public)): tipo=\(kindLabel, privacy: .public), tamaño=\(sizeLabel, privacy: .public), \(msFormatted, privacy: .public) ms"
            )
        }
    }

    private func processCapturedImage(
        rawData: Data,
        format: PasteboardImageFormat,
        bundleID: String?,
        appName: String?,
        capturedAt: Date,
        startedAt: CFAbsoluteTime
    ) {
        let capturedSession = sessionID
        let storeRef = store

        // Conversión TIFF→PNG, dimensiones y SHA-256 fuera del hilo principal (secciones 2, 3.2 y 9).
        ioQueue.async { [weak self] in
            guard let processed = Self.preparePNGImage(from: rawData, format: format) else {
                return
            }

            Task { @MainActor [weak self] in
                guard let self, self.isStarted, self.sessionID == capturedSession else { return }

                // Si ya existe por SHA-256, solo promover sin escribir otro PNG en disco.
                if let existing = self.history.existingEntry(matching: .imageSHA256(processed.sha256)) {
                    let result = self.history.add(
                        ClipEntry(
                            id: existing.id,
                            kind: existing.kind,
                            sourceAppBundleID: bundleID,
                            sourceAppName: appName,
                            firstCopiedAt: capturedAt
                        ),
                        retention: self.retention,
                        now: capturedAt
                    )
                    let elapsedMs = (CFAbsoluteTimeGetCurrent() - startedAt) * 1_000
                    self.finishCaptureMutation(
                        removed: result.removed,
                        wasDuplicate: true,
                        kindLabel: "image",
                        sizeLabel: "\(processed.pixelWidth)x\(processed.pixelHeight) (\(processed.pngData.count) B)",
                        elapsedMs: elapsedMs
                    )
                    return
                }

                // Nueva imagen: escribir PNG en disco antes de agregarla al historial.
                let newEntryID = UUID()
                let fileName = storeRef.imageFileName(for: newEntryID)
                let pngData = processed.pngData

                self.ioQueue.async { [weak self] in
                    do {
                        try storeRef.saveImage(data: pngData, fileName: fileName)
                    } catch {
                        Task { @MainActor [weak self] in
                            self?.logger.error("Error al escribir imagen PNG en disco: \(error.localizedDescription, privacy: .public)")
                        }
                        return
                    }

                    Task { @MainActor [weak self] in
                        guard let self else {
                            storeRef.deleteImage(fileName: fileName)
                            return
                        }
                        // Si la herramienta se detuvo o vació mientras escribíamos el PNG, borrarlo para no dejar huérfanos.
                        guard self.isStarted, self.sessionID == capturedSession else {
                            self.ioQueue.async { storeRef.deleteImage(fileName: fileName) }
                            return
                        }

                        // Doble comprobación por si llegó un duplicado concurrente mientras se escribía.
                        if let existing = self.history.existingEntry(matching: .imageSHA256(processed.sha256)) {
                            self.ioQueue.async { storeRef.deleteImage(fileName: fileName) }
                            let result = self.history.add(
                                ClipEntry(
                                    id: existing.id,
                                    kind: existing.kind,
                                    sourceAppBundleID: bundleID,
                                    sourceAppName: appName,
                                    firstCopiedAt: capturedAt
                                ),
                                retention: self.retention,
                                now: capturedAt
                            )
                            let elapsedMs = (CFAbsoluteTimeGetCurrent() - startedAt) * 1_000
                            self.finishCaptureMutation(
                                removed: result.removed,
                                wasDuplicate: true,
                                kindLabel: "image",
                                sizeLabel: "\(processed.pixelWidth)x\(processed.pixelHeight) (\(pngData.count) B)",
                                elapsedMs: elapsedMs
                            )
                            return
                        }

                        let info = ClipImageInfo(
                            fileName: fileName,
                            pixelWidth: processed.pixelWidth,
                            pixelHeight: processed.pixelHeight,
                            byteSize: pngData.count,
                            sha256: processed.sha256
                        )
                        let entry = ClipEntry(
                            id: newEntryID,
                            kind: .image(info),
                            sourceAppBundleID: bundleID,
                            sourceAppName: appName,
                            firstCopiedAt: capturedAt
                        )
                        let result = self.history.add(entry, retention: self.retention, now: capturedAt)
                        let elapsedMs = (CFAbsoluteTimeGetCurrent() - startedAt) * 1_000
                        self.finishCaptureMutation(
                            removed: result.removed,
                            wasDuplicate: result.wasDuplicate,
                            kindLabel: "image",
                            sizeLabel: "\(processed.pixelWidth)x\(processed.pixelHeight) (\(pngData.count) B)",
                            elapsedMs: elapsedMs
                        )
                    }
                }
            }
        }
    }

    private struct PreparedPNG: Sendable {
        let pngData: Data
        let pixelWidth: Int
        let pixelHeight: Int
        let sha256: String
    }

    private nonisolated static func preparePNGImage(
        from rawData: Data,
        format: PasteboardImageFormat
    ) -> PreparedPNG? {
        let pngData: Data
        switch format {
        case .png:
            pngData = rawData
        case .tiff:
            guard let source = CGImageSourceCreateWithData(rawData as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                return nil
            }
            let mutableData = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                mutableData,
                UTType.png.identifier as CFString,
                1,
                nil
            ) else {
                return nil
            }
            CGImageDestinationAddImage(destination, cgImage, nil)
            guard CGImageDestinationFinalize(destination) else {
                return nil
            }
            pngData = mutableData as Data
        }

        guard let pngSource = CGImageSourceCreateWithData(pngData as CFData, nil) else {
            return nil
        }
        var width = 0
        var height = 0
        if let properties = CGImageSourceCopyPropertiesAtIndex(pngSource, 0, nil) as? [CFString: Any] {
            width = (properties[kCGImagePropertyPixelWidth] as? Int) ?? 0
            height = (properties[kCGImagePropertyPixelHeight] as? Int) ?? 0
        }
        if width <= 0 || height <= 0, let cgImage = CGImageSourceCreateImageAtIndex(pngSource, 0, nil) {
            width = cgImage.width
            height = cgImage.height
        }
        guard width > 0, height > 0 else {
            return nil
        }

        let sha256 = ClipHashing.sha256Hex(of: pngData)
        return PreparedPNG(pngData: pngData, pixelWidth: width, pixelHeight: height, sha256: sha256)
    }

    // MARK: - Pegar, copiar y borrar (secciones 6 y 7.2)

    private func activateEntry(_ entry: ClipEntry, shouldPaste: Bool) {
        hidePanel(reason: shouldPaste ? "paste" : "copy")

        let kindLabel = Self.describeKind(entry.kind)
        let sizeLabel = Self.describeSize(entry.kind)

        // Modo de prueba (--clipboard-dir): nunca leer ni escribir el portapapeles ni simular ⌘V (sección 10.1).
        if isTestDirectoryMode {
            let action = shouldPaste ? "pegaría" : "copiaría"
            logger.info(
                "Modo de prueba (--clipboard-dir): se \(action, privacy: .public) tipo=\(kindLabel, privacy: .public), tamaño=\(sizeLabel, privacy: .public)"
            )
            return
        }

        let pasteboard = NSPasteboard.general
        switch entry.kind {
        case .text(let text):
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)

        case .files(let paths):
            let existingURLs = paths
                .filter { FileManager.default.fileExists(atPath: $0) }
                .map { NSURL(fileURLWithPath: $0) }
            guard !existingURLs.isEmpty else {
                NSSound.beep()
                logger.info("No se pegaron archivos: ninguna de las \(paths.count) rutas existe ya")
                return
            }
            pasteboard.clearContents()
            pasteboard.writeObjects(existingURLs)

        case .image(let info):
            guard let pngData = try? store.loadImageData(fileName: info.fileName) else {
                NSSound.beep()
                logger.error("No se pudo leer el PNG al pegar una imagen del historial")
                return
            }
            let tiffData = NSImage(data: pngData)?.tiffRepresentation
            pasteboard.clearContents()
            pasteboard.setData(pngData, forType: .png)
            if let tiffData {
                pasteboard.setData(tiffData, forType: .tiff)
            }
        }

        // Anotar el changeCount resultante y subir la entrada al primer lugar como una copia más.
        monitor.markIgnoredChangeCount(pasteboard.changeCount)
        if let promoted = history.promote(id: entry.id, at: Date(), retention: retention) {
            if !promoted.removed.isEmpty {
                deleteImagesInBackground(for: promoted.removed)
            }
            scheduleSave()
        }

        guard shouldPaste else {
            if debugMode {
                logger.info("Elemento copiado sin pegar (⌘↩): tipo=\(kindLabel, privacy: .public), tamaño=\(sizeLabel, privacy: .public)")
            }
            return
        }

        guard AccessibilityPermission.isTrusted else {
            logger.info("Sin permiso de Accesibilidad: elemento copiado sin enviar ⌘V")
            AccessibilityPermission.requestIfNeeded()
            return
        }

        // Enviar ⌘V 50 ms después mediante una tarea de una sola vez (sección 6, paso 4).
        let selfBundleID = Bundle.main.bundleIdentifier ?? logSubsystem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pasteSimulationDelaySeconds) { [weak self] in
            let frontApp = NSWorkspace.shared.frontmostApplication
            let targetBundle = frontApp?.bundleIdentifier ?? ""
            let targetName = frontApp?.localizedName ?? "desconocida"

            guard targetBundle != selfBundleID else {
                if self?.debugMode == true {
                    self?.logger.info(
                        "Pegado omitido (app activa es Spotlight Light): tipo=\(kindLabel, privacy: .public), ⌘V=false"
                    )
                }
                return
            }

            let sent = Self.postCommandV()
            if self?.debugMode == true {
                self?.logger.info(
                    "Pegado completado: tipo=\(kindLabel, privacy: .public), ⌘V=\(sent), destino=\(targetName, privacy: .public)"
                )
            }
        }
    }

    private func deleteEntry(_ entry: ClipEntry, atVisibleIndex visibleIndex: Int) {
        guard let removed = history.remove(id: entry.id) else { return }
        if let fileName = removed.imageFileName {
            viewController.removeCachedThumbnail(forFileName: fileName)
        }
        deleteImagesInBackground(for: [removed])
        scheduleSave()
        applyFilter(query: viewController.activeQuery, preferredSelectionIndex: visibleIndex)
    }

    private static func postCommandV() -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(
                keyboardEventSource: source,
                virtualKey: CGKeyCode(kVK_ANSI_V),
                keyDown: true
              ),
              let keyUp = CGEvent(
                keyboardEventSource: source,
                virtualKey: CGKeyCode(kVK_ANSI_V),
                keyDown: false
              ) else {
            return false
        }
        // Flags estrictamente .maskCommand para no arrastrar ⇧ ni otras teclas activas (sección 6).
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }

    // MARK: - Guardado agrupado y limpieza de PNG

    private func scheduleSave() {
        hasUnsavedChanges = true
        saveGeneration &+= 1
        pendingSaveWorkItem?.cancel()

        let generation = saveGeneration
        let entriesSnapshot = history.entries
        let storeRef = store
        let loggerRef = logger
        // `@Sendable` explícito: `DispatchWorkItem` no marca su bloque como `@Sendable`, así que sin esto el
        // cierre hereda el aislamiento `@MainActor` y Swift 6 detiene la app al ejecutarlo en `ioQueue`.
        let workItem = DispatchWorkItem { @Sendable [weak self] in
            do {
                try storeRef.save(entries: entriesSnapshot)
            } catch {
                loggerRef.error("Error al guardar history.json: \(error.localizedDescription, privacy: .public)")
            }
            Task { @MainActor [weak self] in
                guard let self, self.saveGeneration == generation else { return }
                self.hasUnsavedChanges = false
                self.pendingSaveWorkItem = nil
            }
        }
        pendingSaveWorkItem = workItem
        ioQueue.asyncAfter(deadline: .now() + Self.groupedSaveDelaySeconds, execute: workItem)
    }

    private func flushPendingSaveSynchronously() {
        let hadPending = (pendingSaveWorkItem != nil) || hasUnsavedChanges
        saveGeneration &+= 1
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        hasUnsavedChanges = false

        guard hadPending else { return }
        let entriesSnapshot = history.entries
        let storeRef = store
        let loggerRef = logger
        ioQueue.sync { @Sendable in
            do {
                try storeRef.save(entries: entriesSnapshot)
            } catch {
                loggerRef.error("Error al guardar history.json al detener: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func deleteImagesInBackground(for entries: [ClipEntry]) {
        let fileNames = entries.compactMap(\.imageFileName)
        guard !fileNames.isEmpty else { return }
        for fileName in fileNames {
            viewController.removeCachedThumbnail(forFileName: fileName)
        }
        let storeRef = store
        ioQueue.async {
            for fileName in fileNames {
                storeRef.deleteImage(fileName: fileName)
            }
        }
    }

    // MARK: - Monitor global de clics y logs

    private func installGlobalClickMonitor() {
        removeGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hidePanel(reason: "globalClick")
            }
        }
    }

    private func removeGlobalClickMonitor() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
    }

    private func logIgnored(reason: ClipIgnoreReason, readMs: Double) {
        switch reason {
        case .textTooLarge(let byteCount):
            // Sección 3.1: texto > 512 KB siempre registra su tamaño en el log.
            logger.info("Copia ignorada: texto supera el límite de 512 KB (\(byteCount) B)")
        case .imageTooLarge(let byteCount):
            if debugMode {
                let msFormatted = String(format: "%.2f", readMs)
                logger.info("Copia ignorada: imagen supera 50 MB (\(byteCount) B), \(msFormatted, privacy: .public) ms")
            }
        case .privatePasteboardType(let typeName):
            if debugMode {
                let msFormatted = String(format: "%.2f", readMs)
                logger.info("Copia ignorada: tipo privado (\(typeName, privacy: .public)), \(msFormatted, privacy: .public) ms")
            }
        case .excludedApp(let bundleID):
            if debugMode {
                let msFormatted = String(format: "%.2f", readMs)
                logger.info("Copia ignorada: app excluida (\(bundleID, privacy: .public)), \(msFormatted, privacy: .public) ms")
            }
        case .emptyContent:
            if debugMode {
                let msFormatted = String(format: "%.2f", readMs)
                logger.info("Copia ignorada: contenido vacío, \(msFormatted, privacy: .public) ms")
            }
        }
    }

    private static func describeKind(_ kind: ClipKind) -> String {
        switch kind {
        case .text: return "text"
        case .files: return "files"
        case .image: return "image"
        }
    }

    private static func describeSize(_ kind: ClipKind) -> String {
        switch kind {
        case .text(let text): return "\(text.utf8.count) B"
        case .files(let paths): return "\(paths.count) rutas"
        case .image(let info): return "\(info.pixelWidth)x\(info.pixelHeight) (\(info.byteSize) B)"
        }
    }
}
