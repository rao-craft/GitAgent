import Foundation
@testable import GitCore

/// What GitHub records of `harbor/tidebook#7` (`HistoryOrigin`'s story), as its REST and GraphQL APIs answer, laid on a
/// `FakeGitHub` for each reader alike. People are made up: `dev-one` opened it, `dev-two` reviewed it, `dev-three`
/// commented. Each state changes what the records say and what the origin holds.
struct HistoryStory {
    enum State {
        /// Open, its head b2 on main's m2.
        case open
        /// Closed without merge, and its head branch deleted.
        case closedHeadDeleted
        /// Merged by dev-two as s1, a squash.
        case mergedSquash
        /// Open, after two force pushes: 1111… (which GitHub's git never had) to a2, then a2 to b2.
        case forcePushed
    }

    static let repo = "repos/harbor/tidebook"
    static let pull = "repos/harbor/tidebook/pulls/7"
    /// A head GitHub's git never had.
    static let gone = String(repeating: "1", count: 40)

    let origin: HistoryOrigin
    let state: State
    var visibility = "public"

    /// The REST record of the pull request.
    var record: [String: Any] {
        let merged = state == .mergedSquash
        let closed = state == .closedHeadDeleted || merged
        var record: [String: Any] = [
            "number": 7, "title": "Read tides in batches", "state": closed ? "closed" : "open", "draft": false,
            "user": ["login": "dev-one"], "created_at": "2026-03-01T10:20:00Z", "updated_at": "2026-03-01T11:00:00Z",
            "merged": merged, "merged_at": merged ? "2026-03-01T11:00:00Z" : NSNull(),
            "closed_at": closed ? "2026-03-01T11:00:00Z" : NSNull(),
            "merge_commit_sha": merged ? origin["s1"] : origin["u1"],
            "merged_by": merged ? ["login": "dev-two"] : NSNull(),
            "head": ["ref": "batch-reads", "sha": origin["b2"], "repo": ["full_name": "harbor/tidebook"]],
            "base": ["ref": "main", "sha": origin["m2"], "repo": ["full_name": "harbor/tidebook", "visibility": visibility, "private": visibility != "public"]],
            "commits": 2, "changed_files": 2, "comments": 1, "review_comments": 1,
        ]
        if state == .closedHeadDeleted { record["head"] = ["ref": "batch-reads", "sha": origin["b2"], "repo": NSNull()] }
        return record
    }

    var commits: [Any] {
        ["b1", "b2"].map { ["sha": origin[$0], "commit": ["message": $0 == "b1" ? "Read the tide file in batches" : "Parse each entry", "author": ["name": "dev-one"]]] }
    }

    static var files: [Any] { [
        ["filename": "src/reader.swift", "status": "modified", "additions": 3, "deletions": 3],
        ["filename": "src/entries.swift", "status": "added", "additions": 4, "deletions": 0],
    ] }

    var reviews: [Any] { [["id": 303, "node_id": "PRR_303", "user": ["login": "dev-two"], "state": "APPROVED", "commit_id": origin["b2"], "body": ""]] }

    static var reviewComments: [Any] { [[
        "id": 101, "node_id": "PRRC_101", "user": ["login": "dev-two"], "path": "src/reader.swift", "line": 3, "body": "Batch size from the file?",
        "created_at": "2026-03-01T10:40:00Z", "updated_at": "2026-03-01T10:45:00Z",
    ]] }

    static var issueComments: [Any] { [[
        "id": 202, "node_id": "IC_202", "user": ["login": "dev-three"], "body": "Reads twice as fast here.",
        "created_at": "2026-03-01T10:50:00Z", "updated_at": "2026-03-01T10:50:00Z",
    ]] }

    static func graphRate(remaining: Int = 4_980) -> [String: Any] {
        ["limit": 5_000, "cost": 1, "remaining": remaining, "resetAt": "2026-03-01T11:00:00Z"]
    }

    static func data(_ pullRequest: [String: Any]) -> [String: Any] {
        ["data": ["rateLimit": graphRate(), "repository": ["pullRequest": pullRequest]]]
    }

    static func connection(_ nodes: [Any], total: Int? = nil, next: String? = nil) -> [String: Any] {
        ["totalCount": total ?? nodes.count, "pageInfo": ["hasNextPage": next != nil, "endCursor": next.map { $0 as Any } ?? NSNull()], "nodes": nodes]
    }

    var header: [String: Any] {
        Self.data(["id": "PR_7", "title": "Read tides in batches", "body": "Reads in batches. Closes #5.", "state": "OPEN",
                   "userContentEdits": Self.connection([["id": "UCE_1", "editedAt": "2026-03-01T10:30:00Z", "editor": ["login": "dev-one"], "diff": "Reads in batches."]])])
    }

