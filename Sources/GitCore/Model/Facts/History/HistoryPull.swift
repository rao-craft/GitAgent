import Foundation

/// The pull request as GitHub's REST record says it, in every state: open, a draft, closed without merge, merged.
public struct HistoryPull: Codable, Sendable, Equatable {
    public var title: String
    public var state: HistoryState
    public var author: String?
    public var created: String
    public var updated: String
    public var head: HistoryHead
    public var base: HistoryBase
    public var merged: HistoryMerged?
    public var closed: HistoryClosed?

    public init(title: String, state: HistoryState, author: String? = nil, created: String, updated: String, head: HistoryHead, base: HistoryBase,
                merged: HistoryMerged? = nil, closed: HistoryClosed? = nil) {
        self.title = title; self.state = state; self.author = author; self.created = created; self.updated = updated
        self.head = head; self.base = base; self.merged = merged; self.closed = closed
    }
}
