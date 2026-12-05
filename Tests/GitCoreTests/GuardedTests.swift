import XCTest
@testable import GitCore

/// What is done only on the person's own words: who can see a repository, its name, its deletion. The words are
/// read from the ask the host hands over; nothing a call says stands in for them.
final class GuardedTests: XCTestCase {
    let folder = "/work/tidegauge"
    let full = "tidewater/tidegauge"

    // MARK: visibility

    func testVisibilityIsRefusedWithoutThePersonsWord() async throws {
        for ask in [nil, "publish the docs page", "ship it", "make it visible to everyone"] as [String?] {
            let runner = RecordedRunner().folder().github(full, Said.repo(full))
            let error = await refusal(try await gitRun(runner).run(GitRequest(ask: ask, directory: folder, action: .visibility, visibility: .public)))
            XCTAssertEqual(error.kind, .call, ask ?? "no ask")
            XCTAssertTrue(error.description.contains("\"public\" is not in what they asked"))
            XCTAssertTrue(error.description.contains("Ask them; never change it on your own"))
            XCTAssertFalse(runner.ran("gh repo edit"), "nothing is changed")
        }
    }

    func testVisibilityIsChangedOnThePersonsWordAndReadBack() async throws {
        let runner = RecordedRunner().folder().github(full, Said.repo(full)).github(full, Said.repo(full, visibility: "PUBLIC"))
            .on("gh repo edit \(full)")
        let outcome = try await gitRun(runner).run(GitRequest(ask: "Make the tidegauge repo public now.", directory: folder, action: .visibility, visibility: .public))
        XCTAssertTrue(runner.lines.contains("gh repo edit \(full) --visibility public --accept-visibility-change-consequences"))
        XCTAssertEqual(outcome.did.map(\.kind), ["settings"])
        XCTAssertEqual(outcome.did.map(\.state), [.updated])
        XCTAssertTrue(outcome.did[0].checked.contains("read with the CLI's own login"), "how it was checked is said")
        XCTAssertTrue(outcome.did[0].checked.contains("answered public; it was private"))
        XCTAssertTrue(outcome.notes[0].contains("not as a stranger would see it"))
        XCTAssertEqual(outcome.remote?.visibility, .public)
    }

