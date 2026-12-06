import Foundation

/// The bare repository `history` fetched into, kept across calls (one per GitHub repository), and the refs that name
/// this pull request's commits in it: its head, its base branch's tip (absent when that branch is gone), and the
/// prefix every commit fetched by sha is kept under.
public struct HistoryStore: Codable, Sendable, Equatable {
    public var path: String
    public var head: String
    public var base: String?
    public var seen: String

    public init(path: String, head: String, base: String?, seen: String) { self.path = path; self.head = head; self.base = base; self.seen = seen }
}
