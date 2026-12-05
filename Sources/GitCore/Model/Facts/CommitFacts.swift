import Foundation

/// A commit as its host says it.
public struct CommitFacts: Codable, Sendable, Equatable {
    public var sha: String
    public var subject: String
    public var author: String?
    public var date: String?
    public var files: [String]?

    public init(sha: String, subject: String, author: String? = nil, date: String? = nil, files: [String]? = nil) {
        self.sha = sha; self.subject = subject; self.author = author; self.date = date; self.files = files
    }
}
