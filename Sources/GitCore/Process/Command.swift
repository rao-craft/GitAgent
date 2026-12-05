import Foundation

/// One run of a tool: which, with what words, where, and for how long at most.
public struct Command: Sendable, Equatable {
    /// The tool's name (`gh`, `glab`, `git`): looked for on the PATH, never a path of its own.
    public var tool: String
    public var arguments: [String]
    /// The folder it runs in; nil runs where the process is.
    public var directory: String?
    /// How long it may take before it is ended.
    public var seconds: Double

    public init(_ tool: String, _ arguments: [String], in directory: String? = nil, seconds: Double = 60) {
        self.tool = tool; self.arguments = arguments; self.directory = directory; self.seconds = seconds
    }

    /// The command as a person would type it, for a note and for a recording's key.
    public var line: String { ([tool] + arguments).joined(separator: " ") }
}
