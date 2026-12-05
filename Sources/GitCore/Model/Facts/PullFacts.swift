import Foundation

/// A pull request (GitHub) or a merge request (GitLab).
public struct PullFacts: Codable, Sendable, Equatable {
    public var number: Int
    public var title: String
    /// `open`, `closed` or `merged`.
    public var state: String
    public var head: String
    public var base: String
    public var url: String?
    public var draft: Bool?
    public var body: String?
    /// The files it changes, by path.
    public var files: [String]?
    /// The head commit of its branch, as the host has it.
    public var commit: String?
    /// How many commits it carries; nil where the host's answer does not say.
    public var commits: Int?

    public init(number: Int, title: String, state: String, head: String, base: String, url: String? = nil, draft: Bool? = nil,
                body: String? = nil, files: [String]? = nil, commit: String? = nil, commits: Int? = nil) {
        self.number = number; self.title = title; self.state = state; self.head = head; self.base = base; self.url = url
        self.draft = draft; self.body = body; self.files = files; self.commit = commit; self.commits = commits
    }
}
