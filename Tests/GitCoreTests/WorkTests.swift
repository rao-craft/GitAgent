import XCTest
@testable import GitCore

/// `workflow`, `settings` and `mirror`.
final class WorkTests: XCTestCase {
    let folder = "/work/tidegauge"
    let full = "tidewater/tidegauge"

    // MARK: workflow

    func testAWorkflowIsStartedAndItsRunFound() async throws {
        let runner = RecordedRunner().folder()
            .on("gh run list -R \(full) --limit 1", out: Said.runs(Said.run(71)))
            .on("gh workflow run listing.yml", out: "")
            .on("gh run list -R \(full) --limit 5", out: Said.runs(Said.run(71)))
            .on("gh run list -R \(full) --limit 5", out: Said.runs(Said.run(72, status: "queued", conclusion: "", workflow: "Listing", event: "workflow_dispatch"), Said.run(71)))
            .on("gh run view 72 -R \(full)", out: Said.run(72, status: "queued", conclusion: "", workflow: "Listing", event: "workflow_dispatch", jobs: "[]"))
        let outcome = try await gitRun(runner, appear: 5).run(GitRequest(directory: folder, action: .workflow, workflow: "listing.yml"))
        XCTAssertTrue(runner.lines.contains("gh workflow run listing.yml -R \(full) --ref main"), "on the branch the folder is on")
        XCTAssertEqual(outcome.run?.id, 72, "the run that was not there before the start")
        XCTAssertEqual(outcome.did.map(\.kind), ["run"])
        XCTAssertEqual(outcome.did.map(\.state), [.created])
        XCTAssertTrue(outcome.did[0].checked.contains("read run 72 back"))
        XCTAssertTrue(outcome.notes[0].contains("`runs` with `run: 72` and `watch: true` follows it to its end"))
    }

    func testAStartedWorkflowIsWatchedWhenAsked() async throws {
        let view = "gh run view 72 -R \(full)"
        let runner = RecordedRunner()
            .on("gh run list -R \(full) --limit 1", out: Said.runs(Said.run(71)))
            .on("gh workflow run CI")
            .on("gh run list -R \(full) --limit 5", out: Said.runs(Said.run(72, status: "in_progress", conclusion: ""), Said.run(71)))
            .on(view, out: Said.run(72, status: "in_progress", conclusion: "", jobs: "[]"))
            .on(view, out: Said.run(72, jobs: "[]"))
        let outcome = try await gitRun(runner).run(GitRequest(action: .workflow, name: full, branch: "harmonics", workflow: "CI", watch: true))
        XCTAssertTrue(runner.lines.contains("gh workflow run CI -R \(full) --ref harmonics"))
        XCTAssertEqual(outcome.run?.conclusion, "success")
    }

    func testARunThatDoesNotShowUpIsAProblemNotASuccess() async throws {
        let runner = RecordedRunner().folder()
            .on("gh run list -R \(full)", out: Said.runs(Said.run(71)))
            .on("gh workflow run ci.yml")
        let outcome = try await gitRun(runner, appear: 0).run(GitRequest(directory: folder, action: .workflow, workflow: "ci.yml"))
        XCTAssertTrue(outcome.did.isEmpty, "a run that was not read back is not said to be started")
        XCTAssertEqual(outcome.expected, [Wanted(kind: "run", name: "ci.yml")])
        XCTAssertEqual(outcome.problems.map(\.kind), ["run"])
    }

