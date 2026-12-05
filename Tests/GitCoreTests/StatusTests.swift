import XCTest
@testable import GitCore

/// Where the folder stands: its remote, owner, visibility, branch, how far ahead or behind, the head commit's checks.
final class StatusTests: XCTestCase {
    let folder = "/work/tidegauge"

    func testAheadAndBehindAreCountedAgainstTheRemoteHead() async throws {
        let runner = RecordedRunner().folder(uncommitted: 2).remoteHead(Sha.b)
            .github("tidewater/tidegauge", Said.repo("tidewater/tidegauge", visibility: "PUBLIC"))
            .on("git cat-file -e \(Sha.b)^{commit}")
            .on("git rev-list --left-right --count \(Sha.b)...HEAD", out: "1\t3\n")
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.b)/check-runs", out: Said.checks(("build", "completed", "failure")))
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.b)/status", out: Said.noStatuses)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .status))
        XCTAssertEqual(outcome.folder?.ahead, 3)
        XCTAssertEqual(outcome.folder?.behind, 1)
        XCTAssertEqual(outcome.folder?.inStep, false)
        XCTAssertEqual(outcome.folder?.uncommitted, 2)
        XCTAssertEqual(outcome.folder?.origin, "git@github.com:tidewater/tidegauge.git", "the address as the folder writes it")
        XCTAssertEqual(outcome.remote?.visibility, .public)
        XCTAssertEqual(outcome.checks?.first?.failed, true, "the checks are the remote head's when the local head is not pushed")
        XCTAssertTrue(outcome.notes[0].contains("3 ahead and 1 behind"))
        XCTAssertTrue(outcome.notes[0].contains("2 changed files are not committed"))
    }

    func testARemoteHeadTheFolderHasNotFetchedIsSaid() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.c)
            .github("tidewater/tidegauge", Said.repo("tidewater/tidegauge"))
            .on("git cat-file -e \(Sha.c)^{commit}", status: 1)
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.c)/check-runs", out: Said.checks())
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.c)/status", out: Said.noStatuses)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .status))
        XCTAssertNil(outcome.folder?.behind)
        XCTAssertTrue(outcome.notes[0].contains("a commit this folder has not fetched"))
    }

    func testAFolderWithNoRemoteSaysCreate() async throws {
        let runner = RecordedRunner().folder(origin: nil)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .status))
        XCTAssertNil(outcome.repository)
        XCTAssertTrue(outcome.notes[0].contains("has no remote"))
        XCTAssertTrue(outcome.notes[0].contains("`create`"))
        XCTAssertFalse(runner.ran("gh"), "no host is asked about a folder that names none")
    }

    func testARemoteTheHostDoesNotHaveIsSaid() async throws {
        let runner = RecordedRunner().folder().github("tidewater/tidegauge", nil)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .status))
        XCTAssertNil(outcome.remote)
        XCTAssertTrue(outcome.notes[0].contains("GitHub has no such repository"))
    }

    func testARemoteOnAnotherHostIsNotThisAgents() async throws {
        let runner = RecordedRunner().folder(origin: "https://codeberg.org/mara/tidegauge.git")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .status))
        XCTAssertTrue(outcome.notes[0].contains("neither GitHub nor GitLab"))
    }

    func testARemoteThatCannotBeReadIsAProblemWithItsFix() async throws {
        let runner = RecordedRunner().folder()
            .github("tidewater/tidegauge", Said.repo("tidewater/tidegauge"))
            .on("git ls-remote origin refs/heads/main", status: 128, err: Said.lockedKey)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .status))
        XCTAssertEqual(outcome.remote?.repository, "tidewater/tidegauge", "what the host answered is still said")
        XCTAssertEqual(outcome.problems.first?.kind, "reach")
        XCTAssertTrue(outcome.problems[0].text.contains("Unlock the Mac"))
        XCTAssertTrue(outcome.problems[0].text.contains("Do not switch credentials"))
    }

    func testAFolderThatIsNotARepositoryIsRefused() async throws {
        let runner = RecordedRunner().on("git rev-parse --is-inside-work-tree", status: 128, err: "fatal: not a git repository (or any of the parent directories): .git\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: "/work/empty", action: .status)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("git init"))
    }

    func testVerifySaysWhatIsNotPushed() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b)
            .github("tidewater/tidegauge", Said.repo("tidewater/tidegauge"))
            .on("git cat-file -e \(Sha.b)^{commit}")
            .on("git rev-list --left-right --count \(Sha.b)...HEAD", out: "0\t1\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, moment: .test))
        XCTAssertEqual(outcome.action, "verify")
        XCTAssertEqual(outcome.problems.map(\.kind), ["unpushed"])
        XCTAssertTrue(outcome.problems[0].text.contains("has not been pushed"))
        XCTAssertFalse(runner.ran("gh run list"), "runs are watched for what was pushed, and nothing was")
    }
}
