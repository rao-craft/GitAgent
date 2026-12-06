import Foundation

/// A commit the record names that is not in the store: its sha (absent when the record names none), what it is to the
/// pull request, why, and git's own last line when git refused it.
public struct HistoryUnfetched: Codable, Sendable, Equatable {
    public var sha: String?
    public var `as`: HistoryFetchRole
    public var why: HistoryUnfetchedWhy
    public var said: String?

    public init(sha: String? = nil, as role: HistoryFetchRole, why: HistoryUnfetchedWhy, said: String? = nil) {
        self.sha = sha; self.as = role; self.why = why; self.said = said
    }
}
