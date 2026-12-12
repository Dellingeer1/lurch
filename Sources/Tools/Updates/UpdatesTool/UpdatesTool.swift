import AppKit
import Foundation
import os
import Security
import SharedKit
import UpdatesCore

public enum UpdateInstallPhase: Equatable, Sendable {
    case downloading
    case verifying
    case installing
}

public enum UpdateState: Equatable, Sendable {
    case idle(lastChecked: Date?)
    case checking
    case upToDate
    case available(version: String, downloadURL: URL, notesURL: URL?)
    case installing(phase: UpdateInstallPhase)
    case error(message: String, needsAppManagementPermission: Bool)
    case justInstalled(version: String)
}

@MainActor
public final class UpdatesTool {
    public static let defaultFeedURL = URL(
        string: "https://api.github.com/repos/Dellingeer1/lurch/releases/latest"
    )!

    private nonisolated static let session = URLSession(configuration: .ephemeral)

    private enum Keys {
        static let lastSuccessfulCheck = "updates.lastSuccessfulCheck"
        static let justInstalledVersion = "updates.justInstalledVersion"
    }

    private struct AvailableUpdate: Sendable {
        let version: AppVersion
        let downloadURL: URL
        let notesURL: URL?
    }

    private enum InstallError: Error {
        case message(String, needsAppManagementPermission: Bool = false)
    }

    private enum FetchError: Error, Sendable {
        case rateLimited(statusCode: Int, resetDate: Date?)
        case httpStatus(Int)
    }

    public var onStateChange: ((UpdateState) -> Void)?
    public var onRelaunchRequested: (() -> Void)?
    public private(set) var state: UpdateState

    private let logger = Logger(subsystem: logSubsystem, category: "updates")
    private let feedURL: URL
    private let defaults: UserDefaults

    private var isStarted = false
    private var isChecking = false
    private var isInstalling = false
    private var lastErrorWasInstall = false
    private var availableUpdate: AvailableUpdate?
    private var rateLimitedUntil: Date?
    private var wakeObserver: (any NSObjectProtocol)?
    private var pendingAutoCheckTask: Task<Void, Never>?

