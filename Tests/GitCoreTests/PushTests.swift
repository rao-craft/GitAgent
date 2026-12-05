import XCTest
@testable import GitCore

/// `push`: the branch the folder is on, sent to its remote and read back with `git ls-remote`; forced only on the
/// person's word and then with a lease; a push that is refused read for what it is.
final class PushTests: XCTestCase {
    let folder = "/work/tidegauge"

    func testAPushIsReadBackAgainstTheLocalHead() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b).remoteHead(Sha.a).on("git push")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .push))
        XCTAssertTrue(runner.lines.contains("git push origin main"))
        XCTAssertEqual(runner.lines.filter { $0.hasPrefix("git ls-remote origin refs/heads/main") }.count, 2, "read before, and read back after")
        XCTAssertEqual(outcome.did, [Did(kind: "push", name: "tidewater/tidegauge@main", state: .updated,
                                         checked: "`git ls-remote origin refs/heads/main` answered aaaaaaa, the local head")])
        XCTAssertEqual(outcome.expected, [Wanted(kind: "push", name: "tidewater/tidegauge@main")])
        XCTAssertTrue(outcome.notes[0].contains("the remote's head is aaaaaaa, the local head"))
        XCTAssertFalse(runner.ran("gh"), "a push needs no host CLI")
    }

    func testNothingIsSentWhenTheRemoteAlreadyHasTheHead() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.a)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .push))
        XCTAssertFalse(runner.ran("git push"))
        XCTAssertEqual(outcome.did.map(\.state), [.unchanged])
        XCTAssertTrue(outcome.notes[0].contains("nothing was pushed"))
    }

    func testABranchTheRemoteLacksIsPushedWithItsUpstreamSet() async throws {
        let runner = RecordedRunner().folder(branch: "harmonics", upstream: false)
            .remoteHead(nil, branch: "harmonics").remoteHead(Sha.a, branch: "harmonics").on("git push")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .push))
        XCTAssertTrue(runner.lines.contains("git push -u origin harmonics"))
        XCTAssertEqual(outcome.did.map(\.state), [.created])
        XCTAssertFalse(runner.ran("gh pr"), "no pull request nobody asked for")
        XCTAssertFalse(runner.ran("git switch"))
        XCTAssertFalse(runner.ran("git checkout"))
    }

    func testAPushGoesToTheBranchTheFolderIsOn() async throws {
        let runner = RecordedRunner().folder()
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .push, branch: "harmonics")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("The folder is on main"))
        XCTAssertTrue(error.description.contains("A new branch is made only when the person asked for one"))
        XCTAssertFalse(runner.ran("git push"))
        XCTAssertFalse(runner.ran("git ls-remote"))
    }

    func testAForcedPushNeedsThePersonsWord() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b)
        let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "push the fix", directory: folder, action: .push, force: true)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("\"force\" is not in what they asked"))
        XCTAssertTrue(error.description.contains("never force on your own"))
        XCTAssertFalse(runner.ran("git push"))
        // With no ask at all there is no word either.
        let none = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .push, force: true)))
        XCTAssertEqual(none.kind, .call)
    }

    func testAForcedPushIsAlwaysWithALease() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b).remoteHead(Sha.a).on("git push")
        let outcome = try await gitRun(runner).run(GitRequest(ask: "I rebased, force push it", directory: folder, action: .push, force: true))
        XCTAssertTrue(runner.lines.contains("git push --force-with-lease origin main"))
        XCTAssertFalse(runner.lines.contains { $0.split(separator: " ").contains("--force") || $0.split(separator: " ").contains("-f") }, "never a bare force")
        XCTAssertTrue(outcome.notes[0].contains("forced with a lease"))
    }

    func testALeaseThatDoesNotHoldIsSaid() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b)
            .on("git push", status: 1, err: "To github.com:tidewater/tidegauge.git\n ! [rejected]        main -> main (stale info)\nerror: failed to push some refs to 'github.com:tidewater/tidegauge.git'\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "force it", directory: folder, action: .push, force: true)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("the remote moved since this folder last fetched it"))
    }

    func testAPushRefusedAtTheKeySaysUnlockTheMac() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b).on("git push", status: 128, err: Said.lockedKey)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .push)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("Unlock the Mac and call again"))
        XCTAssertTrue(error.description.contains("Do not switch credentials or change the remote's address"))
        XCTAssertFalse(runner.ran("git remote set-url"), "the address is never changed to get around a key")
        XCTAssertFalse(runner.ran("gh auth"))
        XCTAssertEqual(runner.lines.filter { $0.hasPrefix("git push") }.count, 1, "not tried again")
    }

    func testARemoteThatCannotBeReadAtTheKeyIsTheSameRefusal() async throws {
        let runner = RecordedRunner().folder().on("git ls-remote origin refs/heads/main", status: 128, err: Said.lockedKey)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .push)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("Unlock the Mac"))
        XCTAssertFalse(runner.ran("git push"))
    }

    func testARejectedPushSaysWhatTheRemoteHas() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b).on("git push", status: 1, err: Said.rejected)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .push)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("the remote has commits this folder does not"))
        XCTAssertTrue(error.description.contains("a forced push, which needs the person's word"))
        XCTAssertFalse(runner.lines.contains { $0.contains("--force") }, "a rejection is never answered with force")
    }

    func testARepositoryThatIsNotThereSaysCreate() async throws {
        let runner = RecordedRunner().folder()
            .on("git ls-remote origin refs/heads/main", status: 128, err: "ERROR: Repository not found.\nfatal: Could not read from remote repository.\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .push)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Call `create` to make it"))
    }

    func testAProtectedBranchSaysOpenAPullRequest() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b)
            .on("git push", status: 1, err: "remote: error: GH006: Protected branch update failed for refs/heads/main.\n ! [remote rejected] main -> main (protected branch hook declined)\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .push)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("open a pull request with `pr`"))
    }

    func testAPushThatExitsCleanAndDoesNotReadBackIsNotSaidToBeDone() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b).on("git push")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .push)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("exited clean"))
        XCTAssertTrue(error.description.contains("reads bbbbbbb where the local head is aaaaaaa"))
    }

    func testAPushThatDoesNotAnswerIsEnded() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b).on("git push", status: 124, ending: .timedOut)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .push)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("did not answer in time and was ended"))
    }

    func testFilesNotCommittedAreAProblemBesideThePush() async throws {
        let runner = RecordedRunner().folder(uncommitted: 2).remoteHead(Sha.b).remoteHead(Sha.a).on("git push")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .push))
        XCTAssertEqual(outcome.did.count, 1)
        XCTAssertEqual(outcome.problems.map(\.kind), ["uncommitted"])
        XCTAssertTrue(outcome.problems[0].text.contains("2 changed files are not committed"))
        XCTAssertFalse(runner.ran("git add"), "nothing is committed for the person")
        XCTAssertFalse(runner.ran("git commit"))
    }

    func testNoBranchNoCommitAndNoRemoteAreEachRefused() async throws {
        var error = await refusal(try await gitRun(RecordedRunner().folder(branch: nil)).run(GitRequest(directory: folder, action: .push)))
        XCTAssertTrue(error.description.contains("the head is detached"))
        error = await refusal(try await gitRun(RecordedRunner().folder(head: nil)).run(GitRequest(directory: folder, action: .push)))
        XCTAssertTrue(error.description.contains("Commit first"))
        error = await refusal(try await gitRun(RecordedRunner().folder(origin: nil)).run(GitRequest(directory: folder, action: .push)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Call `create` first"))
        error = await refusal(try await gitRun(RecordedRunner().folder(origin: "https://codeberg.org/mara/tidegauge.git")).run(GitRequest(directory: folder, action: .push)))
        XCTAssertTrue(error.description.contains("neither GitHub nor GitLab"))
    }

    func testTheRouteIsKeptOnceThePushIsReadBack() async throws {
        let support = try scratch("push-support")
        defer { try? FileManager.default.removeItem(at: support) }
        let routes = try XCTUnwrap(Routes(support: support.path))
        let runner = RecordedRunner().folder().remoteHead(Sha.b).remoteHead(Sha.a).on("git push")
        _ = try await gitRun(runner, routes: routes).run(GitRequest(directory: folder, action: .push))
        XCTAssertEqual(routes.all().map { "\($0.folder) \($0.host.rawValue) \($0.owner)/\($0.name)" }, ["/work/tidegauge github tidewater/tidegauge"])
        XCTAssertEqual(routes.file.lastPathComponent, "routes.json")
    }
}
