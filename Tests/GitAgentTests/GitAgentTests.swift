import Foundation
import GitCore
import GraniteAgents
import XCTest
@testable import GitAgent

/// The package as an app finds it: by its record, with the schema a model is shown, the guide a host prompts with,
/// and a call made the way a host makes one, over recorded answers.
final class GitAgentTests: XCTestCase {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/git", isDirectory: true)
    /// The folder the recordings were made for. Nothing is there: every answer is recorded.
    static let folder = "/work/tidegauge"

    var support: URL!

    override func setUpWithError() throws {
        support = FileManager.default.temporaryDirectory.appendingPathComponent("git-support-\(UUID().uuidString.prefix(8))", isDirectory: true)
    }

    override func tearDownWithError() throws {
        unsetenv(RecordedRunner.variable)
        try? FileManager.default.removeItem(at: support)
    }

    /// A call through the roster, as a host makes it, over one file of recorded answers.
    func call(_ input: [String: Any] = [:], recorded: String, ask: String? = nil, phase: AgentPhase? = nil) async throws -> Data {
        setenv(RecordedRunner.variable, Self.fixtures.appendingPathComponent(recorded).path, 1)
        let data = try JSONSerialization.data(withJSONObject: input)
        return try await AnyAgentPackage(GitAgent.self).perform(data, host: AgentHost(directory: Self.folder, ask: ask, phase: phase, support: support.path))
    }

    func refused(_ work: @autoclosure () async throws -> Data, file: StaticString = #filePath, line: UInt = #line) async -> AgentRefusal? {
        do {
            _ = try await work()
            XCTFail("answered instead of refusing", file: file, line: line)
            return nil
        } catch {
            guard let refusal = AgentRefusal.of(error) else {
                XCTFail("threw something that is not a refusal: \(error)", file: file, line: line)
                return nil
            }
            return refusal
        }
    }

    // MARK: The package

    func testTheRecordIsFoundWithNothingListed() throws {
        let git = try XCTUnwrap(GraniteRoster.discovered().package("git"), "the record is in this test binary")
        XCTAssertEqual(git.module, "GitAgent")
        XCTAssertEqual(git.summary, GitAgent.summary)
        XCTAssertEqual(git.lanes, 1, "two calls in one folder would race for its git")
    }

    func testTheSchemaIsWhatAModelIsShown() {
        let git = AnyAgentPackage(GitAgent.self)
        XCTAssertEqual(git.schema, .object([
            .init(name: "action", schema: .choice(["status", "owners", "list", "show", "runs", "secrets", "history", "create", "push", "tag", "release", "pr",
                                                   "workflow", "settings", "mirror", "setup", "login", "visibility", "rename", "delete"]), required: false),
            .init(name: "host", schema: .choice(["github", "gitlab"]), required: false),
            .init(name: "owner", schema: .string, required: false),
            .init(name: "name", schema: .string, required: false),
            .init(name: "description", schema: .string, required: false),
            .init(name: "public", schema: .boolean, required: false),
            .init(name: "visibility", schema: .choice(["public", "private", "internal"]), required: false),
            .init(name: "to", schema: .string, required: false),
            .init(name: "branch", schema: .string, required: false),
            .init(name: "base", schema: .string, required: false),
            .init(name: "force", schema: .boolean, required: false),
            .init(name: "tag", schema: .string, required: false),
            .init(name: "title", schema: .string, required: false),
            .init(name: "body", schema: .string, required: false),
            .init(name: "notes", schema: .string, required: false),
            .init(name: "files", schema: .array(.string), required: false),
            .init(name: "number", schema: .integer, required: false),
            .init(name: "workflow", schema: .string, required: false),
            .init(name: "run", schema: .integer, required: false),
            .init(name: "commit", schema: .string, required: false),
            .init(name: "path", schema: .string, required: false),
            .init(name: "watch", schema: .boolean, required: false),
            .init(name: "what", schema: .choice(["repositories", "pulls", "releases", "tags", "workflows"]), required: false),
            .init(name: "limit", schema: .integer, required: false),
            .init(name: "topics", schema: .array(.string), required: false),
            .init(name: "homepage", schema: .string, required: false),
            .init(name: "url", schema: .string, required: false),
            .init(name: "into", schema: .string, required: false),
            .init(name: "directory", schema: .string, required: false),
        ]), "one tool: an action and its fields, every one optional")
        XCTAssertTrue(git.takesDirectory, "the host fills the folder it works in")
        XCTAssertEqual(Set(git.fields.keys), Set(["action", "host", "owner", "name", "description", "public", "visibility", "to", "branch", "base", "force", "tag",
                                                  "title", "body", "notes", "files", "number", "workflow", "run", "commit", "path", "watch", "what", "limit",
                                                  "topics", "homepage", "url", "into"]), "a note beside every field the model sees, and none for the host's")
        XCTAssertFalse(git.fields.keys.contains { $0.lowercased().contains("token") }, "there is no field for a token")
    }

