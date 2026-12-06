import Foundation

/// How a merged pull request landed, read from the store (`HistoryMerge`): a merge commit whose second parent is the
/// head, one commit whose patch is the pull request's whole patch (squash), the pull request's commits replayed one by
/// one (rebase), or none of these readable (unknown).
public enum HistoryMergeKind: String, Codable, Sendable, CaseIterable {
    case merge, squash, rebase, unknown
}
