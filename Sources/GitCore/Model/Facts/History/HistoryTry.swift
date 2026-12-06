import Foundation

/// One reader of a `history` read, in the order they are tried: as whom, what GitHub answered it (`status`), or why it
/// was not tried (`skipped`).
public struct HistoryTry: Codable, Sendable, Equatable {
    public var `as`: HistoryReadAs
    public var user: String?
    public var status: Int?
    public var skipped: HistorySkip?

    public init(as reader: HistoryReadAs, user: String? = nil, status: Int? = nil, skipped: HistorySkip? = nil) {
        self.as = reader; self.user = user; self.status = status; self.skipped = skipped
    }
}
