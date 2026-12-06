import Foundation

/// A commit in the store: its sha, what it is to the pull request, and the ref that keeps it reachable there.
public struct HistoryFetch: Codable, Sendable, Equatable {
    public var sha: String
    public var `as`: HistoryFetchRole
    public var ref: String

    public init(sha: String, as role: HistoryFetchRole, ref: String) { self.sha = sha; self.as = role; self.ref = ref }
}