    public init(feedURL: URL? = nil, defaults: UserDefaults = .standard) {
        self.feedURL = feedURL ?? Self.defaultFeedURL
        self.defaults = defaults

        let currentVersion = Self.installedShortVersion()
        if let justInstalled = defaults.string(forKey: Keys.justInstalledVersion),
           !currentVersion.isEmpty,
           justInstalled == currentVersion {
            self.state = .justInstalled(version: currentVersion)
            defaults.removeObject(forKey: Keys.justInstalledVersion)
            logger.info("Actualizado a la versión \(currentVersion, privacy: .public)")
        } else {
            let lastChecked = defaults.object(forKey: Keys.lastSuccessfulCheck) as? Date
            self.state = .idle(lastChecked: lastChecked)
        }

        scheduleLegacyCleanup()
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleAutoCheck(reason: "despertar")
            }
        }

        logger.info("Revisión automática de actualizaciones activada")
        scheduleAutoCheck(reason: "arranque")
    }

    public func stop() {
        guard isStarted else { return }
        isStarted = false

        pendingAutoCheckTask?.cancel()
        pendingAutoCheckTask = nil

        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }

        logger.info("Revisión automática de actualizaciones detenida")
    }

    public func checkNow() {
        guard !isBusy else { return }
        Task { [weak self] in
            await self?.performManualCheck(installIfAvailable: false)
        }
    }

    public func checkAndInstallNow() {
        guard !isBusy else { return }
        pendingAutoCheckTask?.cancel()
        pendingAutoCheckTask = nil
        Task { [weak self] in
            await self?.performManualCheck(installIfAvailable: true)
        }
    }

    public func installAvailableUpdate() {
        guard !isBusy, availableUpdate != nil else { return }
        Task { [weak self] in
            await self?.performInstall()
        }
    }

    public func retry() {
        guard !isBusy else { return }
        if lastErrorWasInstall, availableUpdate != nil {
            installAvailableUpdate()
        } else {
            checkNow()
        }
    }

    private var isBusy: Bool {
        isChecking || isInstalling
    }

    private var lastSuccessfulCheck: Date? {
        defaults.object(forKey: Keys.lastSuccessfulCheck) as? Date
    }

    private func saveLastSuccessfulCheck(_ date: Date) {
        defaults.set(date, forKey: Keys.lastSuccessfulCheck)
    }

    private func setState(_ newState: UpdateState) {
        guard state != newState else { return }
        state = newState
        onStateChange?(newState)
    }

    private func scheduleLegacyCleanup() {
        guard let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty else {
            return
        }
        let logger = self.logger
        Task.detached(priority: .utility) {
            Self.cleanLegacyArtifacts(bundleID: bundleID, logger: logger)
        }
    }

    private func scheduleAutoCheck(reason: String) {
        pendingAutoCheckTask?.cancel()
        pendingAutoCheckTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(10))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.isStarted else { return }
            await self.performAutoCheck(reason: reason)
        }
    }

    private func performAutoCheck(reason: String) async {
        guard !isBusy else { return }
        let now = Date()
        guard UpdateCheck.shouldAutoCheck(lastSuccessfulCheck: lastSuccessfulCheck, now: now) else {
            logger.info("Revisión automática (\(reason, privacy: .public)) omitida: última revisión reciente")
            return
        }
        if let resetDate = activeRateLimitResetDate(now: now) {
            let resetText = Self.formatRateLimitReset(resetDate, now: now)
            logger.info("Revisión automática (\(reason, privacy: .public)) omitida: límite de GitHub hasta \(resetText, privacy: .public)")
            return
        }

        isChecking = true
        defer { isChecking = false }

        let currentVersion = Self.installedShortVersion()
        logger.info("Iniciando revisión automática de actualizaciones (\(reason, privacy: .public))")

        do {
            let release = try await Self.fetchRelease(from: feedURL, currentVersion: currentVersion)
            let result = UpdateCheck.evaluate(currentVersion: currentVersion, release: release)
            switch result {
            case .available(let version, let downloadURL, let notesURL):
                saveLastSuccessfulCheck(Date())
                availableUpdate = AvailableUpdate(version: version, downloadURL: downloadURL, notesURL: notesURL)
                logger.info("Revisión automática: versión disponible \(version.description, privacy: .public)")
                setState(.available(version: version.description, downloadURL: downloadURL, notesURL: notesURL))
            case .upToDate(let version):
                let checkedAt = Date()
                saveLastSuccessfulCheck(checkedAt)
                availableUpdate = nil
                logger.info("Revisión automática: al día (versión \(version.description, privacy: .public))")
                if case .idle = state {
                    setState(.idle(lastChecked: checkedAt))
                }
            case .invalid(let message):
                logger.error("Revisión automática inválida: \(message, privacy: .public)")
            }
        } catch {
            let errorTime = Date()
            recordRateLimitIfNeeded(from: error, now: errorTime)
            let detail = Self.logDescription(for: error, now: errorTime)
            logger.error("Error en revisión automática: \(detail, privacy: .public)")
        }
    }

    private func performManualCheck(installIfAvailable: Bool) async {
        guard !isBusy else { return }
        let now = Date()
        if let resetDate = activeRateLimitResetDate(now: now) {
            lastErrorWasInstall = false
            let resetText = Self.formatRateLimitReset(resetDate, now: now)
            logger.info("Revisión manual omitida: límite de GitHub hasta \(resetText, privacy: .public)")
            setState(.error(
                message: Self.rateLimitMessage(resetDate: resetDate, now: now),
                needsAppManagementPermission: false
            ))
            return
        }

        isChecking = true
        lastErrorWasInstall = false
        setState(.checking)

        let currentVersion = Self.installedShortVersion()
        logger.info(
            "Iniciando revisión manual de actualizaciones (feed: \(self.feedURL.absoluteString, privacy: .public))"
        )

        var shouldInstall = false
        do {
            let release = try await Self.fetchRelease(from: feedURL, currentVersion: currentVersion)
            let result = UpdateCheck.evaluate(currentVersion: currentVersion, release: release)
            isChecking = false
            switch result {
            case .available(let version, let downloadURL, let notesURL):
                saveLastSuccessfulCheck(Date())
                availableUpdate = AvailableUpdate(version: version, downloadURL: downloadURL, notesURL: notesURL)
                logger.info("Actualización disponible: versión \(version.description, privacy: .public)")
                setState(.available(version: version.description, downloadURL: downloadURL, notesURL: notesURL))
                shouldInstall = installIfAvailable
            case .upToDate(let version):
                saveLastSuccessfulCheck(Date())
                availableUpdate = nil
                logger.info("Sin actualizaciones: estás al día (versión \(version.description, privacy: .public))")
                setState(.upToDate)
            case .invalid(let message):
                logger.error("Revisión manual inválida: \(message, privacy: .public)")
                setState(.error(message: message, needsAppManagementPermission: false))
            }
        } catch {
            isChecking = false
            let errorTime = Date()
            recordRateLimitIfNeeded(from: error, now: errorTime)
            let detail = Self.logDescription(for: error, now: errorTime)
            logger.error("Error al buscar actualizaciones: \(detail, privacy: .public)")
            setState(.error(
                message: Self.userMessage(for: error, now: errorTime),
                needsAppManagementPermission: false
            ))
        }

        if shouldInstall {
            await performInstall()
        }
    }

    private func performInstall() async {
        guard !isBusy, let update = availableUpdate else { return }
        isInstalling = true
        lastErrorWasInstall = true

        var tempDirectory: URL?
        defer {
            isInstalling = false
            if let tempDirectory {
                try? FileManager.default.removeItem(at: tempDirectory)
            }
        }

        let bundleURL = Bundle.main.bundleURL.standardizedFileURL
        let parentURL = bundleURL.deletingLastPathComponent()
        guard bundleURL.pathExtension.lowercased() == "app",
              FileManager.default.isWritableFile(atPath: parentURL.path) else {
            let message = "No se puede actualizar: la carpeta de la app no permite cambios."
            logger.error("Instalación abortada: \(message, privacy: .public) (ruta: \(bundleURL.path, privacy: .public))")
            setState(.error(message: message, needsAppManagementPermission: false))
            return
        }

        guard let expectedBundleID = Bundle.main.bundleIdentifier, !expectedBundleID.isEmpty else {
            let message = "No se pudo leer el identificador de la app instalada."
            logger.error("Instalación abortada: \(message, privacy: .public)")
            setState(.error(message: message, needsAppManagementPermission: false))
            return
        }

        let currentVersion = Self.installedShortVersion()
        let targetVersion = update.version.description

        do {
            let workDir = try FileManager.default.url(
                for: .itemReplacementDirectory,
                in: .userDomainMask,
                appropriateFor: bundleURL,
                create: true
            )
            tempDirectory = workDir

            setState(.installing(phase: .downloading))
            logger.info(
                "Instalando versión \(targetVersion, privacy: .public): descargando desde \(update.downloadURL.absoluteString, privacy: .public)"
            )
            let zipURL = workDir.appendingPathComponent("update.zip")
            try await Self.downloadArchive(from: update.downloadURL, to: zipURL, currentVersion: currentVersion)

            setState(.installing(phase: .verifying))
            logger.info("Instalando versión \(targetVersion, privacy: .public): descomprimiendo archivo")
            let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
            let dittoStatus = try await Self.runProcess(
                executableURL: URL(fileURLWithPath: "/usr/bin/ditto"),
                arguments: ["-x", "-k", zipURL.path, extractDir.path]
            )
            guard dittoStatus == 0 else {
                throw InstallError.message("No se pudo descomprimir la actualización.")
            }

            logger.info("Instalando versión \(targetVersion, privacy: .public): validando bundle")
            let newAppURL = try await Self.validateExtractedBundle(
                in: extractDir,
                expectedBundleID: expectedBundleID,
                expectedVersion: targetVersion
            )

            logger.info("Instalando versión \(targetVersion, privacy: .public): verificando firma")
            let signStatus = await Self.verifyCodeSignature(of: newAppURL)
            guard signStatus == errSecSuccess else {
                logger.error("Validación de firma rechazada (OSStatus \(signStatus))")
                throw InstallError.message("La actualización no está firmada igual que esta app; no se instaló.")
            }

            setState(.installing(phase: .installing))
            logger.info(
                "Instalando versión \(targetVersion, privacy: .public): reemplazando \(bundleURL.path, privacy: .public)"
            )
            try await Self.replaceBundle(at: bundleURL, with: newAppURL)

            try? FileManager.default.removeItem(at: workDir)
            tempDirectory = nil

            defaults.set(targetVersion, forKey: Keys.justInstalledVersion)
            logger.info("Reiniciando Lurch tras instalar versión \(targetVersion, privacy: .public)")

            do {
                try Self.launchRelaunchHelper(
                    pid: ProcessInfo.processInfo.processIdentifier,
                    appPath: bundleURL.path
                )
            } catch {
                defaults.removeObject(forKey: Keys.justInstalledVersion)
                throw InstallError.message("La app se actualizó pero no se pudo reiniciar automáticamente.")
            }

            onRelaunchRequested?()
        } catch let installError as InstallError {
            switch installError {
            case .message(let message, let needsPermission):
                logger.error("Error instalando actualización: \(message, privacy: .public)")
                setState(.error(message: message, needsAppManagementPermission: needsPermission))
            }
        } catch {
            let errorTime = Date()
            let detail = Self.logDescription(for: error, now: errorTime)
            logger.error("Error instalando actualización: \(detail, privacy: .public)")
            setState(.error(
                message: Self.userMessage(for: error, now: errorTime),
                needsAppManagementPermission: false
            ))
        }
    }

    private func activeRateLimitResetDate(now: Date) -> Date? {
        guard let resetDate = rateLimitedUntil else { return nil }
        if now < resetDate {
            return resetDate
        }
        rateLimitedUntil = nil
        return nil
    }

    private func recordRateLimitIfNeeded(from error: Error, now: Date) {
        guard case FetchError.rateLimited(_, let resetDate) = error,
              let resetDate,
              resetDate > now else {
            return
        }
        rateLimitedUntil = resetDate
    }

    private static func formatRateLimitReset(_ date: Date, now: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.timeZone = TimeZone.current
        if Calendar.current.isDate(date, inSameDayAs: now) {
            formatter.setLocalizedDateFormatFromTemplate("HH:mm")
        } else {
            formatter.dateStyle = .short
            formatter.timeStyle = .short
        }
        return formatter.string(from: date)
    }

    private static func rateLimitMessage(resetDate: Date?, now: Date) -> String {
        if let resetDate {
            let formatted = formatRateLimitReset(resetDate, now: now)
            return "GitHub limitó las consultas por un rato. Vuelve a intentarlo a las \(formatted)."
        }
        return "GitHub limitó las consultas por un rato. Vuelve a intentarlo más tarde."
    }

    private static func userMessage(for error: Error, now: Date) -> String {
        switch error {
        case FetchError.rateLimited(_, let resetDate):
            return rateLimitMessage(resetDate: resetDate, now: now)
        case FetchError.httpStatus(let code):
            return "GitHub respondió con un error (código \(code)). Vuelve a intentarlo más tarde."
        case is URLError:
            return "No se pudo conectar con GitHub. Revisa tu conexión."
        case is DecodingError:
            return "La respuesta de GitHub no se pudo leer. Vuelve a intentarlo más tarde."
        default:
            return "No se pudo conectar con GitHub. Revisa tu conexión."
        }
    }

    private static func logDescription(for error: Error, now: Date) -> String {
        switch error {
        case FetchError.rateLimited(let statusCode, let resetDate):
            if let resetDate {
                let formatted = formatRateLimitReset(resetDate, now: now)
                return "límite de GitHub (HTTP \(statusCode)), se renueva a las \(formatted)"
            }
            return "límite de GitHub (HTTP \(statusCode)), sin fecha de renovación"
        case FetchError.httpStatus(let code):
            return "HTTP \(code)"
        case let urlError as URLError:
            return "URLError \(urlError.code.rawValue): \(urlError.localizedDescription)"
        case let decodingError as DecodingError:
            return "JSON inválido: \(describeDecodingError(decodingError))"
        default:
            return error.localizedDescription
        }
    }

    private static func describeDecodingError(_ error: DecodingError) -> String {
        switch error {
        case .keyNotFound(let key, let context):
            return "keyNotFound(\(key.stringValue)): \(context.debugDescription)"
        case .typeMismatch(let type, let context):
            return "typeMismatch(\(type)): \(context.debugDescription)"
        case .valueNotFound(let type, let context):
            return "valueNotFound(\(type)): \(context.debugDescription)"
        case .dataCorrupted(let context):
            return "dataCorrupted: \(context.debugDescription)"
        @unknown default:
            return String(describing: error)
        }
    }

    private static func installedShortVersion() -> String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private nonisolated static func fetchRelease(from url: URL, currentVersion: String) async throws -> ReleaseInfo {
        let data: Data
        if url.isFileURL {
            data = try await Task.detached(priority: .utility) {
                try Data(contentsOf: url)
            }.value
        } else {
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 30
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            let versionLabel = currentVersion.isEmpty ? "0.0.0" : currentVersion
            request.setValue("Lurch/\(versionLabel)", forHTTPHeaderField: "User-Agent")

            let (responseData, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw FetchError.httpStatus(-1)
            }
            guard httpResponse.statusCode == 200 else {
                if let rateLimit = RateLimit.detect(
                    statusCode: httpResponse.statusCode,
                    remaining: httpResponse.value(forHTTPHeaderField: "x-ratelimit-remaining"),
                    reset: httpResponse.value(forHTTPHeaderField: "x-ratelimit-reset"),
                    retryAfter: httpResponse.value(forHTTPHeaderField: "retry-after")
                ) {
                    throw FetchError.rateLimited(
                        statusCode: httpResponse.statusCode,
                        resetDate: rateLimit.resetDate
                    )
                }
                throw FetchError.httpStatus(httpResponse.statusCode)
            }
            data = responseData
        }

        return try JSONDecoder().decode(ReleaseInfo.self, from: data)
    }

    private nonisolated static func downloadArchive(
        from url: URL,
        to destinationURL: URL,
        currentVersion: String
    ) async throws {
        if url.isFileURL {
            try await Task.detached(priority: .utility) {
                try FileManager.default.copyItem(at: url, to: destinationURL)
            }.value
            return
        }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 120
        let versionLabel = currentVersion.isEmpty ? "0.0.0" : currentVersion
        request.setValue("Lurch/\(versionLabel)", forHTTPHeaderField: "User-Agent")

        let (tempFileURL, response) = try await session.download(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            try? FileManager.default.removeItem(at: tempFileURL)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw FetchError.httpStatus(statusCode)
        }

        try await Task.detached(priority: .utility) {
            try FileManager.default.moveItem(at: tempFileURL, to: destinationURL)
        }.value
    }

    private nonisolated static func runProcess(
        executableURL: URL,
        arguments: [String]
    ) async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = executableURL
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }

    private nonisolated static func validateExtractedBundle(
        in directory: URL,
        expectedBundleID: String,
        expectedVersion: String
    ) async throws -> URL {
        try await Task.detached(priority: .utility) {
            let contents = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
            let appBundles = contents.filter { $0.pathExtension.lowercased() == "app" }
            guard appBundles.count == 1, let appURL = appBundles.first else {
                throw InstallError.message("La actualización descargada no contiene una app válida.")
            }

            let infoPlistURL = appURL.appendingPathComponent("Contents/Info.plist")
            guard let plistData = try? Data(contentsOf: infoPlistURL),
                  let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
                throw InstallError.message("No se pudo leer la información de la app descargada.")
            }

            let bundleID = plist["CFBundleIdentifier"] as? String
            guard bundleID == expectedBundleID else {
                throw InstallError.message("La actualización descargada no corresponde a esta app.")
            }

            let shortVersion = plist["CFBundleShortVersionString"] as? String
            guard shortVersion == expectedVersion else {
                throw InstallError.message("La versión descargada no coincide con la anunciada.")
            }

            return appURL
        }.value
    }

    private nonisolated static func verifyCodeSignature(of candidateAppURL: URL) async -> OSStatus {
        await Task.detached(priority: .utility) {
            var selfCode: SecCode?
            let selfStatus = SecCodeCopySelf(SecCSFlags(), &selfCode)
            guard selfStatus == errSecSuccess, let selfCode else {
                return selfStatus
            }

            var selfStaticCode: SecStaticCode?
            let selfStaticStatus = SecCodeCopyStaticCode(selfCode, SecCSFlags(), &selfStaticCode)
            guard selfStaticStatus == errSecSuccess, let selfStaticCode else {
                return selfStaticStatus
            }

            var requirement: SecRequirement?
            let reqStatus = SecCodeCopyDesignatedRequirement(selfStaticCode, SecCSFlags(), &requirement)
            guard reqStatus == errSecSuccess, let requirement else {
                return reqStatus
            }

            var staticCode: SecStaticCode?
            let staticStatus = SecStaticCodeCreateWithPath(candidateAppURL as CFURL, SecCSFlags(), &staticCode)
            guard staticStatus == errSecSuccess, let staticCode else {
                return staticStatus
            }

            let strictValidateFlag = SecCSFlags(rawValue: kSecCSStrictValidate)
            let checkAllArchitecturesFlag = SecCSFlags(rawValue: kSecCSCheckAllArchitectures)
            let checkNestedCodeFlag = SecCSFlags(rawValue: kSecCSCheckNestedCode)
            let flags: SecCSFlags = [strictValidateFlag, checkAllArchitecturesFlag, checkNestedCodeFlag]

            return SecStaticCodeCheckValidity(staticCode, flags, requirement)
        }.value
    }

    private nonisolated static func replaceBundle(at targetURL: URL, with sourceURL: URL) async throws {
        try await Task.detached(priority: .utility) {
            do {
                _ = try FileManager.default.replaceItemAt(targetURL, withItemAt: sourceURL)
            } catch {
                if isPermissionError(error) {
                    throw InstallError.message(
                        "macOS no dejó reemplazar la app. Permite a Lurch en Configuración del Sistema → Privacidad y seguridad → Gestión de apps y vuelve a intentarlo.",
                        needsAppManagementPermission: true
                    )
                }
                throw InstallError.message("No se pudo reemplazar la app: \(error.localizedDescription)")
            }
        }.value
    }

    private nonisolated static func isPermissionError(_ error: Error) -> Bool {
        var current: NSError? = error as NSError
        while let nsError = current {
            if nsError.domain == NSCocoaErrorDomain,
               nsError.code == NSFileWriteNoPermissionError || nsError.code == NSFileReadNoPermissionError {
                return true
            }
            if nsError.domain == NSPOSIXErrorDomain,
               nsError.code == Int(EPERM) || nsError.code == Int(EACCES) {
                return true
            }
            current = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    private nonisolated static func launchRelaunchHelper(pid: Int32, appPath: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"",
            "sh",
            String(pid),
            appPath,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    private nonisolated static func cleanLegacyArtifacts(bundleID: String, logger: Logger) {
        let fileManager = FileManager.default
        var removedCount = 0

        func removeIfPresent(_ url: URL) {
            guard fileManager.fileExists(atPath: url.path) else { return }
            do {
                try fileManager.removeItem(at: url)
                removedCount += 1
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                return
            } catch {
                logger.error("No se pudo borrar \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }

        if let cachesBase = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let cachesDir = cachesBase.appendingPathComponent(bundleID, isDirectory: true)
            removeIfPresent(cachesDir.appendingPathComponent("Cache.db", isDirectory: false))
            removeIfPresent(cachesDir.appendingPathComponent("Cache.db-shm", isDirectory: false))
            removeIfPresent(cachesDir.appendingPathComponent("Cache.db-wal", isDirectory: false))
            removeIfPresent(cachesDir.appendingPathComponent("fsCachedData", isDirectory: true))

            if fileManager.fileExists(atPath: cachesDir.path) {
                if rmdir(cachesDir.path) == 0 {
                    removedCount += 1
                } else {
                    let code = errno
                    if code != ENOENT && code != ENOTEMPTY && code != EEXIST && code != ENOTDIR {
                        let message = String(cString: strerror(code))
                        logger.error("No se pudo borrar \(cachesDir.path, privacy: .public): \(message, privacy: .public)")
                    }
                }
            }
        }

        if let libraryBase = fileManager.urls(for: .libraryDirectory, in: .userDomainMask).first {
            let httpStorageDir = libraryBase
                .appendingPathComponent("HTTPStorages", isDirectory: true)
                .appendingPathComponent(bundleID, isDirectory: true)
            removeIfPresent(httpStorageDir)
        }

        if removedCount > 0 {
            logger.info("Restos de versiones anteriores borrados: \(removedCount)")
        }
    }
}
