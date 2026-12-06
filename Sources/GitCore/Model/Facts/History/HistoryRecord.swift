import Foundation

/// One record written: where, from which API, how many items (`count`) in how many processes (`pages`), the count
/// GitHub says it has when it says (`total`), its documented list cap when it was reached (`cap`), and whether every
/// page was read and nothing is missing (`complete`).
public struct HistoryRecord: Codable, Sendable, Equatable {
    public var name: HistoryRecordName
    public var path: String
    public var source: HistorySource
    public var count: Int
    public var pages: Int
    public var complete: Bool
    public var total: Int?
    public var cap: Int?

    public init(name: HistoryRecordName, path: String, source: HistorySource, count: Int, pages: Int, complete: Bool, total: Int? = nil, cap: Int? = nil) {
        self.name = name; self.path = path; self.source = source; self.count = count; self.pages = pages; self.complete = complete
        self.total = total; self.cap = cap
    }
}
