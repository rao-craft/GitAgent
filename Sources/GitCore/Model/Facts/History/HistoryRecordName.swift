import Foundation

/// The records `history` writes, in the order an answer lists them, each a file of GitHub's own JSON
/// (`<name>.json`).
public enum HistoryRecordName: String, Codable, Sendable, CaseIterable {
    case pull, commits, files, reviews
    case reviewComments = "review-comments"
    case issueComments = "issue-comments"
    case header, timeline, threads, edits
    case timelineRest = "timeline-rest"
    case checks
    case unservedCommits = "unserved-commits"

    /// The file it is written to.
    public var file: String { rawValue + ".json" }

    /// The API it is read from.
    public var source: HistorySource { [.header, .timeline, .threads, .edits].contains(self) ? .graphql : .rest }

    /// The records a read writes: signed in, all but the REST timeline; anonymously, all but the four GraphQL ones,
    /// which GitHub answers no anonymous caller.
    public static func read(as reader: HistoryReadAs) -> [HistoryRecordName] {
        allCases.filter { reader == .anonymous ? $0.source == .rest : $0 != .timelineRest }
    }
}
