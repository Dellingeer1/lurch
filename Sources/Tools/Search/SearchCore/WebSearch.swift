import Foundation

public enum WebSearchProvider: String, Sendable, Equatable {
    case google
    case claude

    public var candidatePath: String {
        "lurch-web:\(rawValue)"
    }

    var baseURLString: String {
        switch self {
        case .google:
            return "https://www.google.com/search?q="
        case .claude:
            return "https://claude.ai/new?q="
        }
    }
}

public final class WebSearchRequest: Sendable, Equatable {
    public let provider: WebSearchProvider
    public let query: String
    public let url: URL

    public init(provider: WebSearchProvider, query: String, url: URL) {
        self.provider = provider
        self.query = query
        self.url = url
    }

    public static func == (lhs: WebSearchRequest, rhs: WebSearchRequest) -> Bool {
        lhs.provider == rhs.provider && lhs.query == rhs.query && lhs.url == rhs.url
    }

    public var title: String {
        WebSearch.title(for: provider, query: query)
    }

    public var candidatePath: String {
        provider.candidatePath
    }
}

public enum WebSearch {
    private static let hexDigits: [UInt8] = Array("0123456789ABCDEF".utf8)

    public static func parse(_ rawQuery: String) -> WebSearchRequest? {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let separatorIndex = trimmed.firstIndex(where: \.isWhitespace) else {
            return nil
        }

        let keyword = trimmed[..<separatorIndex].lowercased()
        let provider: WebSearchProvider
        switch keyword {
        case "g":
            provider = .google
        case "c":
            provider = .claude
        default:
            return nil
        }

        let remainder = trimmed[separatorIndex...]
        guard let queryStart = remainder.firstIndex(where: { !$0.isWhitespace }) else {
            return nil
        }

        let text = String(remainder[queryStart...])
        let encoded = encodeQueryValue(text)
        guard let url = URL(string: provider.baseURLString + encoded) else {
            return nil
        }

        return WebSearchRequest(provider: provider, query: text, url: url)
    }

    public static func encodeQueryValue(_ value: String) -> String {
        var encoded: [UInt8] = []
        encoded.reserveCapacity(value.utf8.count)

        for byte in value.utf8 {
            if isUnreserved(byte) {
                encoded.append(byte)
            } else {
                encoded.append(0x25)
                encoded.append(hexDigits[Int(byte >> 4)])
                encoded.append(hexDigits[Int(byte & 0x0F)])
            }
        }

        return String(decoding: encoded, as: UTF8.self)
    }

    public static func title(for provider: WebSearchProvider, query: String) -> String {
        switch provider {
        case .google:
            return "Buscar en Google «\(query)»"
        case .claude:
            return "Preguntar a Claude «\(query)»"
        }
    }

    public static func candidate(for request: WebSearchRequest) -> SearchCandidate {
        SearchCandidate(
            name: request.title,
            fsName: request.title,
            path: request.candidatePath,
            isApp: false,
            webSearch: request
        )
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x41...0x5A,
             0x61...0x7A,
             0x30...0x39,
             0x2D,
             0x2E,
             0x5F,
             0x7E:
            return true
        default:
            return false
        }
    }
}
