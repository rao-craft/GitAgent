import Foundation

/// The link a call named its pull request by: the text as given, and what it carries past the pull request's page
/// (`files`, `commits/<sha>`, `checks`) and after its `#` (`discussion_r101`, `diff-<sha256>R14`), for the caller to
/// resolve to the unit it names.
public struct HistoryLink: Codable, Sendable, Equatable {
    public var given: String
    public var tail: String?
    public var fragment: String?

    public init(given: String, tail: String? = nil, fragment: String? = nil) {
        self.given = given; self.tail = tail; self.fragment = fragment
    }
}
