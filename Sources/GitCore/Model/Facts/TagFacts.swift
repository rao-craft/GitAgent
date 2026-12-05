import Foundation

/// A tag, in the folder, on the remote, or both.
public struct TagFacts: Codable, Sendable, Equatable {
    public var name: String
    /// The commit it names in the folder; nil when the folder does not have it.
    public var commit: String?
    /// The commit it names on the remote; nil when the remote does not have it.
    public var remote: String?
    /// Whether it is a tag object with a message of its own (`git tag -a`).
    public var annotated: Bool?

    public init(name: String, commit: String? = nil, remote: String? = nil, annotated: Bool? = nil) {
        self.name = name; self.commit = commit; self.remote = remote; self.annotated = annotated
    }
}
