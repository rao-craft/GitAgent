import Foundation

/// Why a call was not answered, as a kind and reasons each naming its fix. The agent says each as the answer
/// standard's refusal of the same kind.
///
/// PIN: A FAILURE IS SAID, NEVER COVERED. Nothing is retried to hide a failure and nothing falls back to another way:
/// the CLI that is missing, the login that is not there, the push that was refused are each a refusal with its fix.
public struct GitError: Error, Sendable, Equatable, CustomStringConvertible {
    public enum Kind: String, Sendable {
        /// What the call gave cannot be read: a file that is not there, a name no host takes.
        case input
        /// The call is the model's to correct: which owner, a name that is taken, an action in a phase that changes nothing.
        case call
        /// The machine lacks something: the host's CLI, git.
        case device
        /// The host could not be reached or would not answer: no login, no network, a locked Mac's key.
        case reach
    }

    public var kind: Kind
    public var reasons: [String]

    public init(_ kind: Kind, _ reasons: [String]) { self.kind = kind; self.reasons = reasons }
    public init(_ kind: Kind, _ reason: String) { self.init(kind, [reason]) }

    public static func input(_ reason: String) -> GitError { GitError(.input, reason) }
    public static func call(_ reason: String) -> GitError { GitError(.call, reason) }
    public static func device(_ reason: String) -> GitError { GitError(.device, reason) }
    public static func reach(_ reason: String) -> GitError { GitError(.reach, reason) }

    public var description: String { reasons.joined(separator: "\n") }
}
