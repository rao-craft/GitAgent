import Foundation

/// What a call could only do in part, said so a host can count it: a kind and a sentence that names what to do next.
public struct GitProblem: Codable, Sendable, Equatable {
    public var kind: String
    public var text: String
    public init(kind: String, text: String) { self.kind = kind; self.text = text }
}
