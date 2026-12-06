import Foundation

/// A pull request's state as `history` says it: `merged` when GitHub says merged; else `draft` while it is open as a
/// draft; else GitHub's own `open` or `closed`.
public enum HistoryState: String, Codable, Sendable, CaseIterable {
    case open, draft, closed, merged
}
