import Foundation

/// A pull request's base: the branch it goes into, and the commit GitHub recorded as its base (`base.sha`).
public struct HistoryBase: Codable, Sendable, Equatable {
    public var ref: String
    public var sha: String

    public init(ref: String, sha: String) { self.ref = ref; self.sha = sha }
}
