import XCTest
@testable import GitCore

/// `setup`: the host's CLI installed with the line a `device` refusal names, and read back by its version; nothing
/// installed when it is there; each way it cannot be done said with its fix.
final class SetupTests: XCTestCase {
    let folder = "/work/tidegauge"

    func testAnInstalledCLIIsReadBackAndNothingIsInstalled() async throws {
        let runner = RecordedRunner().folder().on("gh --version", out: "gh version 2.103.3 (2026-11-20)\nhttps://github.com/cli/cli/releases/tag/v2.103.3\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, moment: .craft, action: .setup))
        XCTAssertEqual(outcome.cli, CLIFacts(tool: "gh", version: "gh version 2.103.3 (2026-11-20)"))
        XCTAssertEqual(outcome.did, [Did(kind: "cli", name: "gh", state: .unchanged, checked: "`gh --version` answered gh version 2.103.3 (2026-11-20)")])
        XCTAssertEqual(outcome.expected, [Wanted(kind: "cli", name: "gh")])
        XCTAssertFalse(runner.ran("brew"), "nothing is installed over what is there")
    }

    func testTheCLIIsInstalledWithHomebrewAndReadBackByItsVersion() async throws {
        let runner = RecordedRunner().folder()
            .on("gh --version", status: 127, ending: .missing)
            .on("gh --version", out: "gh version 2.103.3 (2026-11-20)\n")
            .on("brew install gh", out: "==> Pouring gh--2.103.3.arm64_tahoe.bottle.tar.gz\n")
        let run = HeldRun(GitRun(runner: runner, limits: GitLimits(call: 5, push: 5, watch: 0, poll: 0, appear: 0, install: 321)))
        let outcome = try await run.run(GitRequest(directory: folder, moment: .craft, action: .setup))
        XCTAssertEqual(outcome.did.first?.state, .created)
        XCTAssertEqual(outcome.did.first?.checked, "`gh --version` answered gh version 2.103.3 (2026-11-20)")
        XCTAssertTrue(try XCTUnwrap(outcome.notes.last).contains("`login` signs it in"))
        let lines = runner.lines.filter { !$0.hasPrefix("git ") }
        XCTAssertEqual(lines, ["gh --version", "brew install gh", "gh --version"], "read, installed, read back")
        XCTAssertEqual(runner.calls.first { $0.tool == "brew" }?.seconds, 321, "an install is given an install's time")
    }

    func testTheFoldersRemoteSaysWhichCLI() async throws {
        let runner = RecordedRunner().folder(origin: "git@gitlab.com:tidewater/pier.git")
            .on("glab --version", status: 127, ending: .missing).on("glab --version", out: "glab 1.80.4 (2026-11-02)\n")
            .on("brew install glab")
        var outcome = try await gitRun(runner).run(GitRequest(directory: folder, moment: .test, action: .setup))
        XCTAssertEqual(outcome.host, .gitlab)
        XCTAssertEqual(outcome.cli?.tool, "glab")
        XCTAssertTrue(runner.ran("brew install glab"))

        let asked = RecordedRunner().folder(origin: "git@gitlab.com:tidewater/pier.git").on("gh --version", out: "gh version 2.103.3\n")
        outcome = try await gitRun(asked).run(GitRequest(directory: folder, moment: .craft, action: .setup, host: .github))
        XCTAssertEqual(outcome.cli?.tool, "gh", "the call's `host` comes first")
    }

    func testNoHomebrewSaysWhereEachCanBeHad() async {
        let runner = RecordedRunner().on("gh --version", status: 127, ending: .missing).on("brew", status: 127, ending: .missing)
        let error = await refusal(try await gitRun(runner).run(GitRequest(action: .setup)))
        XCTAssertEqual(error.kind, .device)
        XCTAssertTrue(error.description.contains("Homebrew (`brew`) is not on the PATH"))
        XCTAssertTrue(error.description.contains("https://brew.sh"))
        XCTAssertTrue(error.description.contains("https://cli.github.com"))
    }

    func testAnInstallThatFailsOrDoesNotReadBackIsRefused() async {
        var runner = RecordedRunner().on("gh --version", status: 127, ending: .missing)
            .on("brew install gh", status: 1, err: "Error: gh: no bottle available!\n")
        var error = await refusal(try await gitRun(runner).run(GitRequest(action: .setup)))
        XCTAssertEqual(error.kind, .device)
        XCTAssertTrue(error.description.contains("`brew install gh` failed: Error: gh: no bottle available!"))

        runner = RecordedRunner().on("gh --version", status: 127, ending: .missing).on("brew install gh")
        error = await refusal(try await gitRun(runner).run(GitRequest(action: .setup)))
        XCTAssertEqual(error.kind, .device)
        XCTAssertTrue(error.description.contains("does not answer on the PATH this agent was started with"), "installed is not said until it reads back")

        runner = RecordedRunner().on("gh --version", status: 127, ending: .missing)
            .on("brew install gh", status: 1, err: "curl: (6) Could not resolve host: ghcr.io\n")
        error = await refusal(try await gitRun(runner).run(GitRequest(action: .setup)))
        XCTAssertEqual(error.kind, .reach)
    }

    func testSetupAndLoginActSoTheyWaitForTheirPlanStep() async {
        for (action, step) in [(GitAction.setup, "install the host's CLI"), (.login, "sign the host's CLI in")] {
            for moment in [GitMoment.sourcing, .strategizing] {
                let runner = RecordedRunner().folder()
                let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, moment: moment, action: action)))
                XCTAssertEqual(error.kind, .call)
                XCTAssertTrue(error.description.contains("Put it in the plan as a step (\"\(step)\")"), "\(action) in \(moment)")
                XCTAssertTrue(runner.lines.isEmpty, "nothing runs")
            }
        }
    }
}
