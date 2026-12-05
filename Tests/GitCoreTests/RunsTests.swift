import XCTest
@testable import GitCore

/// `runs`, and the check a call makes on its own while the work is checked: runs listed, one read with its jobs, a
/// run still going watched to its end within a time limit, and a failed run answered with the end of its log.
final class RunsTests: XCTestCase {
    let folder = "/work/tidegauge"
    let list = "gh run list -R tidewater/tidegauge"
    func view(_ id: Int) -> String { "gh run view \(id) -R tidewater/tidegauge --json" }
    func log(_ id: Int) -> String { "gh run view \(id) -R tidewater/tidegauge --log-failed" }

    func testRunsAreListedNewestFirst() async throws {
        let runner = RecordedRunner().folder().on(list, out: Said.runs(Said.run(72), Said.run(71, conclusion: "failure", sha: Sha.b)))
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .runs))
        XCTAssertTrue(runner.lines.contains("gh run list -R tidewater/tidegauge --limit 10 --json databaseId,workflowName,displayTitle,status,conclusion,headBranch,headSha,event,createdAt,url"))
        XCTAssertEqual(outcome.runs?.map(\.id), [72, 71])
        XCTAssertNil(outcome.log, "the newest commit's run passed: an older commit's failure is listed, not explained")
        XCTAssertTrue(outcome.problems.isEmpty)
        XCTAssertTrue(outcome.notes.contains("2 runs listed, newest first."))
    }

    func testAFailedRunOfTheNewestCommitIsExplainedThoughAnotherRunOfItIsNewer() async throws {
        // One push starts a run per workflow, often in the same second: the one that failed is "the run" a person means.
        let runner = RecordedRunner().folder()
            .on(list, out: Said.runs(Said.run(72, workflow: "Tests"), Said.run(71, conclusion: "failure", workflow: "Listing")))
            .on(view(71), out: Said.run(71, conclusion: "failure", workflow: "Listing", jobs: Said.failedJobs))
            .on(log(71), out: Said.failedLog)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .runs))
        XCTAssertTrue(outcome.notes.contains("Runs: Tests 72 success, Listing 71 failure."))
        XCTAssertTrue(try XCTUnwrap(outcome.log).contains("AssertionError: 4.2 != 0.42"))
        XCTAssertEqual(outcome.problems.map(\.kind), ["checks"])
        XCTAssertTrue(outcome.problems[0].text.contains("Listing 71 failed at build › Run tests"))
    }

    func testAFailedRunComesWithItsFailedStepAndTheEndOfItsLog() async throws {
        let runner = RecordedRunner().folder().on(list, out: Said.runs(Said.run(71, conclusion: "failure")))
            .on(view(71), out: Said.run(71, conclusion: "failure", jobs: Said.failedJobs))
            .on(log(71), out: Said.failedLog)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .runs))
        XCTAssertEqual(outcome.run?.jobs?.first?.failedSteps, ["Run tests"])
        XCTAssertTrue(try XCTUnwrap(outcome.log).contains("AssertionError: 4.2 != 0.42"))
        XCTAssertEqual(outcome.problems.map(\.kind), ["checks"])
        XCTAssertTrue(outcome.problems[0].text.contains("CI 71 failed at build › Run tests"))
        XCTAssertTrue(outcome.problems[0].text.contains("Fix what it names, commit, and push again"))
    }

    func testOneRunIsReadByItsIdAndWatchedToItsEnd() async throws {
        let runner = RecordedRunner()
            .on(view(73), out: Said.run(73, status: "in_progress", conclusion: ""))
            .on(view(73), out: Said.run(73, status: "in_progress", conclusion: ""))
            .on(view(73), out: Said.run(73, jobs: "[]"))
        let outcome = try await gitRun(runner).run(GitRequest(action: .runs, owner: "tidewater", name: "tidegauge", run: 73, watch: true))
        XCTAssertEqual(runner.lines.filter { $0.hasPrefix(view(73)) }.count, 3, "looked at again until it ended")
        XCTAssertEqual(outcome.run?.conclusion, "success")
        XCTAssertFalse(runner.ran("gh run watch"), "watching is the agent's own, with its own time limit")
        XCTAssertFalse(runner.ran("git"), "a named repository needs no folder")
    }

    func testARunStillGoingIsNotWatchedUnlessAsked() async throws {
        let runner = RecordedRunner().on(view(73), out: Said.run(73, status: "in_progress", conclusion: ""))
        let outcome = try await gitRun(runner).run(GitRequest(action: .runs, name: "tidewater/tidegauge", run: 73))
        XCTAssertEqual(runner.lines.count, 1)
        XCTAssertEqual(outcome.run?.status, "in_progress")
        XCTAssertNil(outcome.run?.conclusion)
    }

    func testWatchingStopsAtItsTimeLimitAndSaysSo() async throws {
        let runner = RecordedRunner().on(view(73), out: Said.run(73, status: "in_progress", conclusion: ""))
        let outcome = try await gitRun(runner, watch: 0).run(GitRequest(action: .runs, name: "tidewater/tidegauge", run: 73, watch: true))
        XCTAssertEqual(outcome.problems.map(\.kind), ["watch"])
        XCTAssertTrue(outcome.problems[0].text.contains("still going after 0 seconds of watching"))
        XCTAssertEqual(outcome.run?.status, "in_progress", "what it was when the watching stopped")
    }

    func testWhileTheWorkIsCheckedARunIsWatchedWithoutBeingAsked() async throws {
        let runner = RecordedRunner()
            .on(view(73), out: Said.run(73, status: "queued", conclusion: ""))
            .on(view(73), out: Said.run(73, jobs: "[]"))
        let outcome = try await gitRun(runner).run(GitRequest(moment: .test, action: .runs, name: "tidewater/tidegauge", run: 73))
        XCTAssertEqual(outcome.run?.conclusion, "success")
    }

    func testACommitsRunsComeWithItsChecks() async throws {
        let runner = RecordedRunner().folder().on(list, out: Said.runs(Said.run(72)))
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)/check-runs", out: Said.checks(("build", "completed", "success")))
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)/status",
                out: "{\"state\":\"failure\",\"statuses\":[{\"context\":\"deploy/preview\",\"state\":\"error\",\"target_url\":\"https://example.invalid/d/1\"}]}\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .runs, workflow: "ci.yml", commit: Sha.a))
        XCTAssertTrue(runner.lines.contains { $0.hasSuffix("--commit \(Sha.a) --workflow ci.yml") })
        XCTAssertEqual(outcome.checks?.map(\.name), ["build", "deploy/preview"], "the workflows' own jobs, and what another service reported")
        XCTAssertEqual(outcome.checks?.last?.conclusion, "failure")
    }

    func testARunTheRepositoryDoesNotHaveIsRefused() async throws {
        let runner = RecordedRunner().on("gh run view 5 -R tidewater/tidegauge", status: 1, err: "failed to get run: HTTP 404: Not Found (https://api.github.com/repos/tidewater/tidegauge/actions/runs/5)\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(action: .runs, name: "tidewater/tidegauge", run: 5)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("has no run 5"))
    }

    func testNoRunsIsSaid() async throws {
        let runner = RecordedRunner().folder().on(list, out: "[]\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .runs))
        XCTAssertEqual(outcome.notes, ["tidewater/tidegauge has no runs."])
    }

    func testALongLogIsCutToItsEndOnWholeLines() {
        let long = (1...2_000).map { "line \($0) of the log" }.joined(separator: "\n")
        let tail = GitRun.tail(long)
        XCTAssertLessThanOrEqual(tail.count, GitOutcome.logLimit)
        XCTAssertTrue(tail.hasSuffix("line 2000 of the log"))
        XCTAssertTrue(tail.hasPrefix("line "), "it begins at a line's beginning")
    }

    // MARK: While the work is checked, with no action

    func pushed() -> RecordedRunner {
        RecordedRunner().folder().remoteHead(Sha.a).github("tidewater/tidegauge", Said.repo("tidewater/tidegauge"))
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)/check-runs", out: Said.checks(("build", "completed", "failure")))
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)/status", out: Said.noStatuses)
    }

    func testTheHeadCommitsRunIsWatchedToItsEndAndAFailureExplained() async throws {
        let runner = pushed()
            .on(list, out: Said.runs(Said.run(71, status: "in_progress", conclusion: "")))
            .on(list, out: Said.runs(Said.run(71, status: "in_progress", conclusion: "")))
            .on(list, out: Said.runs(Said.run(71, conclusion: "failure")))
            .on(view(71), out: Said.run(71, conclusion: "failure", jobs: Said.failedJobs))
            .on(log(71), out: Said.failedLog)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, moment: .test))
        XCTAssertEqual(outcome.action, "verify")
        XCTAssertEqual(runner.lines.filter { $0.hasPrefix(list) }.count, 3, "watched to its end")
        XCTAssertTrue(outcome.notes[1].contains("What was pushed is what is here"))
        XCTAssertEqual(outcome.runs?.map(\.conclusion), ["failure"])
        XCTAssertEqual(outcome.problems.map(\.kind), ["checks"])
        XCTAssertTrue(try XCTUnwrap(outcome.log).contains("AssertionError"))
        XCTAssertTrue(outcome.did.isEmpty, "checking makes nothing")
    }

    func testARunThatHasNotShownUpYetIsGivenAMoment() async throws {
        let runner = pushed()
            .on(list + " --limit 20", out: "[]\n")
            .on(list + " --limit 20", out: Said.runs(Said.run(71)))
            .on(list + " --limit 1", out: Said.runs(Said.run(70, sha: Sha.b)))
        let outcome = try await gitRun(runner, appear: 5).run(GitRequest(directory: folder, moment: .test))
        XCTAssertEqual(outcome.runs?.map(\.id), [71])
    }

    func testARepositoryWithNoRunsIsNotWaitedOn() async throws {
        let runner = pushed().on(list, out: "[]\n")
        let outcome = try await gitRun(runner, appear: 5).run(GitRequest(directory: folder, moment: .test))
        XCTAssertEqual(outcome.runs, [])
        XCTAssertTrue(outcome.notes.contains("No run has started for aaaaaaa."))
        XCTAssertEqual(runner.lines.filter { $0.hasPrefix(list) }.count, 2, "asked once for the commit, once for whether there are runs at all")
    }

    func testWatchingTheHeadCommitStopsAtItsLimit() async throws {
        let runner = pushed().on(list, out: Said.runs(Said.run(71, status: "in_progress", conclusion: "")))
        let outcome = try await gitRun(runner, watch: 0).run(GitRequest(directory: folder, moment: .test))
        XCTAssertEqual(outcome.problems.map(\.kind), ["watch"])
    }
}
