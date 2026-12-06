import Foundation

/// A pull request's head: its branch's name, the commit, and the repository it came from (absent when that fork is
/// gone).
public struct HistoryHead: Codable, Sendable, Equatable {
    public var ref: String
    public var sha: String
    public var repository: String?

    public init(ref: String, sha: String, repository: String? = nil) { self.ref = ref; self.sha = sha; self.repository = repository }
}
