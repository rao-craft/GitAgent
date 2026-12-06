import Foundation

/// What one command is given on its standard input: a token, for the one command that signs a CLI in with it, or a diff
/// for `git patch-id` to read.
///
/// PIN: SAID NOWHERE. A command's `line` never holds it, and printing, dumping or tracing it says only that it is
/// withheld, so a note, a refusal or a recording that shows the command never shows the token.
public struct CommandInput: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let data: Data

    /// `text` and a newline, as a CLI that reads one line from its standard input takes it.
    public init(_ text: String) { data = Data((text + "\n").utf8) }

    /// Bytes as they are, with nothing added.
    public init(data: Data) { self.data = data }

    public var description: String { "standard input, withheld" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