    func testItSaysWhereItIsAvailableWhatItNeedsAndWhatItKeeps() {
        let git = AnyAgentPackage(GitAgent.self)
        XCTAssertEqual(git.phases, [.sourcing, .strategizing, .craft, .test])
        XCTAssertEqual(git.requires, [.internet])
        XCTAssertEqual(git.keeps, "the routes it has used (which owner each project's repository went under), a sign-in it started while the person finishes it, and the pull requests `history` read when the call named no folder of its own, on this Mac only")
        XCTAssertEqual(git.makes.map(\.kind), ["repository", "push", "tag", "release", "asset", "pr", "run", "settings", "mirror", "cli", "login"])
        XCTAssertTrue(git.makes.allSatisfy { $0.into.isEmpty }, "nothing it makes lands in the host's folder")
        XCTAssertEqual(Set(GitMoment.allCases.map(\.rawValue)), Set(AgentPhase.allCases.map(\.rawValue)), "the core's moments are Granite's phases, by name")
        XCTAssertEqual(Set(GitMoment.allCases.filter(\.changes).map(\.rawValue)), Set(AgentPhase.allCases.filter(\.changes).map(\.rawValue)))
    }

    func testTheGuideSaysWhatAModelMustKnow() {
        let guide = AnyAgentPackage(GitAgent.self).guide
        for words in ["through `gh`", "through `glab`", "available in every phase", "leave `action` out for the phase's default",
                      "`status` is where the folder stands", "`route`, the route a plan needs", "`verify`, what was pushed read back", "watched to their end", "a failed run's `log`",
                      "is refused while a turn gathers or plans: put it in the plan as a step",
                      "`status`", "`owners`", "`list`", "`show`", "`runs`", "`secrets` (names only, never a value)",
                      "`create` makes the folder's repository and pushes it, private unless `public: true`",
                      "`push` sends the branch the folder is on, and never makes a branch or a pull request you did not ask for",
                      "the way the repository's own tags are written", "`pr` opens a pull request from the branch or updates the open one, and never merges",
                      "`workflow`", "`settings`", "`mirror`",
                      "only on the person's own words, read from what they asked and never from the call",
                      "`visibility`", "`rename`", "`delete`", "it is always `--force-with-lease`", "ask the person, never work around it",
                      "the call's `owner`, the folder's own remote, the routes kept from earlier pushes, and the owners of the repositories beside the folder",
                      "when two are left the call is refused with both",
                      "Nothing is said to be done until it is read back", "`git ls-remote`", "`did`", "`checked`",
                      "A repository with a release script of its own is released by running that script",
                      "`setup` installs the host's CLI (`brew install gh`, `brew install glab`) and reads it back by its version",
                      "`login` signs it in and reads the login back", "answers at once with a page and a one-time code (`signin`)",
                      "tell the person to open the page and enter the code, then call `login` or `status` again",
                      "With a GH_TOKEN or GITLAB_TOKEN the host holds, `login` signs the CLI in with it",
                      "on GitLab without one, it names the token for the person to enter into the host",
                      "Both act, so a turn that gathers or plans puts them in the plan as steps",
                      "call `setup`, or `brew install gh` in a terminal", "call `login`, or `gh auth login` in a terminal",
                      "the Mac is locked", "never switch credentials or change the remote's address",
                      "A token never passes through you: never ask the person to paste one into the conversation and never put one in a call",
                      "Do not run `gh`, `glab`, `git push` or `gh auth login` by hand",
                      "`history` (a pull request's GitHub records and pushed commits, into a folder of the caller's own)",
                      "in any state (open, closed, merged, its branch or fork deleted, force-pushed), from any repository on github.com",
                      "`refs/pull/N/head`", "gh's login, the GH_TOKEN the host holds, or anonymously for a public repository",
                      "answered with the sign-in `login` gives", "then call the same `history` again", "hands it to `login` and `history`"] {
            XCTAssertTrue(guide.lowercased().contains(words.lowercased()), "the guide says \(words)")
        }
        XCTAssertFalse(guide.contains("\n"), "one paragraph, as a host's prompt carries it")
        XCTAssertFalse(GitAgent.summary.contains("\n"))
    }

