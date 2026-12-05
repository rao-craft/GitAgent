import XCTest
@testable import GitCore

/// `pr`: a pull request opened from the branch (which is pushed first), or the open one updated. Never merged.
final class PullRequestTests: XCTestCase {
    let folder = "/work/tidegauge"
    let list = "gh pr list -R tidewater/tidegauge --state open --limit 10 --json number,title,state,headRefName,baseRefName,url,isDraft --head moorings"
    let view = "gh pr view 2 -R tidewater/tidegauge --json"

    func onBranch() -> RecordedRunner {
        RecordedRunner().folder(branch: "moorings", subject: "List the moorings")
            .github("tidewater/tidegauge", Said.repo("tidewater/tidegauge"))
    }

    func testAPullRequestIsOpenedFromTheBranchAfterItIsPushed() async throws {
        let runner = onBranch().on(list, out: "[]\n")
            .remoteHead(nil, branch: "moorings").remoteHead(Sha.a, branch: "moorings").on("git push")
            .on("gh pr create", out: "https://github.com/tidewater/tidegauge/pull/2\n")
            .on(view, out: Said.pull(2, title: "List the moorings", body: "Adds the list."))
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .pr, body: "Adds the list."))
        XCTAssertLessThan(index(of: "git push origin moorings", in: runner), index(of: "gh pr create", in: runner), "the branch is on the remote first")
        XCTAssertEqual(runner.calls.first { $0.arguments.prefix(2) == ["pr", "create"] }?.arguments,
                       ["pr", "create", "-R", "tidewater/tidegauge", "--base", "main", "--head", "moorings", "--title", "List the moorings", "--body", "Adds the list."],
                       "into the default branch, titled by the head commit when no title is given")
        XCTAssertEqual(outcome.did.map(\.kind), ["push", "pr"])
        XCTAssertEqual(outcome.did.map(\.state), [.created, .created])
        XCTAssertEqual(outcome.did[1].name, "moorings → main")
        XCTAssertEqual(outcome.pull?.number, 2)
        XCTAssertEqual(outcome.pull?.files, ["moorings.md"])
        XCTAssertTrue(outcome.notes[0].contains("Merging it is the person's"))
        XCTAssertFalse(runner.ran("gh pr merge"))
    }

    func testTheOpenPullRequestOfTheBranchIsUpdatedNotOpenedAgain() async throws {
        let runner = onBranch().on(list, out: "[" + Said.pull(2) + "]\n")
            .on("gh pr edit 2").on(view, out: Said.pull(2, title: "Moorings, listed", body: "x"))
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .pr, title: "Moorings, listed"))
        XCTAssertTrue(runner.lines.contains("gh pr edit 2 -R tidewater/tidegauge --title Moorings, listed"))
        XCTAssertFalse(runner.ran("gh pr create"))
        XCTAssertEqual(outcome.did.map(\.state), [.updated])
        XCTAssertEqual(outcome.pull?.title, "Moorings, listed")
    }

    func testAnOpenPullRequestWithNothingToChangeIsSaidAsItIs() async throws {
        let runner = onBranch().on(list, out: "[" + Said.pull(2) + "]\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .pr))
        XCTAssertEqual(outcome.did.map(\.state), [.unchanged])
        XCTAssertFalse(runner.ran("gh pr edit"))
        XCTAssertFalse(runner.ran("gh pr create"))
        XCTAssertFalse(runner.ran("git push"))
        XCTAssertTrue(outcome.notes[0].contains("is already open from moorings into main"))
    }

    func testAPullRequestIsUpdatedByItsNumber() async throws {
        let runner = RecordedRunner().folder()
            .on(view, out: Said.pull(2, body: "old")).on(view, out: Said.pull(2, body: "new"))
            .on("gh pr edit 2")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .pr, body: "new", number: 2))
        XCTAssertTrue(runner.lines.contains("gh pr edit 2 -R tidewater/tidegauge --body new"))
        XCTAssertEqual(outcome.did.map(\.state), [.updated])
        XCTAssertEqual(outcome.pull?.body, "new")
    }

    func testAPullRequestThatIsNotOpenIsNotChanged() async throws {
        let runner = RecordedRunner().folder().on(view, out: Said.pull(2, state: "MERGED", body: ""))
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .pr, title: "Again", number: 2)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("The pull request 2 is merged: it is not changed"))
        XCTAssertFalse(runner.ran("gh pr edit"))
    }

    func testANumberTheRepositoryDoesNotHaveIsRefused() async throws {
        let runner = RecordedRunner().folder()
            .on("gh pr view 9 -R tidewater/tidegauge", status: 1, err: "GraphQL: Could not resolve to a PullRequest with the number of 9. (repository.pullRequest)\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .pr, title: "x", number: 9)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("has no pull request 9"))
    }

    func testTheDefaultBranchCannotBeItsOwnPullRequest() async throws {
        let runner = RecordedRunner().folder().github("tidewater/tidegauge", Said.repo("tidewater/tidegauge"))
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .pr, title: "x")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("needs a branch of its own"))
        XCTAssertFalse(runner.ran("git switch"), "no branch is made for the person")
        XCTAssertFalse(runner.ran("gh pr create"))
    }

    func testAPullRequestThatDoesNotReadBackOpenIsNotSaidToBeDone() async throws {
        let runner = onBranch().on(list, out: "[]\n").remoteHead(Sha.a, branch: "moorings")
            .on("gh pr create", out: "https://github.com/tidewater/tidegauge/pull/2\n")
            .on(view, out: Said.pull(2, state: "CLOSED", body: ""))
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .pr)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("did not show it open"))
    }

    func testARepositoryThatIsNotThereSaysCreate() async throws {
        let runner = RecordedRunner().folder(branch: "moorings").github("tidewater/tidegauge", nil)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .pr)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("The step before this is `create`"))
    }

    func testThereIsNoActionThatMerges() {
        XCTAssertFalse(GitAction.allCases.map(\.rawValue).contains { $0.contains("merge") })
    }
}
