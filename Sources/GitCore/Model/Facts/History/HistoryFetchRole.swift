import Foundation

/// What a commit fetched into the store is to the pull request: its head (`refs/pull/N/head`), the base branch's tip,
/// the base as GitHub recorded it (`base.sha`), the merge commit, or a force push's before and after.
public enum HistoryFetchRole: String, Codable, Sendable, CaseIterable {
    case head, base
    case baseSha = "base-sha"
    case merge, before, after
}
