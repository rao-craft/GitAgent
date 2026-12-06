import Foundation

/// Why a commit the record names is not in the store: GitHub's git no longer serves it (`not-served`), or the record
/// names none (`no-sha`: a force push whose before or after GitHub keeps as null).
public enum HistoryUnfetchedWhy: String, Codable, Sendable, CaseIterable {
    case notServed = "not-served"
    case noSha = "no-sha"
}
