import Foundation

/// A token a host's CLI signs in with, by the name a host keeps it under (`GH_TOKEN`): what it is for, and where a
/// person makes one. Never a value: the value is the host's to hand over, and reaches only the CLI's standard input.
public struct GitSecret: Sendable, Equatable, Hashable {
    public var name: String
    public var why: String
    public var url: String

    public init(name: String, why: String, url: String) { self.name = name; self.why = why; self.url = url }
}
