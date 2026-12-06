import Foundation

/// One run of a tool: which, with what words, where, for how long at most, and what it reads on its standard input.
public struct Command: Sendable, Equatable {
    /// The tool's name (`gh`, `glab`, `git`): looked for on the PATH, never a path of its own.
    public var tool: String
    public var arguments: [String]
    /// The folder it runs in; nil runs where the process is.
    public var directory: String?
    /// How long it may take before it is ended.
    public var seconds: Double
    /// What it reads on its standard input; nil closes it. Never part of `line`.
    public var input: CommandInput?

    public init(_ tool: String, _ arguments: [String], in directory: String? = nil, seconds: Double = 60, input: CommandInput? = nil) {
        self.tool = tool; self.arguments = arguments; self.directory = directory; self.seconds = seconds; self.input = input
    }

    /// The command as a person would type it, for a note and for a recording's key. Its standard input is not in it.
    public var line: String { ([tool] + arguments).joined(separator: " ") }
}
