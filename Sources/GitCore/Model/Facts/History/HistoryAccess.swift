import Foundation

/// How a `history` read was read: whether anyone could (`read`), as whom (`as`, `user`), what GitHub says of the
/// repository's visibility, and every reader tried. With nothing read, `reason` says why and the answer carries the
/// sign-in `login` gives.
public struct HistoryAccess: Codable, Sendable, Equatable {
    public var read: Bool
    public var `as`: HistoryReadAs?
    public var user: String?
    public var visibility: GitVisibility?
    public var reason: HistoryReason?
    public var tried: [HistoryTry]

    public init(read: Bool, as reader: HistoryReadAs? = nil, user: String? = nil, visibility: GitVisibility? = nil, reason: HistoryReason? = nil,
                tried: [HistoryTry]) {
        self.read = read; self.as = reader; self.user = user; self.visibility = visibility; self.reason = reason; self.tried = tried
    }
}
