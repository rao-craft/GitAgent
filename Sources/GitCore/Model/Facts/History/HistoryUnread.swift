import Foundation

/// A record, or one commit's part of one (`sha`), that was not read, why, and GitHub's own words when it said any.
public struct HistoryUnread: Codable, Sendable, Equatable {
    public var record: HistoryRecordName
    public var why: HistoryUnreadWhy
    public var sha: String?
    public var said: String?

    public init(record: HistoryRecordName, why: HistoryUnreadWhy, sha: String? = nil, said: String? = nil) {
        self.record = record; self.why = why; self.sha = sha; self.said = said
    }
}