    func testAWorkflowThatIsNotThereOrCannotBeStartedByHandIsRefused() async throws {
        var runner = RecordedRunner().folder().on("gh run list -R \(full)", out: "[]\n")
            .on("gh workflow run", status: 1, err: "could not find any workflows named nothing.yml\n")
        var error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .workflow, workflow: "nothing.yml")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("`list` with `what: workflows`"))
        runner = RecordedRunner().folder().on("gh run list -R \(full)", out: "[]\n")
            .on("gh workflow run", status: 1, err: "could not create workflow dispatch event: HTTP 422: Workflow does not have 'workflow_dispatch' trigger (https://api.github.com/repos/tidewater/tidegauge/actions/workflows/11/dispatches)\n")
        error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .workflow, workflow: "ci.yml")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("has no `workflow_dispatch` trigger"))
        runner = RecordedRunner().folder().on("gh run list -R \(full)", out: "[]\n")
        error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .workflow)))
        XCTAssertTrue(error.description.contains("Which workflow?"))
    }

    // MARK: settings

    func testSettingsAreSetAndReadBack() async throws {
        let runner = RecordedRunner().folder()
            .github(full, Said.repo(full, description: "Reads the tide", topics: ["tides", "old"]))
            .github(full, Said.repo(full, description: "Reads the tide at the pier", topics: ["tides", "python"], homepage: "https://example.invalid/tide"))
            .on("gh repo edit \(full)")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .settings, description: "Reads the tide at the pier",
                                                             topics: ["Tides", "python"], homepage: "https://example.invalid/tide"))
        XCTAssertEqual(runner.calls.first { $0.arguments.prefix(2) == ["repo", "edit"] }?.arguments,
                       ["repo", "edit", full, "--description", "Reads the tide at the pier", "--homepage", "https://example.invalid/tide", "--add-topic", "python", "--remove-topic", "old"],
                       "the topics it has and the list lacks are removed; the ones it has are left")
        XCTAssertFalse(runner.lines.contains { $0.contains("--visibility") }, "who can see it is never a setting")
        XCTAssertEqual(outcome.did.map(\.state), [.updated])
        XCTAssertTrue(outcome.did[0].checked.contains("answered the new description, homepage, topics"))
    }

    func testSettingsThatAlreadyReadAsAskedChangeNothing() async throws {
        let runner = RecordedRunner().folder().github(full, Said.repo(full, description: "Reads the tide", topics: ["tides"]))
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .settings, description: "Reads the tide", topics: ["tides"]))
        XCTAssertEqual(outcome.did.map(\.state), [.unchanged])
        XCTAssertFalse(runner.ran("gh repo edit"))
    }

    func testSettingsThatDoNotReadBackAreNotSaidToBeDone() async throws {
        let runner = RecordedRunner().folder().github(full, Said.repo(full, description: "Reads the tide")).on("gh repo edit \(full)")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .settings, description: "Something else")))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("its description reads \"Reads the tide\""))
    }

    func testSettingsNeedSomethingToSet() async throws {
        let error = await refusal(try await gitRun(RecordedRunner().folder()).run(GitRequest(directory: folder, action: .settings)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Who can see the repository is `visibility`"))
    }

    // MARK: mirror

    func testAMirrorGoesToTheOtherHostAndItsHeadsAreReadBack() async throws {
        let runner = RecordedRunner().folder()
            .on("git config --get remote.gitlab.url", in: folder, status: 1)
            .on("glab api user", out: "{\"username\":\"mara\"}\n")
            .on("glab api groups?min_access_level=30&per_page=100", out: "[{\"full_path\":\"tidewater\"}]\n")
            .on("glab api projects/tidewater%2Ftidegauge", status: 1, err: "ERROR: GET https://gitlab.com/api/v4/projects/tidewater%2Ftidegauge: 404 {message: 404 Project Not Found}.\n")
            .on("glab api projects/tidewater%2Ftidegauge", out: Said.project(full))
            .on("glab repo create \(full)", out: "✓ Created repository tidewater / tidegauge on GitLab: https://gitlab.com/tidewater/tidegauge\n")
            .on("git remote add gitlab").on("git push gitlab")
            .on("git for-each-ref refs/heads", out: "harmonics\t\(Sha.b)\nmain\t\(Sha.a)\n")
            .on("git ls-remote gitlab refs/heads/*", out: "\(Sha.b)\trefs/heads/harmonics\n\(Sha.a)\trefs/heads/main\n")
            .on("git ls-remote gitlab refs/tags/*", out: RecordedRunner.listed("v0.2.0", Sha.b, annotated: true))
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .mirror))
        XCTAssertTrue(runner.lines.contains("glab repo create \(full) --private --skipGitInit"), "private there too unless asked")
        XCTAssertTrue(runner.lines.contains("git remote add gitlab git@gitlab.com:tidewater/tidegauge.git"), "a remote of its own, spelled as origin is")
        XCTAssertTrue(runner.lines.contains("git push gitlab --all"))
        XCTAssertTrue(runner.lines.contains("git push gitlab --tags"))
        XCTAssertFalse(runner.lines.contains { $0.contains("--mirror") || $0.contains("--force") || $0.contains("set-url") }, "nothing on the other side is overwritten, and origin is as it was")
        XCTAssertEqual(outcome.host, .gitlab)
        XCTAssertEqual(outcome.did.map(\.kind), ["repository", "mirror"])
        XCTAssertTrue(outcome.did[1].checked.contains("answered the folder's 2 branch heads, and 1 tag"))
        XCTAssertTrue(outcome.notes[0].contains("`origin` is as it was"))
    }

    func testANameThatHoldsItsOwnerIsTheWholePathAndTheOwnerIsNotPutBeforeItAgain() async throws {
        let runner = RecordedRunner().folder()
            .on("git config --get remote.gitlab.url", in: folder, status: 1)
            .on("glab api user", out: "{\"username\":\"mara\"}\n")
            .on("glab api groups?min_access_level=30&per_page=100", out: "[{\"full_path\":\"tidewater\"}]\n")
            .on("glab api projects/tidewater%2Ftidegauge", status: 1, err: "ERROR: GET https://gitlab.com/api/v4/projects/tidewater%2Ftidegauge: 404 {message: 404 Project Not Found}.\n")
            .on("glab api projects/tidewater%2Ftidegauge", out: Said.project(full))
            .on("glab repo create \(full)", out: "✓ Created repository tidewater / tidegauge on GitLab: https://gitlab.com/tidewater/tidegauge\n")
            .on("git remote add gitlab").on("git push gitlab")
            .on("git for-each-ref refs/heads", out: "main\t\(Sha.a)\n")
            .on("git ls-remote gitlab refs/heads/*", out: "\(Sha.a)\trefs/heads/main\n")
            .on("git ls-remote gitlab refs/tags/*", out: "")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .mirror, host: .gitlab, name: full))
        XCTAssertTrue(runner.lines.contains("glab repo create \(full) --private --skipGitInit"))
        XCTAssertTrue(runner.lines.contains("git remote add gitlab git@gitlab.com:tidewater/tidegauge.git"))
        XCTAssertFalse(runner.lines.contains { $0.contains("tidewater/tidewater") || $0.contains("tidewater%2Ftidewater") }, "the owner is not put before a name that holds it")
        XCTAssertEqual(outcome.repository, full)
    }

    func testAMirrorWhoseHeadsDoNotReadBackIsNotSaidToBeDone() async throws {
        let runner = RecordedRunner().folder()
            .on("git config --get remote.gitlab.url", in: folder, out: "git@gitlab.com:tidewater/tidegauge.git\n")
            .on("glab api user", out: "{\"username\":\"mara\"}\n").on("glab api groups?min_access_level=30&per_page=100", out: "[{\"full_path\":\"tidewater\"}]\n")
            .on("glab api projects/tidewater%2Ftidegauge", out: Said.project(full))
            .on("git push gitlab")
            .on("git for-each-ref refs/heads", out: "main\t\(Sha.a)\n")
            .on("git ls-remote gitlab refs/heads/*", out: "\(Sha.b)\trefs/heads/main\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .mirror)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("does not read main at the commit the folder has"))
        XCTAssertFalse(runner.ran("glab repo create"), "the project was there")
        XCTAssertFalse(runner.ran("git remote add"), "and so was the remote")
    }

    func testAMirrorToTheHostTheFolderIsOnIsRefused() async throws {
        let error = await refusal(try await gitRun(RecordedRunner().folder()).run(GitRequest(directory: folder, action: .mirror, host: .github)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("a mirror goes to the other host"))
    }

    func testAMirrorWithNoMatchingOwnerAsksWhich() async throws {
        let runner = RecordedRunner().folder()
            .on("git config --get remote.gitlab.url", in: folder, status: 1)
            .on("glab api user", out: "{\"username\":\"mara\"}\n").on("glab api groups?min_access_level=30&per_page=100", out: "[{\"full_path\":\"harbor-co\"}]\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .mirror)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Which owner on GitLab? The login there has mara, harbor-co"))
    }
}
