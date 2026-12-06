import Foundation
import XCTest
@testable import GitCore

/// How a merged pull request landed, read from the store alone (H11), on the fixture origin's real commits: a merge
/// commit whose second parent is the head (`merge`), one commit carrying the whole pull request's patch (`squash`), the
/// pull request's commits replayed in order (`rebase`), and anything else, or a commit the store lacks (`unknown`).
final class HistoryMergeTests: XCTestCase {
    var origin: HistoryOrigin!
    var folder: URL!
    var store: HistoryBareRepo!

    override func setUp() async throws {
        origin = try HistoryOrigin.shared()
        folder = try scratch("git-history-merge")
        let copy = try origin.copy(into: folder)
        let runner = ProcessRunner(environment: HistoryOrigin.environment(origin: copy))
        store = HistoryBareRepo(runner: runner, limits: GitLimits(call: 30, fetch: 60), path: folder.appendingPathComponent("store.git").path,
                                ref: RepoRef(host: .github, owner: "harbor", name: "tidebook"), number: 7)
        try await store.prepare()
        let fetched = try await store.fetch(["+refs/fixture/*:refs/fixture/*", "+refs/heads/main:refs/history/7/base", "+refs/pull/7/head:refs/history/7/head"],
                                            as: .anonymous, gh: nil)
        XCTAssertTrue(fetched.ok, fetched.err)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    func kind(_ merge: String, head: String? = nil) async throws -> HistoryMergeKind {
        try await HistoryMerge(store: store).kind(merge: merge, head: head ?? origin["b2"], base: origin["m2"])
    }

    func testAMergeCommitWhoseSecondParentIsTheHeadIsAMerge() async throws {
        let found = try await kind(origin["mc"])
        XCTAssertEqual(found, .merge)
    }

    func testOneCommitCarryingTheWholePatchIsASquash() async throws {
        let found = try await kind(origin["s1"])
        XCTAssertEqual(found, .squash)
    }

    func testThePullRequestsCommitsReplayedInOrderAreARebase() async throws {
        let found = try await kind(origin["r2"])
        XCTAssertEqual(found, .rebase)
    }

    func testAnythingElseIsUnknown() async throws {
        let unrelated = try await kind(origin["u1"])
        XCTAssertEqual(unrelated, .unknown, "one commit that is none of the pull request's patches")
        let otherHead = try await kind(origin["mc"], head: origin["a2"])
        XCTAssertEqual(otherHead, .unknown, "a merge of another head")
        let missing = try await kind(String(repeating: "1", count: 40))
        XCTAssertEqual(missing, .unknown, "a commit the store lacks")
    }
}
