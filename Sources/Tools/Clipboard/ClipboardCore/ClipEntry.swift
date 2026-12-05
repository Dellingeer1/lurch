import CryptoKit
import Foundation

/// Metadatos persistidos de una imagen PNG guardada en el historial.
public struct ClipImageInfo: Sendable, Equatable, Hashable, Codable {
    public let fileName: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let byteSize: Int
    public let sha256: String

    public init(
        fileName: String,
        pixelWidth: Int,
        pixelHeight: Int,
        byteSize: Int,
        sha256: String
    ) {
        self.fileName = fileName
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.byteSize = byteSize
        self.sha256 = sha256
    }
}

/// Tipo y contenido de una entrada del historial del portapapeles.
public enum ClipKind: Sendable, Equatable {
    case text(String)
    case files([String])
    case image(ClipImageInfo)

    /// Clave usada para detectar duplicados (sección 3.4).
    public var deduplicationKey: ClipDeduplicationKey {
        switch self {
        case .text(let string):
            return .text(string)
        case .files(let paths):
            return .files(paths)
        case .image(let info):
            return .imageSHA256(info.sha256)
        }
    }

    /// Tamaño en bytes UTF-8 del texto (0 para archivos o imágenes).
    public var textByteCount: Int {
        if case .text(let string) = self {
            return string.utf8.count
        }
        return 0
    }

    public var isImage: Bool {
        if case .image = self { return true }
        return false
    }

    public var imageFileName: String? {
        if case .image(let info) = self { return info.fileName }
        return nil
    }
}

extension ClipKind: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case text
        case paths
        case image
    }

    private enum KindType: String, Codable {
        case text
        case files
        case image
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(KindType.self, forKey: .type)
        switch type {
        case .text:
            self = .text(try container.decode(String.self, forKey: .text))
        case .files:
            self = .files(try container.decode([String].self, forKey: .paths))
        case .image:
            self = .image(try container.decode(ClipImageInfo.self, forKey: .image))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let string):
            try container.encode(KindType.text, forKey: .type)
            try container.encode(string, forKey: .text)
        case .files(let paths):
            try container.encode(KindType.files, forKey: .type)
            try container.encode(paths, forKey: .paths)
        case .image(let info):
            try container.encode(KindType.image, forKey: .type)
            try container.encode(info, forKey: .image)
        }
    }
}

/// Clave de igualdad exacta para deduplicar elementos del historial (sección 3.4).
public enum ClipDeduplicationKey: Hashable, Sendable, Equatable {
    case text(String)
    case files([String])
    case imageSHA256(String)
}

/// Utilidades de hash SHA-256 para imágenes PNG.
public enum ClipHashing {
    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    /// Devuelve el SHA-256 en hexadecimal en minúsculas.
    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(64)
        for byte in digest {
            bytes.append(hexDigits[Int(byte >> 4)])
            bytes.append(hexDigits[Int(byte & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// Elemento guardado en el historial del portapapeles (sección 3.3).
public struct ClipEntry: Sendable, Equatable, Identifiable, Codable {
    /// Cantidad máxima de caracteres de un texto que entran en el índice de búsqueda en memoria (sección 7.2).
    public static let maxSearchableCharacters = 10_000

    public let id: UUID
    public let kind: ClipKind
    public let sourceAppBundleID: String?
    public let sourceAppName: String?
    public let firstCopiedAt: Date
    public var lastCopiedAt: Date
    public var copyCount: Int

    /// Texto normalizado (minúsculas y sin tildes) calculado una sola vez y guardado solo en memoria.
    public let normalizedSearchText: String

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case sourceAppBundleID
        case sourceAppName
        case firstCopiedAt
        case lastCopiedAt
        case copyCount
    }

    public init(
        id: UUID = UUID(),
        kind: ClipKind,
        sourceAppBundleID: String? = nil,
        sourceAppName: String? = nil,
        firstCopiedAt: Date,
        lastCopiedAt: Date? = nil,
        copyCount: Int = 1
    ) {
        self.id = id
        self.kind = kind
        self.sourceAppBundleID = sourceAppBundleID
        self.sourceAppName = sourceAppName
        self.firstCopiedAt = firstCopiedAt
        self.lastCopiedAt = lastCopiedAt ?? firstCopiedAt
        self.copyCount = max(1, copyCount)
        self.normalizedSearchText = Self.buildNormalizedSearchText(kind: kind, sourceAppName: sourceAppName)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let kind = try container.decode(ClipKind.self, forKey: .kind)
        let sourceAppBundleID = try container.decodeIfPresent(String.self, forKey: .sourceAppBundleID)
        let sourceAppName = try container.decodeIfPresent(String.self, forKey: .sourceAppName)
        let firstCopiedAt = try container.decode(Date.self, forKey: .firstCopiedAt)
        let lastCopiedAt = try container.decode(Date.self, forKey: .lastCopiedAt)
        let copyCount = try container.decode(Int.self, forKey: .copyCount)

        self.init(
            id: id,
            kind: kind,
            sourceAppBundleID: sourceAppBundleID,
            sourceAppName: sourceAppName,
            firstCopiedAt: firstCopiedAt,
            lastCopiedAt: lastCopiedAt,
            copyCount: copyCount
        )
    }

    public var deduplicationKey: ClipDeduplicationKey {
        kind.deduplicationKey
    }

    public var textByteCount: Int {
        kind.textByteCount
    }

    public var isImage: Bool {
        kind.isImage
    }

    public var imageFileName: String? {
        kind.imageFileName
    }

    /// Normaliza una cadena para búsqueda sin distinción de mayúsculas ni tildes (sección 10).
    public static func normalizeForSearch(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func buildNormalizedSearchText(kind: ClipKind, sourceAppName: String?) -> String {
        var parts: [String] = []
        switch kind {
        case .text(let string):
            let searchablePrefix = String(string.prefix(maxSearchableCharacters))
            parts.append(normalizeForSearch(searchablePrefix))
        case .files(let paths):
            if !paths.isEmpty {
                parts.append(normalizeForSearch(paths.joined(separator: "\n")))
            }
        case .image:
            break
        }
        if let sourceAppName, !sourceAppName.isEmpty {
            parts.append(normalizeForSearch(sourceAppName))
        }
        return parts.joined(separator: "\n")
    }
}
