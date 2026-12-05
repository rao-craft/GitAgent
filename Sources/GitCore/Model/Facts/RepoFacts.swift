import Foundation

/// A repository as its host says it.
public struct RepoFacts: Codable, Sendable, Equatable {
    /// `owner/name`.
    public var repository: String
    public var host: GitHost
    public var visibility: GitVisibility?
    public var description: String?
    public var url: String?
    public var defaultBranch: String?
    public var homepage: String?
    public var topics: [String]?
    public var archived: Bool?
    public var fork: Bool?
    /// True when nothing has been pushed to it.
    public var empty: Bool?
    public var pushedAt: String?

    public init(repository: String, host: GitHost, visibility: GitVisibility? = nil, description: String? = nil, url: String? = nil,
                defaultBranch: String? = nil, homepage: String? = nil, topics: [String]? = nil, archived: Bool? = nil,
                fork: Bool? = nil, empty: Bool? = nil, pushedAt: String? = nil) {
        self.repository = repository; self.host = host; self.visibility = visibility; self.description = description; self.url = url
        self.defaultBranch = defaultBranch; self.homepage = homepage; self.topics = topics; self.archived = archived
        self.fork = fork; self.empty = empty; self.pushedAt = pushedAt
    }
}