    var timelineNodes: [Any] {
        var nodes: [Any] = [
            ["__typename": "PullRequestCommit", "id": "PRC_1", "commit": ["oid": origin["b1"], "committedDate": "2026-03-01T10:21:00Z"]],
            ["__typename": "PullRequestCommit", "id": "PRC_2", "commit": ["oid": origin["b2"], "committedDate": "2026-03-01T10:22:00Z"]],
            ["__typename": "IssueComment", "id": "IC_202", "databaseId": 202, "lastEditedAt": "2026-03-01T10:55:00Z", "body": "Reads twice as fast here."],
            ["__typename": "PullRequestReview", "id": "PRR_303", "databaseId": 303, "state": "APPROVED", "lastEditedAt": NSNull()],
        ]
        if state == .forcePushed {
            nodes.insert(["__typename": "HeadRefForcePushedEvent", "id": "HRFPE_1", "createdAt": "2026-03-01T10:24:00Z", "actor": ["login": "dev-one"],
                          "beforeCommit": ["oid": Self.gone], "afterCommit": ["oid": origin["a2"]]], at: 0)
            nodes.insert(["__typename": "HeadRefForcePushedEvent", "id": "HRFPE_2", "createdAt": "2026-03-01T10:34:00Z", "actor": ["login": "dev-one"],
                          "beforeCommit": ["oid": origin["a2"]], "afterCommit": ["oid": origin["b2"]]], at: 1)
        }
        if state == .mergedSquash { nodes.append(["__typename": "MergedEvent", "id": "ME_1", "createdAt": "2026-03-01T11:00:00Z"]) }
        return nodes
    }

    static var threads: [Any] { [["id": "PRRT_1", "isResolved": true, "isOutdated": false, "resolvedBy": ["login": "dev-two"], "path": "src/reader.swift",
                                  "line": 3, "comments": ["nodes": [["databaseId": 101]]]]] }

    static var edits: [String: Any] { ["data": ["rateLimit": graphRate(), "nodes": [
        ["id": "IC_202", "userContentEdits": connection([["id": "UCE_2", "editedAt": "2026-03-01T10:55:00Z", "editor": ["login": "dev-three"], "diff": "Reads faster here."]])],
        ["id": "PRRC_101", "userContentEdits": connection([["id": "UCE_3", "editedAt": "2026-03-01T10:45:00Z", "editor": ["login": "dev-two"], "diff": "Batch size?"]])],
    ]]] }

    static func checkRuns(_ sha: String, conclusion: String = "success") -> [String: Any] {
        ["total_count": 1, "check_runs": [["id": 9001, "name": "test", "status": "completed", "conclusion": conclusion, "head_sha": sha]]]
    }

    static func status(_ sha: String) -> [String: Any] { ["state": "success", "statuses": [], "sha": sha, "total_count": 0] }

    /// The REST timeline an anonymous reader reads in place of GraphQL's.
    var restTimeline: [Any] {
        var events: [Any] = [
            ["event": "committed", "sha": origin["b1"]],
            ["event": "committed", "sha": origin["b2"]],
            ["event": "commented", "id": 202],
            ["event": "reviewed", "id": 303, "state": "approved"],
        ]
        if state == .forcePushed {
            events.insert(["event": "head_ref_force_pushed", "commit_id": origin["a2"], "actor": ["login": "dev-one"]], at: 0)
            events.insert(["event": "head_ref_force_pushed", "commit_id": origin["b2"], "actor": ["login": "dev-one"]], at: 1)
        }
        return events
    }

    /// The page of a REST list `history` asks first.
    static func page(_ route: String, _ page: Int = 1) -> String { "\(route)?per_page=100&page=\(page)" }

    /// Lays every record on `fake`, for any reader, and moves the copy of the origin to this state.
    func lay(on fake: FakeGitHub, origin copy: URL) throws {
        let rate = FakeGitHub.rate()
        fake.on(Self.pull, .ok(record, headers: rate))
        fake.on(Self.repo, .ok(["full_name": "harbor/tidebook", "private": visibility != "public"], headers: rate))
        fake.on(Self.page("\(Self.pull)/commits"), .ok(commits, headers: rate))
        fake.on(Self.page("\(Self.pull)/files"), .ok(Self.files, headers: rate))
        fake.on(Self.page("\(Self.pull)/reviews"), .ok(reviews, headers: rate))
        fake.on(Self.page("\(Self.pull)/comments"), .ok(Self.reviewComments, headers: rate))
        fake.on(Self.page("\(Self.repo)/issues/7/comments"), .ok(Self.issueComments, headers: rate))
        fake.on(Self.page("\(Self.repo)/issues/7/timeline"), .ok(restTimeline, headers: FakeGitHub.rate(limit: 60, remaining: 40)))
        fake.on("graphql GitHistoryHeader", .ok(header))
        fake.on("graphql GitHistoryTimeline", .ok(Self.data(["timelineItems": Self.connection(timelineNodes)])))
        fake.on("graphql GitHistoryThreads", .ok(Self.data(["reviewThreads": Self.connection(Self.threads)])))
        fake.on("graphql GitHistoryEdits", .ok(Self.edits))
        for name in ["a2", "b1", "b2"] {
            fake.on(Self.page("\(Self.repo)/commits/\(origin[name])/check-runs"), .ok(Self.checkRuns(origin[name]), headers: rate))
            fake.on("\(Self.repo)/commits/\(origin[name])/status", .ok(Self.status(origin[name]), headers: rate))
        }
        fake.on("\(Self.repo)/commits/\(Self.gone)", .unprocessable)
        switch state {
        case .open, .forcePushed:
            break
        case .closedHeadDeleted:
            try HistoryOrigin.git(["update-ref", "-d", "refs/heads/batch-reads"], in: copy)
        case .mergedSquash:
            try HistoryOrigin.git(["update-ref", "refs/heads/main", origin["s1"]], in: copy)
            try HistoryOrigin.git(["update-ref", "-d", "refs/heads/batch-reads"], in: copy)
        }
    }
}
