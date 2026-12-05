import XCTest
@testable import GitCore

/// `create`: the folder's repository made under the owner the facts decide, private unless asked, read back, and
/// pushed; a refusal before anything is made when the owner or the name does not stand.
final class CreateTests: XCTestCase {
    var parent: URL!
    var support: URL!

    override func setUpWithError() throws {
        parent = try scratch("create")
        support = try scratch("create-support")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: parent)
        try? FileManager.default.removeItem(at: support)
    }

    /// A project folder under the test's parent, with no remote, as git answers for it.
    func project(_ name: String, into runner: RecordedRunner, head: String? = Sha.a) throws -> String {
        let folder = parent.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        runner.folder(folder.path, head: head, origin: nil, upstream: false)
        return folder.path
    }

    /// The answers of a create that goes through: no such repository, then the one made; nothing on the remote,
    /// then the head.
    func goesThrough(_ runner: RecordedRunner, _ full: String, in folder: String, visibility: String = "PRIVATE") {
        runner.github(full, nil).github(full, Said.repo(full, visibility: visibility, empty: true))
            .on("gh repo create \(full)", out: "https://github.com/\(full)\n")
            .remoteHead(nil, in: folder).remoteHead(Sha.a, in: folder)
            .on("git push", in: folder, err: "To github.com:\(full).git\n * [new branch]      main -> main\n")
    }

    func testANewRepositoryIsPrivateAndPushedAndReadBack() async throws {
        let runner = RecordedRunner().signedIn("mara", orgs: [])
        let folder = try project("tidegauge", into: runner)
        goesThrough(runner, "mara/tidegauge", in: folder)
        let routes = try XCTUnwrap(Routes(support: support.path))
        let outcome = try await gitRun(runner, routes: routes).run(GitRequest(directory: folder, action: .create))

        XCTAssertTrue(runner.lines.contains("gh repo create mara/tidegauge --private --source . --remote origin"), "private when nothing says otherwise")
        XCTAssertFalse(runner.lines.contains { $0.contains("--public") || $0.contains("--push") }, "never public by default; the push is the agent's own")
        XCTAssertTrue(runner.lines.contains("git push -u origin main"), "the branch the folder is on")
        XCTAssertLessThan(index(of: "gh repo create", in: runner), index(of: "git push", in: runner))
        XCTAssertEqual(outcome.repository, "mara/tidegauge")
        XCTAssertEqual(outcome.did.map(\.kind), ["repository", "push"])
        XCTAssertEqual(outcome.did.map(\.state), [.created, .created])
        XCTAssertTrue(outcome.did[0].checked.contains("gh repo view mara/tidegauge --json visibility"), "how the repository was read back")
        XCTAssertTrue(outcome.did[1].checked.contains("git ls-remote origin refs/heads/main"), "how the push was read back")
        XCTAssertEqual(outcome.expected, [Wanted(kind: "repository", name: "mara/tidegauge"), Wanted(kind: "push", name: "mara/tidegauge@main")])
        XCTAssertTrue(outcome.problems.isEmpty)
        XCTAssertTrue(outcome.notes[0].contains("Created mara/tidegauge on GitHub, private, and pushed main"))
        XCTAssertTrue(outcome.notes[0].contains("mara is the only owner this GitHub login has"), "why this owner")
        XCTAssertEqual(routes.all().map(\.owner), ["mara"], "the route is kept once the push is read back")
    }

    func testTheOwnerTheCallNamesWinsAndTheAnswerSaysWhereTheFoldersBesideItGo() async throws {
        try sibling("tidegauge", origin: "git@github.com:tidewater/tidegauge.git", under: parent)
        let runner = RecordedRunner().signedIn("mara", orgs: ["tidewater"])
        let folder = try project("tidelib", into: runner)
        goesThrough(runner, "mara/tidelib", in: folder)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .create, owner: "mara"))
        XCTAssertEqual(outcome.repository, "mara/tidelib", "a field the call fills wins")
        XCTAssertTrue(outcome.notes.contains("The call named mara, and the repository beside this folder is under tidewater (GitHub): this folder's work goes to tidewater by everything else here."))
    }

    func testPublicOnlyWhenTheCallSaysSo() async throws {
        let runner = RecordedRunner().signedIn("mara", orgs: [])
        let folder = try project("harbor-notes", into: runner)
        goesThrough(runner, "mara/harbor-notes", in: folder, visibility: "PUBLIC")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .create, description: "Notes from the harbor", isPublic: true))
        XCTAssertTrue(runner.lines.contains("gh repo create mara/harbor-notes --public --description Notes from the harbor --source . --remote origin"))
        XCTAssertEqual(outcome.remote?.visibility, .public)
        XCTAssertTrue(outcome.did[0].checked.contains("public"))
    }

    func testTheRepositoriesBesideTheFolderDecideTheOwner() async throws {
        try sibling("harbor-notes", origin: "git@github.com:tidewater/harbor-notes.git", under: parent)
        try sibling("charts", origin: "https://github.com/tidewater/charts.git", under: parent)
        let runner = RecordedRunner().signedIn()
        let folder = try project("quay", into: runner)
        goesThrough(runner, "tidewater/quay", in: folder)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .create))
        XCTAssertEqual(outcome.repository, "tidewater/quay", "under the org its siblings are under, not the person")
        XCTAssertTrue(outcome.notes[0].contains("the 2 repositories beside this folder are all under tidewater (GitHub)"))
    }

    func testTwoOwnersBesideTheFolderAreRefusedWithBoth() async throws {
        try sibling("harbor-notes", origin: "git@github.com:tidewater/harbor-notes.git", under: parent)
        try sibling("inkwell", origin: "git@github.com:quill-press/inkwell.git", under: parent)
        let runner = RecordedRunner().signedIn()
        let folder = try project("quay", into: runner)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .create)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("tidewater (GitHub), 1 beside this folder"))
        XCTAssertTrue(error.description.contains("quill-press (GitHub), 1 beside this folder"))
        XCTAssertTrue(error.description.contains("Say which with `owner`"))
        XCTAssertFalse(runner.ran("gh"), "no host is asked before the owner is known")

        // Said, the call goes through.
        goesThrough(runner, "quill-press/quay", in: folder)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .create, owner: "quill-press"))
        XCTAssertEqual(outcome.repository, "quill-press/quay")
        XCTAssertTrue(outcome.notes[0].contains("the call named the owner"))
    }

    func testAKeptRouteDecidesTheNextFolderBesideIt() async throws {
        let routes = try XCTUnwrap(Routes(support: support.path))
        let runner = RecordedRunner().signedIn()
        let first = try project("quay", into: runner)
        goesThrough(runner, "tidewater/quay", in: first)
        _ = try await gitRun(runner, routes: routes).run(GitRequest(directory: first, action: .create, owner: "tidewater"))
        XCTAssertEqual(routes.all().map(\.name), ["quay"])

        let next = RecordedRunner().signedIn()
        let second = try project("mole", into: next)
        goesThrough(next, "tidewater/mole", in: second)
        let outcome = try await gitRun(next, routes: routes).run(GitRequest(directory: second, action: .create))
        XCTAssertEqual(outcome.repository, "tidewater/mole")
        XCTAssertTrue(outcome.notes[0].contains("the routes kept for the folders beside this one"))
        XCTAssertEqual(Set(routes.all().map(\.name)), ["quay", "mole"])
    }

    func testWithNothingNearSeveralOwnersAreAsked() async throws {
        let runner = RecordedRunner().signedIn()
        let folder = try project("quay", into: runner)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .create)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("mara, tidewater, quill-press"))
        XCTAssertFalse(runner.ran("gh repo create"))
    }

    func testANameThatIsTakenIsRefusedBeforeAnythingIsMade() async throws {
        let runner = RecordedRunner().signedIn("mara", orgs: [])
        let folder = try project("sandbox", into: runner)
        runner.github("mara/sandbox", Said.repo("mara/sandbox"))
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .create)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("mara/sandbox is taken"))
        XCTAssertTrue(error.description.contains("Give another `name`"))
        XCTAssertFalse(runner.ran("gh repo create"))
        XCTAssertFalse(runner.ran("git push"))
    }

    func testANameTakenBetweenTheLookAndTheCreateIsTheSameRefusal() async throws {
        let runner = RecordedRunner().signedIn("mara", orgs: [])
        let folder = try project("sandbox", into: runner)
        runner.github("mara/sandbox", nil)
            .on("gh repo create mara/sandbox", status: 1, err: "GraphQL: Name already exists on this account (createRepository)\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .create)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("is taken"))
    }

    func testAnOwnerTheLoginCannotCreateUnderIsRefusedWithItsOwners() async throws {
        let runner = RecordedRunner().signedIn()
        let folder = try project("quay", into: runner)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .create, owner: "harbor-co")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("mara cannot create under harbor-co on GitHub"))
        XCTAssertTrue(error.description.contains("mara, tidewater, quill-press"))
        XCTAssertFalse(runner.ran("gh repo create"))
    }

    func testARepositoryMadeWhosePushIsRefusedSaysBothHalves() async throws {
        let runner = RecordedRunner().signedIn("mara", orgs: [])
        let folder = try project("tidegauge", into: runner)
        runner.github("mara/tidegauge", nil).github("mara/tidegauge", Said.repo("mara/tidegauge", empty: true))
            .on("gh repo create mara/tidegauge", out: "https://github.com/mara/tidegauge\n")
            .remoteHead(nil, in: folder)
            .on("git push", in: folder, status: 128, err: Said.lockedKey)
        let routes = try XCTUnwrap(Routes(support: support.path))
        let outcome = try await gitRun(runner, routes: routes).run(GitRequest(directory: folder, action: .create))
        XCTAssertEqual(outcome.did.map(\.kind), ["repository"], "what was done is said")
        XCTAssertEqual(outcome.expected.map(\.kind), ["repository", "push"], "and the push is still owed")
        XCTAssertEqual(outcome.problems.map(\.kind), ["reach"])
        XCTAssertTrue(outcome.problems[0].text.contains("Unlock the Mac"))
        XCTAssertTrue(outcome.problems[0].text.contains("Then call `push`"))
        XCTAssertTrue(outcome.notes[0].contains("Nothing is in it yet"))
        XCTAssertTrue(routes.all().isEmpty, "a route is kept for what was pushed and read back")
        XCTAssertEqual(runner.lines.filter { $0.hasPrefix("git push") }.count, 1, "a refused push is not tried again")
    }

    func testAFolderWithNoCommitHasNothingToPutThere() async throws {
        let runner = RecordedRunner()
        let folder = try project("tidegauge", into: runner, head: nil)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .create)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Commit first"))
        XCTAssertFalse(runner.ran("gh"))
    }

    func testAFoldersOwnRemoteNamesTheRepositoryToMake() async throws {
        let folder = "/work/tidegauge"
        let runner = RecordedRunner().folder().signedIn()
            .github("tidewater/tidegauge", nil).github("tidewater/tidegauge", Said.repo("tidewater/tidegauge", empty: true))
            .on("gh repo create tidewater/tidegauge", out: "https://github.com/tidewater/tidegauge\n")
            .remoteHead(nil).remoteHead(Sha.a).on("git push")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .create))
        XCTAssertTrue(runner.lines.contains("gh repo create tidewater/tidegauge --private"), "the remote is already written: none is added")
        XCTAssertFalse(runner.ran("git remote add"))
        XCTAssertTrue(outcome.notes[0].contains("the folder's own remote names it"))
    }

    func testARemoteThatIsAlreadyThereIsNotCreatedAgain() async throws {
        let runner = RecordedRunner().folder().signedIn().github("tidewater/tidegauge", Said.repo("tidewater/tidegauge"))
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: "/work/tidegauge", action: .create)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("there is nothing to create. The step is `push`"))
    }

    func testAnOwnerThatIsNotTheRemotesIsRefused() async throws {
        let runner = RecordedRunner().folder()
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: "/work/tidegauge", action: .create, owner: "mara")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("already names tidewater/tidegauge"))
    }

    func testACreateThatDoesNotReadBackIsNotSaidToBeDone() async throws {
        let runner = RecordedRunner().signedIn("mara", orgs: [])
        let folder = try project("tidegauge", into: runner)
        runner.github("mara/tidegauge", nil).github("mara/tidegauge", Said.repo("mara/tidegauge", visibility: "PUBLIC"))
            .on("gh repo create mara/tidegauge", out: "https://github.com/mara/tidegauge\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .create)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("did not show a private repository"))
        XCTAssertTrue(error.description.contains("It is not said to be done"))
        XCTAssertFalse(runner.ran("git push"))
    }

    func testANameNoHostTakesIsRefused() async throws {
        let runner = RecordedRunner().signedIn("mara", orgs: [])
        let folder = try project("tide gauge", into: runner)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .create)))
        XCTAssertEqual(error.kind, .input)
        XCTAssertTrue(error.description.contains("Give one in `name`"))
    }
}
