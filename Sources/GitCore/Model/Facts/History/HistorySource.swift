import Foundation

/// Which of GitHub's APIs a record was read from.
public enum HistorySource: String, Codable, Sendable, CaseIterable {
    case rest, graphql
}
