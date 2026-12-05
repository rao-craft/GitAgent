import Foundation

/// A release and the files it carries.
public struct ReleaseFacts: Codable, Sendable, Equatable {
    public struct Asset: Codable, Sendable, Equatable {
        public var name: String
        /// Bytes; nil where the host does not say (a GitLab link).
        public var size: Int?
        public init(name: String, size: Int? = nil) { self.name = name; self.size = size }
    }

    public var tag: String
    public var name: String?
    public var latest: Bool?
    public var draft: Bool?
    public var prerelease: Bool?
    public var publishedAt: String?
    public var url: String?
    public var body: String?
    public var assets: [Asset]?

    public init(tag: String, name: String? = nil, latest: Bool? = nil, draft: Bool? = nil, prerelease: Bool? = nil,
                publishedAt: String? = nil, url: String? = nil, body: String? = nil, assets: [Asset]? = nil) {
        self.tag = tag; self.name = name; self.latest = latest; self.draft = draft; self.prerelease = prerelease
        self.publishedAt = publishedAt; self.url = url; self.body = body; self.assets = assets
    }
}