    // MARK: A call, as a host makes it

    func testACallThroughTheRosterSaysWhereTheFolderStands() async throws {
        let answer = try await call(recorded: "stands.json", ask: "is this pushed?", phase: .sourcing)
        let result = try JSONDecoder().decode(GitResult.self, from: answer)
        XCTAssertEqual(result.action, "status")
        XCTAssertEqual(result.repository, "tidewater/tidegauge")
        XCTAssertEqual(result.folder?.inStep, true)
        XCTAssertEqual(result.remote?.visibility, .private)
        XCTAssertEqual(result.checks?.map(\.name), ["build"])
        XCTAssertEqual(result.paths, [])
        XCTAssertNil(result.did, "a call that only looked did nothing")
        XCTAssertTrue(result.made.isEmpty)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: answer) as? [String: Any])
        XCTAssertEqual(object["format"] as? String, AgentAnswerStandard.format, "granite-answer/1, stamped by the runner")
        XCTAssertEqual((object["agent"] as? [String: Any])?["word"] as? String, "git")
        for key in ["paths", "notes", "made", "expected", "problems", "action", "folder", "remote"] { XCTAssertNotNil(object[key], key) }
        XCTAssertNil(object["did"], "a part that was not read is not there")
        XCTAssertFalse(String(decoding: answer, as: UTF8.self).lowercased().contains("token"))
    }

    func testThePhaseChoosesWhatACallWithNoActionAnswers() async throws {
        var result = try JSONDecoder().decode(GitResult.self, from: try await call(recorded: "stands.json", phase: .strategizing))
        XCTAssertEqual(result.action, "route")
        XCTAssertEqual(result.route?.owner, "tidewater")
        XCTAssertEqual(result.route?.needsWord.count, 4)
        XCTAssertTrue(try XCTUnwrap(result.route?.conventions.first).contains("versions are tagged with a v"))
        result = try JSONDecoder().decode(GitResult.self, from: try await call(recorded: "stands.json", phase: .test))
        XCTAssertEqual(result.action, "verify")
        XCTAssertEqual(result.runs?.map(\.conclusion), ["success"])
        result = try JSONDecoder().decode(GitResult.self, from: try await call(recorded: "stands.json", phase: .craft))
        XCTAssertEqual(result.action, "status")
        result = try JSONDecoder().decode(GitResult.self, from: try await call(recorded: "stands.json"))
        XCTAssertEqual(result.action, "status", "called with no phase, it does as asked")
    }

    func testAnActingCallAnswersMadeExpectedAndDidAndKeepsItsRoute() async throws {
        let answer = try await call(["action": "create"], recorded: "create.json", ask: "put this on GitHub", phase: .craft)
        let result = try JSONDecoder().decode(GitResult.self, from: answer)
        XCTAssertEqual(result.repository, "mara/tidegauge")
        XCTAssertEqual(result.did?.map(\.state), [.created, .created])
        XCTAssertEqual(result.did?.map(\.kind), ["repository", "push"])
        XCTAssertTrue(try XCTUnwrap(result.did?.allSatisfy { !$0.checked.isEmpty }), "each says the read that showed it")
        XCTAssertEqual(result.made.map(\.kind), ["repository", "push"])
        XCTAssertEqual(result.made.map(\.name), ["mara/tidegauge", "mara/tidegauge@main"])
        XCTAssertTrue(result.made.allSatisfy { $0.path == nil && $0.state == .unchanged }, "no file on this Mac: the standard's states are about files")
        XCTAssertEqual(result.expected.map(\.name), result.made.map(\.name), "everything asked for was made")
        XCTAssertTrue(result.problems.isEmpty)
        XCTAssertEqual(result.paths, [], "nothing is written in the project")
        let routes = try XCTUnwrap(Routes(support: support.path))
        XCTAssertEqual(routes.all().map { "\($0.folder) → \($0.owner)/\($0.name)" }, ["/work/tidegauge → mara/tidegauge"], "kept in the host's folder for it")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: support.path), ["routes.json"])
    }

    func testAnActingCallIsRefusedWhereNothingMayChange() async throws {
        for phase in [AgentPhase.sourcing, .strategizing] {
            let refusal = await refused(try await call(["action": "create"], recorded: "create.json", ask: "put this on GitHub", phase: phase))
            XCTAssertEqual(refusal?.kind, .call, "\(phase)")
            XCTAssertTrue(try XCTUnwrap(refusal?.reasons.first).contains("Put it in the plan as a step (\"create the repository and push\")"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: support.appendingPathComponent("routes.json").path), "and nothing was kept")
    }

    func testADeleteIsOnlyOnThePersonsWordsAndIsSaidAsRemoved() async throws {
        let refusal = await refused(try await call(["action": "delete"], recorded: "delete.json", ask: "tidy up the project", phase: .craft))
        XCTAssertEqual(refusal?.kind, .call)
        XCTAssertTrue(try XCTUnwrap(refusal?.reasons.first).contains("never delete on your own"))

        let answer = try await call(["action": "delete"], recorded: "delete.json", ask: "delete the tidegauge repository", phase: .craft)
        let result = try JSONDecoder().decode(GitResult.self, from: answer)
        XCTAssertEqual(result.did?.map(\.state), [.deleted])
        XCTAssertEqual(result.made.map(\.state), [.removed])
        XCTAssertTrue(result.expected.isEmpty, "a thing asked to be gone, and gone, is not still owed")
    }

    func testRefusalsCrossAsTheirKindWithTheFix() async throws {
        var refusal = await refused(try await call(recorded: "no-cli.json", phase: .sourcing))
        XCTAssertEqual(refusal?.kind, .device)
        XCTAssertTrue(try XCTUnwrap(refusal?.reasons.first).contains("brew install gh"))
        refusal = await refused(try await call(["action": "push"], recorded: "locked.json", phase: .craft))
        XCTAssertEqual(refusal?.kind, .reach)
        XCTAssertTrue(try XCTUnwrap(refusal?.reasons.first).contains("Unlock the Mac"))
        refusal = await refused(try await call(["action": "release", "tag": "v0.3.0", "files": ["dist/nothing.tar.gz"]], recorded: "stands.json", phase: .craft))
        XCTAssertEqual(refusal?.kind, .input)
        refusal = await refused(try await call(["action": "merge"], recorded: "stands.json", phase: .craft))
        XCTAssertEqual(refusal?.kind, .input, "an action it does not have is not read")
    }

    func testTheMappingFromWhatWasDoneToTheStandardsMade() {
        var outcome = GitOutcome(action: "push")
        outcome.expected = [Wanted(kind: "push", name: "a@main"), Wanted(kind: "repository", name: "a"), Wanted(kind: "asset", name: "x.tar.gz")]
        outcome.did = [Did(kind: "push", name: "a@main", state: .updated, checked: "read"), Did(kind: "repository", name: "a", state: .deleted, checked: "gone")]
        outcome.problems = [GitProblem(kind: "asset", text: "not there")]
        let result = GitResult(outcome)
        XCTAssertEqual(result.made, [AgentMade(kind: "push", name: "a@main", path: nil, state: .unchanged), AgentMade(kind: "repository", name: "a", path: nil, state: .removed)])
        XCTAssertEqual(result.expected, [AgentExpected(kind: "push", name: "a@main"), AgentExpected(kind: "asset", name: "x.tar.gz")], "what is owed and not made stays owed")
        XCTAssertEqual(result.problems, [AgentProblem(kind: "asset", text: "not there")])
        XCTAssertEqual(result.did?.count, 2)
        XCTAssertNil(GitResult(GitOutcome(action: "status")).did)
    }
}
