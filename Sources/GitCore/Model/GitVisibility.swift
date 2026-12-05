import Foundation

/// Who can see a repository. `internal` is an organization's (GitHub Enterprise) or an instance's (GitLab).
public enum GitVisibility: String, Codable, Sendable, CaseIterable {
    case `public`, `private`, `internal`

    /// A host's own spelling read: GitHub says `PRIVATE`, GitLab `private`.
    public init?(reading text: String?) {
        guard let text, let value = GitVisibility(rawValue: text.lowercased()) else { return nil }
        self = value
    }
}
