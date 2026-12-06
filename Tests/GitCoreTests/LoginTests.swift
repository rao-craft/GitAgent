import XCTest
@testable import GitCore

/// `login`: the CLI's login read first; on GitHub its own sign-in started detached and answered at once with the page
/// and code; a token the host holds given on the CLI's standard input alone; on GitLab a token asked for by name; the
/// login read back by the CLI's own status, from a later `login` or `status`; git's credential helper made `gh`'s after a
/// login it made, on https.
final class LoginTests: XCTestCase {
    let folder = "/work/tidegauge"
    let status = "gh auth status --active --hostname github.com"
    let web = "gh auth login --web --hostname github.com"
    let scheme = "gh config get git_protocol -h github.com"
    let helpers = "git config --global --get-all credential.https://github.com.helper"
    let setupGit = "gh auth setup-git --hostname github.com"
    /// What `git config --get-all` lists once `gh auth setup-git` ran: the empty helper that clears the ones before it,
    /// then `gh`'s own.
    let ghHelper = "\n!/opt/homebrew/bin/gh auth git-credential\n"
    /// A made-up token: nothing real is ever handed to a test.
    let token = "tok_madeup_0123456789"

    var support: URL!

    override func setUpWithError() throws { support = try scratch("git-signin") }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: support) }

    func run(_ runner: RecordedRunner, token: String? = nil, signin: Double = 20) -> HeldRun {
        HeldRun(GitRun(runner: runner, signins: Signins(support: support.path),
                       limits: GitLimits(call: 5, push: 5, watch: 0, poll: 0, appear: 0, signin: signin), token: { name in name == "GH_TOKEN" || name == "GITLAB_TOKEN" ? token : nil }))
    }

    func login(_ host: GitHost? = nil) -> GitRequest { GitRequest(directory: folder, moment: .craft, action: .login, host: host) }

    func testASignedInCLIIsReadBackAndNothingIsStarted() async throws {
        let runner = RecordedRunner().on(status, out: Said.authStatus())
        let outcome = try await run(runner).run(login(.github))
        XCTAssertEqual(outcome.signin, SigninFacts(host: .github, state: .signedIn, user: "mara"))
        XCTAssertEqual(outcome.did, [Did(kind: "login", name: "github.com", state: .unchanged, checked: "`\(status)` answered: signed in as mara")])
        XCTAssertEqual(outcome.expected, [Wanted(kind: "login", name: "github.com")])
        XCTAssertFalse(runner.ran("gh auth login"))
        XCTAssertFalse(runner.lines.contains { $0.contains("--show-token") || $0.contains("auth token") }, "the token is never read")
        XCTAssertFalse(runner.ran(setupGit) || runner.ran(helpers), "a login that was already there leaves git as it is")
    }

    func testGitHubsSignInIsStartedDetachedAndAnsweredWithItsPageAndCode() async throws {
        let runner = RecordedRunner().on(status, status: 1, err: Said.authSignedOut).onStart(web, out: Said.webSignin, pid: 501)
        let outcome = try await run(runner).run(login())
        let signin = try XCTUnwrap(outcome.signin)
        XCTAssertEqual(signin.state, .waiting)
        XCTAssertEqual(signin.url, "https://github.com/login/device")
        XCTAssertEqual(signin.code, "WDJB-MJHT")
        XCTAssertTrue(outcome.did.isEmpty, "nothing is said done while the person has yet to finish")
        XCTAssertEqual(outcome.expected, [Wanted(kind: "login", name: "github.com")], "the login stays owed")
        XCTAssertEqual(outcome.problems.map(\.kind), ["signin"])
        XCTAssertTrue(try XCTUnwrap(outcome.notes.first).hasPrefix("Open https://github.com/login/device and enter WDJB-MJHT to sign `gh` in to GitHub"))
        let started = try XCTUnwrap(runner.calls.first { $0.line == web })
        XCTAssertEqual(started.directory, support.appendingPathComponent("signin").path, "started in the agent's own folder")
        let kept = try XCTUnwrap(Signins(support: support.path)?.read(.github))
        XCTAssertEqual(kept.pid, 501)
        XCTAssertEqual(kept.code, "WDJB-MJHT")
        XCTAssertTrue(runner.alive(501), "it goes on waiting after the call has answered")
    }

    func testASecondLoginWhileItWaitsSaysTheSamePageAndStartsNothing() async throws {
        let runner = RecordedRunner().on(status, status: 1, err: Said.authSignedOut).onStart(web, out: Said.webSignin, pid: 501)
        _ = try await run(runner).run(login())
        let again = try await run(runner).run(login())
        XCTAssertEqual(again.signin?.state, .waiting)
        XCTAssertEqual(again.signin?.code, "WDJB-MJHT")
        XCTAssertEqual(runner.lines.filter { $0 == web }.count, 1, "one sign-in, said twice")
    }

    func testALoginAfterThePersonFinishedReadsItBackAndForgetsTheSignIn() async throws {
        let runner = RecordedRunner().on(status, status: 1, err: Said.authSignedOut).onStart(web, out: Said.webSignin, pid: 501)
        _ = try await run(runner).run(login())
        let log = Signins(support: support.path)!.log(.github).path
        runner.end(501, log: log, out: "✓ Authentication complete.\n✓ Logged in as mara\n")
        runner.now(status, out: Said.authStatus())
        runner.on(scheme, out: "https\n").on(helpers, status: 1).on(helpers, out: ghHelper).on(setupGit)
        let outcome = try await run(runner).run(login())
        XCTAssertEqual(outcome.did, [Did(kind: "login", name: "github.com", state: .created, checked: "`\(status)` answered: signed in as mara")])
        XCTAssertEqual(outcome.signin?.state, .signedIn)
        XCTAssertTrue(try XCTUnwrap(outcome.notes.first).contains("the person finished the sign-in page"))
        XCTAssertTrue(index(of: helpers, in: runner) < index(of: setupGit, in: runner), "git's helpers read before they are changed")
        XCTAssertEqual(runner.lines.filter { $0 == helpers }.count, 2, "and read back after")
        XCTAssertTrue(try XCTUnwrap(outcome.notes.last).contains("`gh auth setup-git` made `gh` git's credential helper for https://github.com"))
        XCTAssertTrue(outcome.problems.isEmpty)
        XCTAssertNil(Signins(support: support.path)?.read(.github), "read back, then forgotten")
        XCTAssertFalse(FileManager.default.fileExists(atPath: log))
        XCTAssertTrue(runner.stopped.isEmpty, "a sign-in that ended is not signalled")
    }

    func testStatusReadsBackASignInThatWaitsAndOneThatEnded() async throws {
        let runner = RecordedRunner().folder().on(status, status: 1, err: Said.authSignedOut).onStart(web, out: Said.webSignin, pid: 501)
            .on("gh repo view tidewater/tidegauge --json", status: 4, err: Said.signedOut)
        _ = try await run(runner).run(login())
        var outcome = try await run(runner).run(GitRequest(directory: folder, moment: .sourcing))
        XCTAssertEqual(outcome.signin?.state, .waiting, "while it waits, status says it again")
        XCTAssertEqual(outcome.folder?.branch, "main", "with what the folder says")
        XCTAssertEqual(outcome.problems.map(\.kind), ["signin", "reach"], "a host that will not answer without the login is said, not refused")

        runner.end(501)
        runner.now(status, out: Said.authStatus())
        runner.on(helpers, out: ghHelper)
        runner.now("gh repo view tidewater/tidegauge --json", out: Said.repo("tidewater/tidegauge")).remoteHead(Sha.a)
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)/check-runs", out: Said.checks()).on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)/status", out: Said.noStatuses)
        outcome = try await run(runner).run(GitRequest(directory: folder, moment: .sourcing))
        XCTAssertEqual(outcome.signin, SigninFacts(host: .github, state: .signedIn, user: "mara", started: outcome.signin?.started))
        XCTAssertTrue(try XCTUnwrap(outcome.notes.first).contains("signed in to GitHub as mara: the person finished the sign-in"))
        XCTAssertEqual(outcome.remote?.repository, "tidewater/tidegauge")
        XCTAssertNil(Signins(support: support.path)?.read(.github))
        XCTAssertFalse(runner.ran(setupGit), "git already pushes with gh's login: nothing changed")
        outcome = try await run(runner).run(GitRequest(directory: folder, moment: .sourcing))
        XCTAssertNil(outcome.signin, "read back once")

        let ended = RecordedRunner().folder().on(status, status: 1, err: Said.authSignedOut).onStart(web, out: Said.webSignin, pid: 502)
            .on("gh repo view tidewater/tidegauge --json", status: 4, err: Said.signedOut)
        _ = try await run(ended).run(login())
        ended.end(502, log: Signins(support: support.path)!.log(.github).path, out: "error: the device code has expired\n")
        let error = await refusal(try await run(ended).run(GitRequest(directory: folder, moment: .craft)))
        XCTAssertEqual(error.kind, .reach, "with no sign-in waiting, a host with no login is a refusal again")
        XCTAssertTrue(error.description.contains("Call `login`"))
        XCTAssertNil(Signins(support: support.path)?.read(.github), "the one that ended was read and forgotten first")
    }

    func testAnEndedSignInIsSaidInStatusWithWhatToDo() async throws {
        let runner = RecordedRunner().folder(origin: nil).on(status, status: 1, err: Said.authSignedOut)
        try Signins(support: support.path)!.keep(Signins.Record(host: .github, pid: 503, url: "https://github.com/login/device", code: "WDJB-MJHT",
                                                                started: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-60))))
        let outcome = try await run(runner).run(GitRequest(directory: folder, moment: .craft))
        XCTAssertEqual(outcome.signin?.state, .ended)
        XCTAssertEqual(outcome.problems.map(\.kind), ["signin"])
        XCTAssertTrue(try XCTUnwrap(outcome.problems.first?.text).contains("ended without a login"))
        XCTAssertTrue(try XCTUnwrap(outcome.problems.first?.text).contains("Call `login` to start another"))
    }

    func testAHeldTokenGoesOnTheCLIsStandardInputAloneAndIsReadBack() async throws {
        let runner = RecordedRunner().on(status, status: 1, err: Said.authSignedOut).on(status, out: Said.authStatus())
            .on("gh auth login --hostname github.com --with-token").on(scheme, out: "ssh\n")
        // A sign-in page still waiting from before: the token the person chose wins, and the page is stopped.
        runner.running(504)
        try Signins(support: support.path)!.keep(Signins.Record(host: .github, pid: 504, url: "https://github.com/login/device", code: "WDJB-MJHT",
                                                                started: ISO8601DateFormatter().string(from: Date())))
        let outcome = try await run(runner, token: token).run(login())
        XCTAssertEqual(outcome.did, [Did(kind: "login", name: "github.com", state: .created, checked: "`\(status)` answered: signed in as mara")])
        XCTAssertTrue(try XCTUnwrap(outcome.notes.last).contains("with the GH_TOKEN the host holds, given on the CLI's standard input"))
        let given = try XCTUnwrap(runner.calls.first { $0.line.hasPrefix("gh auth login") })
        XCTAssertEqual(given.input?.data, Data((token + "\n").utf8), "the token is the command's standard input")
        XCTAssertFalse(runner.calls.contains { call in call.arguments.contains { $0.contains(token) } }, "and never an argument")
        XCTAssertFalse("\(given)".contains(token), "a command printed never shows it")
        XCTAssertFalse(String(reflecting: given).contains(token))
        var dumped = ""
        dump(given, to: &dumped)
        XCTAssertFalse(dumped.contains(token))
        XCTAssertFalse("\(outcome)".contains(token), "nothing the call answers holds it")
        XCTAssertEqual(runner.stopped, [504])
        XCTAssertNil(Signins(support: support.path)?.read(.github))
        XCTAssertFalse(runner.ran(setupGit) || runner.ran(helpers), "remotes written over ssh: git is left as it is")
    }

    func testATokenTheHostRefusedIsAskedForAgainByName() async throws {
        let runner = RecordedRunner().on(status, status: 1, err: Said.authSignedOut)
            .on("gh auth login --hostname github.com --with-token", status: 1, err: "error validating token: HTTP 401: Bad credentials (https://api.github.com/)\n")
        let outcome = try await run(runner, token: token).run(login())
        XCTAssertEqual(outcome.signin, SigninFacts(host: .github, state: .asked, url: GitHost.github.secret.url, secret: "GH_TOKEN"))
        XCTAssertTrue(try XCTUnwrap(outcome.notes.first).contains("GitHub refused the GH_TOKEN the host holds"))
        XCTAssertTrue(try XCTUnwrap(outcome.notes.first).contains("Never ask for it in the conversation"))
        XCTAssertTrue(outcome.did.isEmpty)
        XCTAssertFalse(runner.ran(web), "the person chose a token: no page is started instead")
    }

    func testGitLabSignsInWithAHeldTokenOnStandardInput() async throws {
        let runner = RecordedRunner().on("glab auth status --hostname gitlab.com", status: 1, err: Said.glabSignedOut)
            .on("glab auth status --hostname gitlab.com", err: Said.glabStatus).on("glab auth login --hostname gitlab.com --stdin")
        let outcome = try await run(runner, token: token).run(login(.gitlab))
        XCTAssertEqual(outcome.did, [Did(kind: "login", name: "gitlab.com", state: .created, checked: "`glab auth status --hostname gitlab.com` answered: signed in as mara")])
        XCTAssertEqual(runner.calls.first { $0.line == "glab auth login --hostname gitlab.com --stdin" }?.input, CommandInput(token))
        XCTAssertFalse(runner.lines.contains { $0.contains(token) || $0.contains("--token") })
        XCTAssertFalse(runner.ran("git config"), "glab is given no credential helper to set")
    }

    func testGitLabWithNoTokenAsksForItByName() async throws {
        let runner = RecordedRunner().on("glab auth status --hostname gitlab.com", status: 1, err: Said.glabSignedOut)
        let outcome = try await run(runner).run(login(.gitlab))
        XCTAssertEqual(outcome.signin, SigninFacts(host: .gitlab, state: .asked, url: GitHost.gitlab.secret.url, secret: "GITLAB_TOKEN"))
        XCTAssertTrue(try XCTUnwrap(outcome.notes.first).contains("The person enters GITLAB_TOKEN into the host when it asks"))
        XCTAssertEqual(outcome.problems.map(\.kind), ["signin"])
        XCTAssertEqual(runner.lines, ["glab auth status --hostname gitlab.com"], "nothing is started: glab has no page to sign in at without a terminal")
    }

    func testASignInThatPrintsNoPageIsEndedAndSaid() async throws {
        let runner = RecordedRunner().on(status, status: 1, err: Said.authSignedOut).onStart(web, out: "", pid: 505)
        let error = await refusal(try await run(runner, signin: 0.3).run(login()))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("printed no page to open in 0 seconds and was ended"))
        XCTAssertTrue(error.description.contains("run `gh auth login` in a terminal"))
        XCTAssertEqual(runner.stopped, [505], "nothing is left waiting")
        XCTAssertNil(Signins(support: support.path)?.read(.github))
    }

    func testASignInThatEndsAtOnceIsSaidInItsOwnWords() async throws {
        let runner = RecordedRunner().on(status, status: 1, err: Said.authSignedOut)
            .onStart(web, out: "error connecting to github.com\ncheck your internet connection or https://githubstatus.com\n", pid: 506, ends: true)
        var error = await refusal(try await run(runner).run(login()))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("GitHub is out of reach"))

        let failed = RecordedRunner().on(status, status: 1, err: Said.authSignedOut).onStart(web, out: Said.webSignin + "error: authorization failed\n", pid: 507, ends: true)
        error = await refusal(try await run(failed).run(login()))
        XCTAssertTrue(error.description.contains("ended before the person could sign in: error: authorization failed"))
        XCTAssertNil(Signins(support: support.path)?.read(.github))
    }

    func testASignInPastItsCodesLifeIsNeverSignalledAndAnotherIsStarted() async throws {
        let runner = RecordedRunner().on(status, status: 1, err: Said.authSignedOut).onStart(web, out: Said.webSignin, pid: 509)
        runner.running(508)   // the old id, now some other process of the person's
        try Signins(support: support.path)!.keep(Signins.Record(host: .github, pid: 508, url: "https://github.com/login/device", code: "OLDC-ODE1",
                                                                started: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-1_200))))
        let outcome = try await run(runner).run(login())
        XCTAssertEqual(outcome.signin?.code, "WDJB-MJHT")
        XCTAssertTrue(outcome.notes.contains { $0.contains("ended without a login: a new one is started") })
        XCTAssertTrue(runner.stopped.isEmpty, "an id past its code's life is not this agent's to signal")
        XCTAssertEqual(Signins(support: support.path)?.read(.github)?.pid, 509)
    }

    // MARK: git's credential helper

    func testASetupGitThatDoesNotReadBackIsAProblemBesideTheLogin() async throws {
        let runner = RecordedRunner().on(status, status: 1, err: Said.authSignedOut).on(status, out: Said.authStatus())
            .on("gh auth login --hostname github.com --with-token").on(scheme, out: "https\n")
            .on(helpers, out: "osxkeychain\n").on(setupGit)
        let outcome = try await run(runner, token: token).run(login())
        XCTAssertEqual(outcome.did.map(\.state), [.created], "the login itself is done")
        XCTAssertEqual(outcome.problems.map(\.kind), ["credential"])
        XCTAssertTrue(try XCTUnwrap(outcome.problems.first?.text).contains("does not name `gh`"))
        XCTAssertTrue(try XCTUnwrap(outcome.problems.first?.text).contains("run `gh auth setup-git` in a terminal"))

        let failed = RecordedRunner().on(status, status: 1, err: Said.authSignedOut).on(status, out: Said.authStatus())
            .on("gh auth login --hostname github.com --with-token").on(scheme, out: "https\n")
            .on(helpers, status: 1).on(setupGit, status: 1, err: "error: could not write the git config\n")
        let said = try await run(failed, token: token).run(login())
        XCTAssertEqual(said.did.map(\.state), [.created])
        XCTAssertEqual(said.problems.map(\.kind), ["credential"])
        XCTAssertTrue(try XCTUnwrap(said.problems.first?.text).contains("`gh auth setup-git` failed: error: could not write the git config"))
    }

    func testWhileNothingMayChangeALoginGitCannotPushWithIsKeptForLogin() async throws {
        let runner = RecordedRunner().folder(origin: nil).on(status, out: Said.authStatus()).on(scheme, out: "https\n")
            .on(helpers, status: 1)
        try Signins(support: support.path)!.keep(Signins.Record(host: .github, pid: 511, url: "https://github.com/login/device", code: "WDJB-MJHT",
                                                                started: ISO8601DateFormatter().string(from: Date())))
        let gathering = try await run(runner).run(GitRequest(directory: folder, moment: .sourcing))
        XCTAssertEqual(gathering.signin?.state, .signedIn)
        XCTAssertEqual(gathering.problems.map(\.kind), ["credential"])
        XCTAssertTrue(try XCTUnwrap(gathering.problems.first?.text).contains("put `login` in the plan"))
        XCTAssertFalse(runner.ran(setupGit), "nothing changes while a turn gathers")
        XCTAssertNotNil(Signins(support: support.path)?.read(.github), "kept for the login that finishes it")

        runner.on(helpers, out: ghHelper).on(setupGit)
        let done = try await run(runner).run(login())
        XCTAssertEqual(done.did.map(\.state), [.created])
        XCTAssertTrue(runner.ran(setupGit))
        XCTAssertTrue(done.problems.isEmpty)
        XCTAssertNil(Signins(support: support.path)?.read(.github))
    }

    func testGitsHelpersAreReadForTheCLIsOwnAfterTheLastEmptyOne() {
        XCTAssertTrue(GitRun.helps("gh", ghHelper))
        XCTAssertTrue(GitRun.helps("gh", "!gh auth git-credential\n"))
        XCTAssertTrue(GitRun.helps("gh", "\n!'/Users/mara/Tools and Bits/gh' auth git-credential\n"), "a path gh quoted")
        XCTAssertFalse(GitRun.helps("gh", "osxkeychain\n"))
        XCTAssertFalse(GitRun.helps("gh", "!/opt/homebrew/bin/gh auth git-credential\n\nosxkeychain\n"), "an empty helper after it clears it")
        XCTAssertFalse(GitRun.helps("gh", "!/opt/homebrew/bin/glab auth git-credential\n"))
        XCTAssertFalse(GitRun.helps("gh", ""))
    }

    // MARK: status with a sign-in and no repository

    func testStatusInAFolderThatIsNotARepositoryStillSaysTheSignInReadBack() async throws {
        // A new project with no `git init` yet: the person signed in so they could make its repository.
        let runner = RecordedRunner().on(status, out: Said.authStatus()).on(scheme, out: "https\n").on(helpers, out: ghHelper)
        try Signins(support: support.path)!.keep(Signins.Record(host: .github, pid: 512, url: "https://github.com/login/device", code: "WDJB-MJHT",
                                                                started: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-60))))
        let outcome = try await run(runner).run(GitRequest(directory: folder, moment: .craft))
        XCTAssertEqual(outcome.signin?.state, .signedIn)
        XCTAssertEqual(outcome.signin?.user, "mara")
        XCTAssertTrue(outcome.notes.contains { $0.contains("signed in to GitHub as mara: the person finished the sign-in") })
        XCTAssertEqual(outcome.problems.map(\.kind), ["call"])
        XCTAssertTrue(try XCTUnwrap(outcome.problems.first?.text).contains("is not a git repository"))
        XCTAssertNil(outcome.folder)
        XCTAssertNil(Signins(support: support.path)?.read(.github), "read back, then forgotten")

        // While it still waits, the page and code are said whatever the folder is; with no folder at all, too.
        let waiting = RecordedRunner()
        waiting.running(513)
        try Signins(support: support.path)!.keep(Signins.Record(host: .github, pid: 513, url: "https://github.com/login/device", code: "WDJB-MJHT",
                                                                started: ISO8601DateFormatter().string(from: Date())))
        for request in [GitRequest(directory: folder, moment: .craft), GitRequest(moment: .craft)] {
            let said = try await run(waiting).run(request)
            XCTAssertEqual(said.signin?.state, .waiting)
            XCTAssertEqual(said.signin?.code, "WDJB-MJHT")
            XCTAssertEqual(said.problems.map(\.kind), ["signin", "call"])
        }

        // With no sign-in read back, a folder that is not a repository is the refusal it always was.
        let error = await refusal(try await gitRun(RecordedRunner()).run(GitRequest(directory: "/work/other", moment: .craft)))
        XCTAssertEqual(error.kind, .call)
    }

    func testASignInWhoseLoginCannotBeReadIsKept() async throws {
        let runner = RecordedRunner().on("gh", status: 127, ending: .missing)
        try Signins(support: support.path)!.keep(Signins.Record(host: .github, pid: 514, url: "https://github.com/login/device", code: "WDJB-MJHT",
                                                                started: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-60))))
        let error = await refusal(try await run(runner).run(GitRequest(directory: folder, moment: .craft)))
        XCTAssertEqual(error.kind, .device)
        XCTAssertNotNil(Signins(support: support.path)?.read(.github), "not forgotten before its login was read")
    }

    func testAMissingCLISaysCallSetup() async {
        let runner = RecordedRunner().on("gh", status: 127, ending: .missing)
        let error = await refusal(try await run(runner).run(login(.github)))
        XCTAssertEqual(error.kind, .device)
        XCTAssertTrue(error.description.contains("Call `setup` to install it"))
    }

    func testWithNoFolderFromTheHostTheSignInRunsAndNothingIsKept() async throws {
        let runner = RecordedRunner().on(status, status: 1, err: Said.authSignedOut).onStart(web, out: Said.webSignin, pid: 510)
        let run = HeldRun(GitRun(runner: runner, limits: GitLimits(call: 5, push: 5, watch: 0, poll: 0, appear: 0)))
        let outcome = try await run.run(GitRequest(action: .login))
        XCTAssertEqual(outcome.signin?.state, .waiting)
        XCTAssertEqual(outcome.signin?.code, "WDJB-MJHT")
        let started = try XCTUnwrap(runner.calls.first { $0.line == web }?.directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: URL(fileURLWithPath: started).appendingPathComponent("github.json").path), "no record without the host's folder")
    }

    func testWhatASignInPrintsIsReadForItsPageCodeAndUser() {
        XCTAssertEqual(SigninLog.code(in: Said.webSignin), "WDJB-MJHT")
        XCTAssertEqual(SigninLog.url(in: Said.webSignin), "https://github.com/login/device")
        XCTAssertEqual(SigninLog.url(in: "! warning: see https://example.com/notes.\nOpen this URL to continue in your web browser: https://example.com/device.\n"),
                       "https://example.com/device", "the line that says to open it wins, its full stop left off")
        XCTAssertNil(SigninLog.url(in: "! First copy your one-time code: WDJB-MJHT\n"))
        XCTAssertEqual(SigninLog.user(in: Said.authStatus("quill-press")), "quill-press")
        XCTAssertEqual(SigninLog.user(in: Said.glabStatus), "mara")
        XCTAssertEqual(SigninLog.user(in: "✓ Logged in as mara\n"), "mara")
        XCTAssertNil(SigninLog.user(in: Said.authSignedOut))
    }
}
