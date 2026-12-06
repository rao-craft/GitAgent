import Foundation
import GitCore
import GraniteAgents
import XCTest
@testable import GitAgent

/// git's declaration against its own run: each action as the run does it, the keys each gives as the answer encodes
/// them, the host's CLIs as the table they are, and answers held to it at the door every call passes.
final class GitActionsTests: XCTestCase {
    let package = AnyAgentPackage(GitAgent.self)
    var support: URL!

    override func setUpWithError() throws {
        support = FileManager.default.temporaryDirectory.appendingPathComponent("git-actions-\(UUID().uuidString.prefix(8))", isDirectory: true)
    }

    override func tearDownWithError() throws {
        unsetenv(RecordedRunner.variable)
        try? FileManager.default.removeItem(at: support)
    }

    func testEachActionIsDeclaredAsItsRunDoesIt() {
        XCTAssertEqual(AgentActionCheck.problems(of: GitAgent.self), [])
        XCTAssertEqual(GitAgent.actions.map(\.name), GitAction.allCases.map(\.rawValue) + ["route", "verify"],
                       "every action a call names, then the reads only a phase asks for")
        for (declared, action) in zip(GitAgent.actions, GitAction.allCases) {
            XCTAssertEqual(declared.effect.changes, action.acts, action.rawValue)
            XCTAssertEqual(declared.reads, action.reads.map(\.rawValue), action.rawValue)
            XCTAssertEqual(declared.required, action.requires.map(\.rawValue), action.rawValue)
            XCTAssertEqual(declared.makes, action.makes, action.rawValue)
            XCTAssertEqual(declared.gives, action.gives.map(\.rawValue), action.rawValue)
            XCTAssertEqual(declared.mayGive, action.mayGive.map(\.rawValue), action.rawValue)
        }
        for declared in GitAgent.actions.suffix(2) {
            XCTAssertEqual(declared.effect, .looks, declared.name)
            XCTAssertTrue(declared.makes.isEmpty, declared.name)
        }
        let defaults = Dictionary(uniqueKeysWithValues: GitAgent.actions.map { ($0.name, $0.defaultIn) }).filter { !$0.value.isEmpty }
        XCTAssertEqual(defaults, ["status": [.sourcing, .craft], "route": [.strategizing], "verify": [.test]], "as `GitMoment.bare` chooses")
        XCTAssertEqual(GitAgent.actions.filter { !$0.knows.isEmpty }.map(\.name), ["setup"], "the one whose answer carries the CLI it installed")
    }

    func testTheKeysAreTheAnswersOwnAndTheTableIsTheHostsCLIs() throws {
        // The core's parts are the answer's own keys, in its order; `output` is exactly those.
        let own = GitResult.CodingKeys.allCases.map(\.stringValue).filter { !AgentAnswerStandard.reserved.contains($0) }
        XCTAssertEqual(GitAnswerKey.allCases.map(\.rawValue), own)
        XCTAssertEqual(package.output.fields.map(\.name), own)
        XCTAssertEqual(Set(GitAgent.actions.flatMap { $0.gives + $0.mayGive }), Set(own), "every key is given by some action")
        XCTAssertEqual(GraniteSchema.stops(of: GitResult.self), [], "the answer is read whole")
        // An outcome holding every part encodes every key; one holding none, none of its own.
        var outcome = GitOutcome(action: "status", host: .github, repository: "tidewater/tidegauge")
        outcome.did = [Did(kind: "push", name: "tidewater/tidegauge@main", state: .updated, checked: "read")]
        XCTAssertEqual(try ownKeys(GitResult(outcome)), ["did", "host", "repository"])
        XCTAssertEqual(try ownKeys(GitResult(GitOutcome(action: "status"))), [])

        // The fields an action reads are the input's own.
        XCTAssertEqual(GitField.allCases.map(\.rawValue), package.schema.fields.map(\.name).filter { $0 != "action" && $0 != "directory" })

        // The host's CLIs: one row per host a call can name, each the CLI `setup` installs.
        XCTAssertEqual(GitAgent.references.map(\.name), ["clis"])
        let clis = GitAgent.references[0]
        XCTAssertEqual(clis.from, ["host"])
        XCTAssertEqual(package.schema.fields.first { $0.name == "host" }?.schema, .choice(clis.rows.map(\.key)))
        XCTAssertEqual(clis.rows.map(\.key), GitHost.allCases.map(\.rawValue))
        for (row, host) in zip(clis.rows, GitHost.allCases) {
            XCTAssertEqual(row.answers, ["cli": .object(["tool": .string(host.tool)])], host.rawValue)
        }

        // A pasted token named by its conventional name is one Craft can say this agent declares.
        XCTAssertEqual(GitAgent.secrets.map(\.name), ["GH_TOKEN", "GITLAB_TOKEN"])
    }

