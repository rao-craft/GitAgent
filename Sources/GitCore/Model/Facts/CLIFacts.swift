import Foundation

/// A host's CLI on this Mac, as `setup` reads it back: its name and the version it says.
public struct CLIFacts: Codable, Sendable, Equatable {
    public var tool: String
    /// The first line `--version` answers (`gh version 2.103.3 (2026-11-20)`).
    public var version: String

    public init(tool: String, version: String) { self.tool = tool; self.version = version }
}
