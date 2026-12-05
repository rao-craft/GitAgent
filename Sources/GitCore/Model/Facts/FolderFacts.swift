import Foundation

/// Where the folder stands, read from its own git and one `git ls-remote`: nothing is fetched.
public struct FolderFacts: Codable, Sendable, Equatable {
    /// The branch the folder is on; nil when no branch is checked out.
    public var branch: String?
    /// The local head commit; nil before the first commit.
    public var head: String?
    /// The head commit's first line.
    public var subject: String?
    /// The `origin` remote's address, as the folder's config writes it.
    public var origin: String?
    /// Files changed and not committed.
    public var uncommitted: Int
    /// The branch's head on the remote; nil when the remote does not have the branch.
    public var remoteHead: String?
    /// Commits the folder has that the remote does not.
    public var ahead: Int?
    /// Commits the remote has that the folder does not; nil when the folder has not fetched them.
    public var behind: Int?
    /// Whether the remote's head is the local head: what was pushed is what is here.
    public var inStep: Bool?

    public init(branch: String? = nil, head: String? = nil, subject: String? = nil, origin: String? = nil, uncommitted: Int = 0,
                remoteHead: String? = nil, ahead: Int? = nil, behind: Int? = nil, inStep: Bool? = nil) {
        self.branch = branch; self.head = head; self.subject = subject; self.origin = origin; self.uncommitted = uncommitted
        self.remoteHead = remoteHead; self.ahead = ahead; self.behind = behind; self.inStep = inStep
    }
}
