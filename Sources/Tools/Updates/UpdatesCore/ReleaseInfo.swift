import Foundation

public struct ReleaseAsset: Decodable, Equatable, Sendable {
    public let name: String
    public let browserDownloadURL: URL
    public let size: Int?

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
    }

    public init(name: String, browserDownloadURL: URL, size: Int? = nil) {
        self.name = name
        self.browserDownloadURL = browserDownloadURL
        self.size = size
    }
}

public struct ReleaseInfo: Decodable, Equatable, Sendable {
    public let tagName: String
    public let name: String?
    public let htmlURL: URL?
    public let body: String?
    public let draft: Bool
    public let prerelease: Bool
    public let assets: [ReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case htmlURL = "html_url"
        case body
        case draft
        case prerelease
        case assets
    }

    public init(
        tagName: String,
        name: String? = nil,
        htmlURL: URL? = nil,
        body: String? = nil,
        draft: Bool = false,
        prerelease: Bool = false,
        assets: [ReleaseAsset] = []
    ) {
        self.tagName = tagName
        self.name = name
        self.htmlURL = htmlURL
        self.body = body
        self.draft = draft
        self.prerelease = prerelease
        self.assets = assets
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.tagName = try container.decode(String.self, forKey: .tagName)
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
        if let rawHTMLURL = try container.decodeIfPresent(String.self, forKey: .htmlURL), !rawHTMLURL.isEmpty {
            self.htmlURL = URL(string: rawHTMLURL)
        } else {
            self.htmlURL = nil
        }
        self.body = try container.decodeIfPresent(String.self, forKey: .body)
        self.draft = try container.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        self.prerelease = try container.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
        self.assets = try container.decodeIfPresent([ReleaseAsset].self, forKey: .assets) ?? []
    }
}