    func testTheLineIsTheDeclarations() {
        XCTAssertEqual(AgentActionStatement.line(package), "Actions, by `action` (left out, the phase's default): status (looks; default in sourcing, craft; gives host?, repository?, folder?, remote?, checks?, signin?); owners (looks; gives owners, host?); list (looks; gives host?, repository?, repositories?, pulls?, releases?, tags?, convention?, workflows?); show (looks; gives host, repository, remote?, checks?, pull?, release?, file?, commit?); runs (looks; gives host, repository, checks?, runs?, run?, log?); secrets (looks; gives host, repository, secrets); history (looks; gives host, repository, history, signin?); create, settings, visibility (acts; gives host, repository, remote, did); push, mirror, delete (acts; gives host, repository, did); tag(tag) (acts; gives host, repository, convention, did); release(tag) (acts; gives host, repository, release, did, convention?); pr (acts; gives host, repository, pull, did); workflow (acts; gives host, repository, run?, log?, did?); setup (acts; gives host, cli, did); login (acts; gives host, signin, did?); rename(to) (acts; gives host, repository, did); route (looks; only as the default in strategizing; gives folder, convention, host?, repository?, remote?, route?); verify (looks; only as the default in test; gives folder, host?, repository?, remote?, checks?, runs?, run?, log?). Knows clis by host, read from `host`, setting cli tool: github, gitlab.")
    }

