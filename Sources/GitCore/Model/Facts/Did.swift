import Foundation

/// One thing an acting call did outside this Mac, and how it was read back. Nothing is said to be done on the CLI's
/// own word: `checked` names the read that showed it.
public struct Did: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable, CaseIterable {
        /// It was not there and now is.
        case created
        /// It was there and now reads as asked.
        case updated
        /// It already read as asked: nothing was sent.
        case unchanged
        /// It was there and is gone.
        case deleted
    }

    /// `repository`, `push`, `tag`, `release`, `asset`, `pr`, `run`, `settings` or `mirror`.
    public var kind: String
    public var name: String
    public var state: State
    /// The read that showed it, in words: the command and what it answered.
    public var checked: String

    public init(kind: String, name: String, state: State, checked: String) {
        self.kind = kind; self.name = name; self.state = state; self.checked = checked
    }
}
