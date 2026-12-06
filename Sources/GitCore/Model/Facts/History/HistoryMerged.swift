import Foundation

/// A merged pull request's landing: the commit GitHub names (`merge_commit_sha`), when, by whom, and how
/// (`HistoryMergeKind`, read from the store).
public struct HistoryMerged: Codable, Sendable, Equatable {
    public var sha: String
    public var at: String
    public var by: String?
    public var kind: HistoryMergeKind

    public init(sha: String, at: String, by: String? = nil, kind: HistoryMergeKind) { self.sha = sha; self.at = at; self.by = by; self.kind = kind }
}
