import Foundation

/// One thing a call asked for, by the kind and name its `Did` would carry: the measure what was done is held to.
public struct Wanted: Codable, Sendable, Equatable, Hashable {
    public var kind: String
    public var name: String
    public init(kind: String, name: String) { self.kind = kind; self.name = name }
}
