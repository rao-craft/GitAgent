import Foundation

/// One run of a tool: which, with what words, where, for how long at most, what it reads on its standard input, and the
/// variables it alone is given.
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
    /// Variables laid over the child's environment for this command alone; nil adds none. Never part of `line`.
    public var environment: CommandEnvironment?

    public init(_ tool: String, _ arguments: [String], in directory: String? = nil, seconds: Double = 60, input: CommandInput? = nil,
                environment: CommandEnvironment? = nil) {
        self.tool = tool; self.arguments = arguments; self.directory = directory; self.seconds = seconds; self.input = input
        self.environment = environment
    }

    /// The command as a person would type it, for a note and for a recording's key. Its standard input and its
    /// environment are not in it.
    public var line: String { ([tool] + arguments).joined(separator: " ") }
}