    func testTheWordIsForTheVisibilityAsked() async throws {
        // "private" in the ask does not allow making it public.
        let runner = RecordedRunner().folder().github(full, Said.repo(full))
        let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "keep it private", directory: folder, action: .visibility, visibility: .public)))
        XCTAssertEqual(error.kind, .call)
        // `public: false` reads as private.
        let back = RecordedRunner().folder().github(full, Said.repo(full, visibility: "PUBLIC")).github(full, Said.repo(full)).on("gh repo edit \(full)")
        let outcome = try await gitRun(back).run(GitRequest(ask: "make it private again", directory: folder, action: .visibility, isPublic: false))
        XCTAssertTrue(back.lines.contains("gh repo edit \(full) --visibility private --accept-visibility-change-consequences"))
        XCTAssertEqual(outcome.did.map(\.state), [.updated])
    }

    func testARepositoryAlreadySeenAsAskedIsUnchanged() async throws {
        let runner = RecordedRunner().folder().github(full, Said.repo(full))
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .visibility, visibility: .private))
        XCTAssertEqual(outcome.did.map(\.state), [.unchanged])
        XCTAssertFalse(runner.ran("gh repo edit"))
    }

    func testAChangeThatDoesNotReadBackIsNotSaidToBeDone() async throws {
        let runner = RecordedRunner().folder().github(full, Said.repo(full)).on("gh repo edit \(full)")
        let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "make it public", directory: folder, action: .visibility, visibility: .public)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("reading it back did not answer public"))
    }

    func testVisibilityNeedsSayingWhich() async throws {
        let error = await refusal(try await gitRun(RecordedRunner().folder()).run(GitRequest(ask: "public", directory: folder, action: .visibility)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Say `visibility`"))
    }

    // MARK: rename

    func testRenameIsRefusedWithoutThePersonsWord() async throws {
        let runner = RecordedRunner().folder().github(full, Said.repo(full))
        let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "call it tidemeter from now on", directory: folder, action: .rename, to: "tidemeter")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("\"rename\" is not in what they asked"))
        XCTAssertFalse(runner.ran("gh repo rename"))
    }

    func testRenameOnThePersonsWordIsReadBackAndTheFoldersRemoteFollows() async throws {
        let support = try scratch("rename-support")
        defer { try? FileManager.default.removeItem(at: support) }
        let routes = try XCTUnwrap(Routes(support: support.path))
        try routes.keep(folder: folder, RepoRef(host: .github, owner: "tidewater", name: "tidegauge"))
        let runner = RecordedRunner().folder().github(full, Said.repo(full))
            .github("tidewater/tidemeter", nil).github("tidewater/tidemeter", Said.repo("tidewater/tidemeter"))
            .on("gh repo rename tidemeter").on("git remote set-url")
        let outcome = try await gitRun(runner, routes: routes).run(GitRequest(ask: "Rename the repo to tidemeter", directory: folder, action: .rename, to: "tidemeter"))
        XCTAssertTrue(runner.lines.contains("gh repo rename tidemeter -R \(full) --yes"))
        XCTAssertTrue(runner.lines.contains("git remote set-url origin git@github.com:tidewater/tidemeter.git"), "in the spelling the remote had")
        XCTAssertEqual(outcome.repository, "tidewater/tidemeter")
        XCTAssertEqual(outcome.did, [Did(kind: "repository", name: "tidewater/tidemeter", state: .updated,
                                         checked: "`gh repo view tidewater/tidemeter --json visibility` answered it; it was tidewater/tidegauge")])
        XCTAssertEqual(routes.all().map(\.name), ["tidemeter"], "the kept route follows the name")
    }

    func testANameThatIsTakenIsNotRenamedOnto() async throws {
        let runner = RecordedRunner().folder().github(full, Said.repo(full)).github("tidewater/harbor-notes", Said.repo("tidewater/harbor-notes"))
        let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "rename it", directory: folder, action: .rename, to: "harbor-notes")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("tidewater/harbor-notes is taken"))
        XCTAssertFalse(runner.ran("gh repo rename"))
    }

    func testRenameNeedsANewNameAHostTakes() async throws {
        var error = await refusal(try await gitRun(RecordedRunner().folder()).run(GitRequest(ask: "rename it", directory: folder, action: .rename)))
        XCTAssertTrue(error.description.contains("Renamed to what?"))
        error = await refusal(try await gitRun(RecordedRunner().folder()).run(GitRequest(ask: "rename it", directory: folder, action: .rename, to: "tide meter")))
        XCTAssertEqual(error.kind, .input)
    }

    // MARK: delete

    let others = "[{\"nameWithOwner\":\"tidewater/tidegauge\",\"visibility\":\"PRIVATE\"},{\"nameWithOwner\":\"tidewater/tide-charts\",\"visibility\":\"PRIVATE\"},{\"nameWithOwner\":\"tidewater/harbor-notes\",\"visibility\":\"PUBLIC\"}]\n"

    func testDeleteIsRefusedWithoutThePersonsWord() async throws {
        for ask in [nil, "clean up the old repositories", "get rid of tidegauge"] as [String?] {
            let runner = RecordedRunner().folder().github(full, Said.repo(full))
            let error = await refusal(try await gitRun(runner).run(GitRequest(ask: ask, directory: folder, action: .delete)))
            XCTAssertEqual(error.kind, .call, ask ?? "no ask")
            XCTAssertTrue(error.description.contains("never delete on your own"))
            XCTAssertFalse(runner.ran("gh"), "nothing is even looked at")
        }
    }

    func testDeleteNeedsThePersonToNameTheRepository() async throws {
        let runner = RecordedRunner().folder().github(full, Said.repo(full)).on("gh repo list tidewater", out: others)
        let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "delete that repository", directory: folder, action: .delete)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("their words do not say which repository"))
        XCTAssertTrue(error.description.contains("nothing was deleted"))
        XCTAssertFalse(runner.ran("gh repo delete"))
    }

    func testDeleteOnThePersonsWordsIsReadBackGone() async throws {
        let support = try scratch("delete-support")
        defer { try? FileManager.default.removeItem(at: support) }
        let routes = try XCTUnwrap(Routes(support: support.path))
        try routes.keep(folder: folder, RepoRef(host: .github, owner: "tidewater", name: "tidegauge"))
        let runner = RecordedRunner().folder().github(full, Said.repo(full)).github(full, nil)
            .on("gh repo list tidewater", out: others).on("gh repo delete \(full)")
        let outcome = try await gitRun(runner, routes: routes).run(GitRequest(ask: "Delete the tidegauge repository on GitHub.", directory: folder, action: .delete))
        XCTAssertTrue(runner.lines.contains("gh repo delete \(full) --yes"))
        XCTAssertEqual(outcome.did, [Did(kind: "repository", name: full, state: .deleted,
                                         checked: "`gh repo view \(full) --json visibility` answered that there is no such repository")])
        XCTAssertTrue(outcome.notes[0].contains("The folder on this Mac and its commits are untouched"))
        XCTAssertTrue(routes.all().isEmpty, "the route to a repository that is gone is forgotten")
        XCTAssertFalse(runner.ran("git remote remove"), "the folder is left as it is")
    }

    func testAPartOfTheNameCountsOnlyWhenNoOtherRepositorySharesIt() async throws {
        let listed = "[{\"nameWithOwner\":\"tidewater/tide-gauge\"},{\"nameWithOwner\":\"tidewater/tide-charts\"}]\n"
        let shared = RecordedRunner().github("tidewater/tide-gauge", Said.repo("tidewater/tide-gauge")).on("gh repo list tidewater", out: listed)
        let error = await refusal(try await gitRun(shared).run(GitRequest(ask: "delete the tide one", action: .delete, name: "tidewater/tide-gauge")))
        XCTAssertEqual(error.kind, .call, "\"tide\" could mean either")
        let own = RecordedRunner().github("tidewater/tide-gauge", Said.repo("tidewater/tide-gauge")).github("tidewater/tide-gauge", nil)
            .on("gh repo list tidewater", out: listed).on("gh repo delete")
        let outcome = try await gitRun(own).run(GitRequest(ask: "remove the gauge one", action: .delete, name: "tidewater/tide-gauge"))
        XCTAssertEqual(outcome.did.map(\.state), [.deleted])
    }

    func testADeleteTheLoginIsNotAllowedSaysTheScope() async throws {
        let runner = RecordedRunner().folder().github(full, Said.repo(full)).on("gh repo list tidewater", out: others)
            .on("gh repo delete \(full)", status: 1, err: "HTTP 403: Must have admin rights to Repository. (https://api.github.com/repos/tidewater/tidegauge)\nThis API operation needs the \"delete_repo\" scope. To request it, run:  gh auth refresh -h github.com -s delete_repo\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "delete tidegauge", directory: folder, action: .delete)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("gh auth refresh -h github.com -s delete_repo"))
        XCTAssertFalse(runner.ran("gh auth"), "the person runs it: the agent does not change its own login")
    }

    func testADeleteThatStillAnswersIsNotSaidToBeDone() async throws {
        let runner = RecordedRunner().folder().github(full, Said.repo(full)).on("gh repo list tidewater", out: others).on("gh repo delete \(full)")
        let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "delete tidegauge", directory: folder, action: .delete)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("the repository still answers"))
    }

    // MARK: The words

    func testThePersonsWordsAreReadByWholeWords() {
        XCTAssertTrue(PersonWords("Force-push it").saysForce)
        XCTAssertTrue(PersonWords("go on, FORCE it").saysForce)
        XCTAssertFalse(PersonWords("reinforce the tests").saysForce, "a word that only holds the letters is not the word")
        XCTAssertFalse(PersonWords("push harder").saysForce)
        XCTAssertTrue(PersonWords("renaming it to quay").saysRename)
        XCTAssertFalse(PersonWords("name it quay").saysRename)
        XCTAssertTrue(PersonWords("please delete it").saysDelete)
        XCTAssertTrue(PersonWords("remove the repo").saysDelete)
        XCTAssertFalse(PersonWords("undelete nothing").saysDelete)
        XCTAssertTrue(PersonWords("make it public.").says(.public))
        XCTAssertFalse(PersonWords("publicly thank them").says(.public))
        XCTAssertFalse(PersonWords(nil).says(.private))
        XCTAssertFalse(PersonWords(nil).saysDelete)
    }

    func testARepositoryIsNamedByItsWholeNameOrAPartThatIsItsAlone() {
        let words = PersonWords("delete tidewater/harbor-notes and the charts one")
        XCTAssertTrue(words.names("harbor-notes", among: ["harbor-notes", "tide-charts"]))
        XCTAssertTrue(words.names("tide-charts", among: ["harbor-notes", "tide-charts"]), "\"charts\" is its alone")
        XCTAssertFalse(words.names("tidegauge", among: ["harbor-notes", "tide-charts"]))
        XCTAssertTrue(PersonWords("delete the a-b one.").names("a-b", among: []), "a whole name counts however short")
        XCTAssertFalse(PersonWords("delete io").names("io-kit", among: []), "a part shorter than three letters names nothing")
    }

    func testAWordSaidAsAThingNotToDoDoesNotAsk() {
        XCTAssertFalse(PersonWords("Do not delete harbor-notes.").saysDelete)
        XCTAssertFalse(PersonWords("push it, don't force it").saysForce)
        XCTAssertFalse(PersonWords("fix the readme without renaming anything").saysRename)
        XCTAssertFalse(PersonWords("it is not public yet; keep it so").says(.public))
        XCTAssertFalse(PersonWords("I said not to remove it").saysDelete)
        XCTAssertTrue(PersonWords("It is not needed any more: delete harbor-notes").saysDelete, "a `not` about something else")
        XCTAssertTrue(PersonWords("don't rename it, delete it").saysDelete, "the other one is asked for")
        XCTAssertTrue(PersonWords("make it public.").says(.public))
    }
}
