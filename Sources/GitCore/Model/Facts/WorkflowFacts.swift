import Foundation

/// A workflow a repository has.
public struct WorkflowFacts: Codable, Sendable, Equatable {
    public var name: String
    public var path: String?
    public var state: String?
    public var id: Int?

    public init(name: String, path: String? = nil, state: String? = nil, id: Int? = nil) {
        self.name = name; self.path = path; self.state = state; self.id = id
    }
}
