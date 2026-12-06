import Foundation

/// Why a record, or one commit's part of it, was not read: GitHub's GraphQL API answers no anonymous caller
/// (`anonymous`), or GitHub answered that it has none (`not-found`).
public enum HistoryUnreadWhy: String, Codable, Sendable, CaseIterable {
    case anonymous
    case notFound = "not-found"
}