    /// No sentence of the summary, the guide or a field's note names what a call with no action does beside a phase: the
    /// declaration alone says it, read off `GitMoment.bare`, so no prose drifts from it.
    func testOnlyTheDeclarationSaysWhatEachPhaseDoes() throws {
        let defaults = GitDefault.allCases.map { "`\($0.rawValue)`" }
        let phases = try NSRegularExpression(pattern: #"\b(sourcing|strategizing|craft|test|gathers|plan is written|while it works|work is checked)\b"#,
                                             options: .caseInsensitive)
        for sentence in ([GitAgent.summary, GitAgent.guide] + GitAgent.fields.values).flatMap({ $0.components(separatedBy: ". ") }) {
            guard phases.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)) != nil else { continue }
            XCTAssertNil(defaults.first { sentence.contains($0) }, "a phase's default, in prose: \(sentence)")
        }
    }

    func testALookAndAnActAnswerPassTheCheckAtTheDoor() async throws {
        // Bare calls in each phase, and looks named: through the door every call passes, which holds the answer.
        for (phase, action) in [(AgentPhase.sourcing, "status"), (.strategizing, "route"), (.craft, "status"), (.test, "verify")] {
            let answer = try await call([:], recorded: "stands.json", phase: phase)
            XCTAssertEqual(answer["action"], .string(action), phase.rawValue)
            XCTAssertEqual(breaks(answer, named: nil, phase: phase), [], phase.rawValue)
        }
        let shown = try await call(["action": "show"], recorded: "stands.json", phase: .strategizing)
        XCTAssertEqual(breaks(shown, named: "show", phase: .strategizing), [])
        XCTAssertNotNil(shown["remote"], "a repository shown")

        // Acts: a create that pushes, and a delete on the person's words.
        let created = try await call(["action": "create"], recorded: "create.json", ask: "put this on GitHub", phase: .craft)
        XCTAssertEqual(breaks(created, named: "create", phase: .craft), [])
        for key in GitAction.create.gives { XCTAssertNotNil(created[key.rawValue], key.rawValue) }
        let deleted = try await call(["action": "delete"], recorded: "delete.json", ask: "delete the tidegauge repository", phase: .craft)
        XCTAssertEqual(breaks(deleted, named: "delete", phase: .craft), [])

        // An answer that broke its declaration is said in so many words.
        var short = created
        short["remote"] = nil
        short["pulls"] = .array([])
        XCTAssertEqual(breaks(short, named: "create", phase: .craft),
                       ["`create` gives `remote`, and the answer carries none",
                        "`pulls` is not a key `create` gives: it gives `host`, `repository`, `remote`, `did`"])
    }

    func testHistoryLooksInEveryPhaseAndItsSignInAnswerPassesTheCheck() async throws {
        let declared = try XCTUnwrap(GitAgent.actions.first { $0.name == "history" })
        XCTAssertEqual(declared.effect, .looks)
        XCTAssertEqual(declared.reads, ["host", "owner", "name", "number", "url", "into"])
        XCTAssertEqual(declared.required, [])
        XCTAssertEqual(declared.gives, ["host", "repository", "history"])
        XCTAssertEqual(declared.mayGive, ["signin"])
        XCTAssertEqual(declared.makes, [], "what it writes is the caller's folder's, never a thing made on a host")
        XCTAssertEqual(declared.defaultIn, [])
        // A private repository gh's login cannot see, in every phase: the token asked for by name, never a refusal.
        for phase in AgentPhase.allCases {
            let answer = try await call(["action": "history", "url": "https://github.com/harbor/tidebook/pull/7"], recorded: "history-private.json",
                                        ask: "review harbor/tidebook#7", phase: phase)
            XCTAssertEqual(answer["action"], .string("history"), phase.rawValue)
            XCTAssertEqual(breaks(answer, named: "history", phase: phase), [], phase.rawValue)
            guard case .array(let interactions)? = answer["interactions"], case .object(let secret)? = interactions.first else {
                return XCTFail("no interaction in \(phase.rawValue)")
            }
            XCTAssertEqual(secret["kind"], .string("secret"))
            XCTAssertEqual(secret["name"], .string("GH_TOKEN"))
            guard case .object(let history)? = answer["history"], case .object(let access)? = history["access"] else { return XCTFail("no history") }
            XCTAssertEqual(access["reason"], .string("private-or-missing"))
            XCTAssertEqual(history["into"], .string(support.appendingPathComponent("history").path), "left out, the agent's own folder")
        }
    }

    func testACallThatLeavesOutAFieldItsActionRequiresIsRefusedBeforeItRuns() async throws {
        for (action, field) in [("tag", "tag"), ("release", "tag"), ("rename", "to")] {
            do {
                _ = try await call(["action": action], recorded: "stands.json", ask: "rename it", phase: .craft)
                XCTFail("\(action) ran without \(field)")
            } catch {
                let refusal = try XCTUnwrap(AgentRefusal.of(error))
                XCTAssertEqual(refusal.kind, .input, action)
                XCTAssertEqual(refusal.reasons, ["`\(action)` requires `\(field)`: the call left it out"])
            }
        }
    }

    // MARK: Support

    /// A call through the door, as a host makes it, over one file of recorded answers: the answer as JSON.
    func call(_ input: [String: Any], recorded: String, ask: String? = nil, phase: AgentPhase) async throws -> [String: AgentJSON] {
        setenv(RecordedRunner.variable, GitAgentTests.fixtures.appendingPathComponent(recorded).path, 1)
        let data = try await package.perform(try JSONSerialization.data(withJSONObject: input),
                                             host: AgentHost(directory: GitAgentTests.folder, ask: ask, phase: phase, support: support.path))
        guard case .object(let answer)? = AgentJSON(data: data) else { throw XCTSkip("an answer is an object") }
        return answer
    }

    /// Every way `answer`, to a call that named `named` in `phase`, breaks the answer standard or the action it says it
    /// did; empty when it keeps both. The runner's stamp (`format`, `agent`) is set aside first: the standard holds what
    /// the agent itself encodes.
    func breaks(_ answer: [String: AgentJSON], named: String?, phase: AgentPhase) -> [String] {
        let own = answer.filter { $0.key != "format" && $0.key != "agent" }
        return AgentAnswerCheck.problems(in: own, word: package.word, makes: package.makes, directory: GitAgentTests.folder, quiet: phase.changes ? nil : phase,
                                         secrets: package.secrets)
            + AgentAnswerCheck.actionProblems(in: own, word: package.word, actions: package.actions, output: package.output,
                                              named: named, phase: phase, phases: package.phases, directory: GitAgentTests.folder)
    }

    /// The keys an answer of `result` encodes beside the standard's, sorted.
    func ownKeys(_ result: GitResult) throws -> [String] {
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(result)) as? [String: Any])
        return object.keys.filter { !AgentAnswerStandard.reserved.contains($0) }.sorted()
    }
}
