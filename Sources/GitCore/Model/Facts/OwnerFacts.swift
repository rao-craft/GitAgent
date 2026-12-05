import Foundation

/// Who the host's CLI is signed in as, and the owners a new repository could go under.
public struct OwnerFacts: Codable, Sendable, Equatable {
    public var host: GitHost
    public var signedIn: Bool
    public var user: String?
    /// The organizations (GitHub) or groups (GitLab) the person belongs to.
    public var orgs: [String]
    /// Why nothing could be read, with its fix, when the CLI is missing or has no login.
    public var note: String?

    public init(host: GitHost, signedIn: Bool, user: String? = nil, orgs: [String] = [], note: String? = nil) {
        self.host = host; self.signedIn = signedIn; self.user = user; self.orgs = orgs; self.note = note
    }

    /// Every owner the login can create under: the person, then their organizations.
    public var all: [String] { (user.map { [$0] } ?? []) + orgs }
}
