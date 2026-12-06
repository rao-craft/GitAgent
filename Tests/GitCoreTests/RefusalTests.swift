import XCTest
@testable import GitCore

/// What stands between a call and any answer, each as a refusal of its kind that names its fix: a CLI that is not
/// installed, no login, a host out of reach, a call that does not answer, a push git refuses.
final class RefusalTests: XCTestCase {
    let folder = "/work/tidegauge"

    func testACLIThatIsNotInstalledSaysHowToGetIt() async throws {
        var runner = RecordedRunner().folder().on("gh", status: 127, ending: .missing)
        var error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .status)))
        XCTAssertEqual(error.kind, .device)
        XCTAssertTrue(error.description.contains("`gh` is not on the PATH"))
        XCTAssertTrue(error.description.contains("Call `setup` to install it, or run `brew install gh` in a terminal"))
        XCTAssertTrue(error.description.contains("call `login`, or run `gh auth login`"))

        runner = RecordedRunner().folder(origin: "git@gitlab.com:tidewater/pier.git").on("glab", status: 127, ending: .missing)
        error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .status)))
        XCTAssertEqual(error.kind, .device)
        XCTAssertTrue(error.description.contains("brew install glab"))
        XCTAssertFalse(runner.ran("brew"), "the fix is named, not run")
    }

    func testNoLoginSaysHowToSignIn() async throws {
        var runner = RecordedRunner().folder().on("gh", status: 4, err: Said.signedOut)
        var error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .status)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("Call `login` to sign it in (it opens a sign-in page for the person, or uses a GH_TOKEN the host holds), or run `gh auth login` in a terminal"))
        XCTAssertFalse(runner.ran("gh auth"), "a call that only reads never signs in: `login` does")

        runner = RecordedRunner().folder(origin: "git@gitlab.com:tidewater/pier.git")
            .on("glab", status: 1, err: "ERROR: GET https://gitlab.com/api/v4/projects/tidewater%2Fpier: 401 {message: 401 Unauthorized}.\n")
        error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .status)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("glab auth login"))
        XCTAssertTrue(error.description.contains("with a GITLAB_TOKEN the host holds, which it asks the person for by name"))
    }

    func testAHostOutOfReachIsSaid() async throws {
        let runner = RecordedRunner().folder().on("gh", status: 1, err: "error connecting to api.github.com\ncheck your internet connection or https://githubstatus.com\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .status)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("GitHub is out of reach"))
        XCTAssertEqual(runner.lines.filter { $0.hasPrefix("gh ") }.count, 1, "not tried again")
    }

    func testACallThatDoesNotAnswerIsEndedAndSaid() async throws {
        let runner = RecordedRunner().folder().on("gh", status: 124, ending: .timedOut)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .status)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("`gh repo view tidewater/tidegauge` did not answer in 5 seconds and was ended"))
    }

    func testEveryCallCarriesATimeLimit() async throws {
        let runner = RecordedRunner().folder().remoteHead(Sha.b).remoteHead(Sha.a).on("git push")
            .github("tidewater/tidegauge", Said.repo("tidewater/tidegauge"))
        let run = HeldRun(GitRun(runner: runner, limits: GitLimits(call: 7, push: 31, watch: 0, poll: 0, appear: 0)))
        _ = try await run.run(GitRequest(directory: folder, action: .push))
        _ = try await run.run(GitRequest(directory: folder, action: .show))
        XCTAssertTrue(runner.calls.allSatisfy { $0.seconds > 0 })
        XCTAssertEqual(runner.calls.first { $0.arguments.first == "push" }?.seconds, 31, "a push is given a push's time")
        XCTAssertEqual(runner.calls.first { $0.tool == "gh" }?.seconds, 7)
    }

    func testGitMissingIsTheMachines() async throws {
        let runner = RecordedRunner().on("git", status: 127, ending: .missing)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .status)))
        XCTAssertEqual(error.kind, .device)
        XCTAssertTrue(error.description.contains("xcode-select --install"))
    }

    func testAnExitNobodyExpectedCarriesTheCLIsOwnWordsAndWhoseItIs() {
        let cli = HostCLI(host: .github, runner: RecordedRunner(), limits: .standard)
        var error = cli.failure(CommandResult(status: 1, err: "HTTP 502: Bad Gateway (https://api.github.com/graphql)\n"), doing: "Reading tidewater/tidegauge")
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("failed on GitHub's side"))
        error = cli.failure(CommandResult(status: 1, err: "HTTP 403: Resource not accessible by integration\n"), doing: "Changing the settings of tidewater/tidegauge")
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("this GitHub login is not allowed to"))
        error = cli.failure(CommandResult(status: 1, err: "unknown flag: --frobnicate\n"), doing: "Listing the runs of tidewater/tidegauge")
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("`gh` said: unknown flag: --frobnicate"))
    }

    func testACommandIsShownByItsFirstWordsNeverWhatItCarried() {
        let shown = HostCLI.shown(Command("gh", ["pr", "create", "-R", "tidewater/tidegauge", "--body", "a long body the person wrote"]))
        XCTAssertEqual(shown, "gh pr create -R")
    }

    func testAPushThatIsRefusedIsReadForWhatItIs() {
        func read(_ err: String, host: GitHost? = .github) -> GitError {
            PushFailure.read(CommandResult(status: 128, err: err), host: host, remote: "tidewater/tidegauge", doing: "The push of main to tidewater/tidegauge")
        }
        XCTAssertEqual(read(Said.lockedKey).kind, .reach)
        XCTAssertTrue(read("sign_and_send_pubkey: signing failed for ED25519: agent refused operation\n").description.contains("Unlock the Mac"))
        XCTAssertTrue(read("Host key verification failed.\n").description.contains("Do not switch credentials"))
        XCTAssertEqual(read("remote: Repository not found.\nfatal: repository 'https://github.com/tidewater/tidegauge.git/' not found\n").kind, .call)
        XCTAssertEqual(read(Said.rejected).kind, .call)
        XCTAssertEqual(read("fatal: unable to access 'https://github.com/tidewater/tidegauge.git/': Could not resolve host: github.com\n").kind, .reach)
        let login = read("fatal: could not read Username for 'https://github.com': terminal prompts disabled\n")
        XCTAssertEqual(login.kind, .reach)
        XCTAssertTrue(login.description.contains("gh auth setup-git"))
        XCTAssertTrue(read("fatal: Authentication failed for 'https://gitlab.com/tidewater/pier.git/'\n", host: .gitlab).description.contains("glab auth setup-git"))
        let other = read("fatal: pack exceeds maximum allowed size\n")
        XCTAssertEqual(other.kind, .call)
        XCTAssertTrue(other.description.contains("git said: fatal: pack exceeds maximum allowed size"))
    }

    func testARefusalIsAKindAndReasonsThatAreItsWords() {
        let error = GitError(.call, ["Which owner?", "Say it with `owner`."])
        XCTAssertEqual(error.description, "Which owner?\nSay it with `owner`.")
        XCTAssertEqual(GitError.device("x").kind.rawValue, "device")
        XCTAssertEqual(GitError.reach("x").kind.rawValue, "reach")
        XCTAssertEqual(GitError.input("x").kind.rawValue, "input")
    }
}
