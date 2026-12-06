import Foundation

/// What a call asks for. The first six look and change nothing; the rest act, two of them on this Mac (`setup`
/// installs the host's CLI, `login` signs it in), and three of those (and a forced push) only on the person's own words.
public enum GitAction: String, Codable, Sendable, CaseIterable {
    case status, owners, list, show, runs, secrets
    case create, push, tag, release, pr, workflow, settings, mirror
    case setup, login
    case visibility, rename, delete

    /// Whether the action changes something on a host or in the folder's git.
    public var acts: Bool {
        switch self {
        case .status, .owners, .list, .show, .runs, .secrets: return false
        default: return true
        }
    }
}
