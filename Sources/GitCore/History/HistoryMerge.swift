import Foundation

/// How a merged pull request landed (H11), read from the store alone: the merge commit `m` GitHub names, its parents,
/// and patch-ids (`git patch-id --stable`, which ignores line numbers and whitespace).
/// - two parents, the second the pull request's head: `merge`;
/// - one parent, and `m`'s patch is the pull request's whole patch from its merge base: `squash`;
/// - one parent, and the last k first-parent commits up to `m` carry, in order, the patches of the pull request's k
///   commits that are not merges: `rebase`;
/// - anything else, or `m` not in the store: `unknown`.
struct HistoryMerge: Sendable {
    let store: HistoryBareRepo

    func kind(merge m: String, head: String, base: String) async throws -> HistoryMergeKind {
        guard try await store.has(m) else { return .unknown }
        let parents = try await store.git(["rev-list", "--parents", "-n", "1", m]).text.split(separator: " ").dropFirst().map(String.init)
        if parents.count == 2 { return parents[1] == head ? .merge : .unknown }
        guard parents.count == 1 else { return .unknown }

        // Squash: the one commit's patch is the whole pull request's.
        let landed = try await patchID(of: ["diff", "--binary", m + "^1", m])
        let start = try await store.git(["merge-base", m + "^1", head]).text
        if !start.isEmpty, let landed, landed == (try await patchID(of: ["diff", "--binary", start, head])) { return .squash }

        // Rebase: the pull request's commits, replayed in order.
        let from = try await store.git(["merge-base", base, head]).text
        guard !from.isEmpty else { return .unknown }
        let commits = try await store.git(["rev-list", "--reverse", "--no-merges", "\(from)..\(head)"]).text.split(separator: "\n").map(String.init)
        guard !commits.isEmpty else { return .unknown }
        let replayed = try await store.git(["rev-list", "--first-parent", "--reverse", "-n", String(commits.count), m]).text.split(separator: "\n").map(String.init)
        guard replayed.count == commits.count else { return .unknown }
        for (ours, theirs) in zip(commits, replayed) {
            guard let one = try await patchID(of: ["diff-tree", "-p", ours]), let other = try await patchID(of: ["diff-tree", "-p", theirs]), one == other else {
                return .unknown
            }
        }
        return .rebase
    }

    /// The stable patch-id of what a git command printed, read through `git patch-id --stable`; nil for no patch.
    func patchID(of arguments: [String]) async throws -> String? {
        let diff = try await store.git(arguments)
        guard diff.ok, !diff.out.isEmpty else { return nil }
        let read = try await store.git(["patch-id", "--stable"], input: CommandInput(data: Data(diff.out.utf8)))
        guard read.ok, let first = read.text.split(separator: " ").first else { return nil }
        return String(first)
    }
}
