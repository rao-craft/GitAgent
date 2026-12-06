import Foundation
import GitCore
import GraniteAgents
import XCTest
@testable import GitAgent

/// The package installed as Craft installs it (Granite's `AgentInstaller`: a runner of one executable, built in
/// release) and called over the wire in a process of its own. Gated (`GIT_BUILD=1`): a build takes a minute.
final class GitBuildTests: XCTestCase {
    func testTheInstalledRunnerAnswersOverTheWire() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GIT_BUILD"] == "1", "set GIT_BUILD=1 to install and run the agent")
        let package = GitAgentTests.fixtures.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let shelf = try Self.folder()
        // The host's folder: a real one named as the recordings name the project, since a runner is started in it.
        let project = try Self.folder().appendingPathComponent("tidegauge", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        // A copy, as Craft installs from a clone: `swift test` holds this package's own folder, and the installer's
        // `swift package dump-package` there would wait on it for good.
        let source = try Self.folder().appendingPathComponent("GitAgent")
        addTeardownBlock {
            for url in [shelf, project.deletingLastPathComponent(), source.deletingLastPathComponent()] { try? FileManager.default.removeItem(at: url) }
        }
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for item in ["Package.swift", "Package.resolved", "Sources", "Tests"] {
            try FileManager.default.copyItem(at: package.appendingPathComponent(item), to: source.appendingPathComponent(item))
        }
        let installation = try await AgentInstaller(folder: shelf).install(.path(source.path))
        XCTAssertEqual(installation.name, "GitAgent")
        let executable = AgentShelf(folder: shelf).executable(of: installation)

        let entries = try await AgentProcess(executable: executable).describe()
        XCTAssertEqual(entries.map(\.word), ["git"])
        XCTAssertEqual(entries[0].phases, [.sourcing, .strategizing, .craft, .test], "where it is available rides its entry")
        XCTAssertEqual(entries[0].requires, [.internet])
        XCTAssertEqual(entries[0].lanes, 1)

        // The phase a call was made in crosses the wire on the host's offer, and the agent answers for it.
        var environment = ProcessInfo.processInfo.environment
        environment[RecordedRunner.variable] = GitAgentTests.fixtures.appendingPathComponent("stands.json").path
        let support = shelf.appendingPathComponent("support").path
        let planned = try await AgentProcess(executable: executable, environment: environment)
            .perform(word: "git", input: Data("{}".utf8), host: AgentHost(directory: project.path, ask: "plan the release", phase: .strategizing, support: support))
        let route = try JSONDecoder().decode(GitResult.self, from: planned)
        XCTAssertEqual(route.action, "route")
        XCTAssertEqual(route.route?.owner, "tidewater")
        XCTAssertEqual(route.paths, [])

        // The declaration rides the entry, and a package described from it, as a host holds an installed runner, holds
        // every answer to it at its own door: a bare call in each phase, and a call that leaves out what its action
        // requires refused there before the runner is started.
        let entry = entries[0]
        XCTAssertEqual(AgentActionCheck.problems(entry), [], "the entry keeps its declaration")
        XCTAssertEqual(entry.actions, GitAgent.actions)
        XCTAssertEqual(entry.references, GitAgent.references)
        XCTAssertEqual(entry.output, AnyAgentPackage(GitAgent.self).output)
        let recorded = environment
        guard case .package(let described) = entry.rosterEntry(perform: { input, host in
            try await AgentProcess(executable: executable, environment: recorded).perform(word: "git", input: input, host: host)
        }) else { return XCTFail("git is a package") }
        for (phase, action) in [(AgentPhase.sourcing, "status"), (.strategizing, "route"), (.test, "verify")] {
            let answer = try await described.perform(Data("{}".utf8), host: AgentHost(directory: project.path, ask: "is this pushed?", phase: phase, support: support))
            XCTAssertEqual(try JSONDecoder().decode(GitResult.self, from: answer).action, action, phase.rawValue)
        }
        do {
            _ = try await described.perform(Data(#"{"action": "tag"}"#.utf8), host: AgentHost(directory: project.path, ask: "tag it", phase: .craft, support: support))
            XCTFail("a tag was asked for with no tag")
        } catch {
            XCTAssertEqual(AgentRefusal.of(error)?.reasons, ["`tag` requires `tag`: the call left it out"])
        }

        // An acting call: what it did, read back, and the route kept in the folder the host gave it.
        environment[RecordedRunner.variable] = GitAgentTests.fixtures.appendingPathComponent("create.json").path
        let input = try JSONSerialization.data(withJSONObject: ["action": "create"])
        let created = try await AgentProcess(executable: executable, environment: environment)
            .perform(word: "git", input: input, host: AgentHost(directory: project.path, ask: "put this on GitHub", phase: .craft, support: support))
        let result = try JSONDecoder().decode(GitResult.self, from: created)
        XCTAssertEqual(result.did?.map(\.kind), ["repository", "push"])
        XCTAssertEqual(result.made.map(\.name), ["mara/tidegauge", "mara/tidegauge@main"])
        XCTAssertEqual(Routes(support: support)?.all().map { "\($0.owner)/\($0.name)" }, ["mara/tidegauge"], "the route is kept in the folder the host gave it")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: project.path), [], "and nothing is written in the project")

        // `history` looks: a private pull request gh's login cannot see, answered over the wire in a phase where nothing
        // changes, with the token asked for by name and nothing written in the project.
        environment[RecordedRunner.variable] = GitAgentTests.fixtures.appendingPathComponent("history-private.json").path
        let review = try JSONSerialization.data(withJSONObject: ["action": "history", "url": "https://github.com/harbor/tidebook/pull/7"])
        let asked = try await AgentProcess(executable: executable, environment: environment)
            .perform(word: "git", input: review, host: AgentHost(directory: project.path, ask: "review harbor/tidebook#7", phase: .sourcing, support: support))
        let history = try JSONDecoder().decode(GitResult.self, from: asked)
        XCTAssertEqual(history.history?.access.reason, .privateOrMissing)
        XCTAssertEqual(history.history?.into, support + "/history", "left out, the agent's own folder")
        XCTAssertEqual(history.interactions, [.secret(GitAgent.secret(.github), title: "A GitHub token for gh")])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: project.path), [])
        environment[RecordedRunner.variable] = GitAgentTests.fixtures.appendingPathComponent("create.json").path

        // A refusal keeps its kind across the wire.
        do {
            _ = try await AgentProcess(executable: executable, environment: environment)
                .perform(word: "git", input: input, host: AgentHost(directory: project.path, ask: "put this on GitHub", phase: .sourcing, support: support))
            XCTFail("an acting call was answered while a turn gathers")
        } catch AgentRemoteError.refused(let word, let refusal, _) {
            XCTAssertEqual(word, "git")
            XCTAssertEqual(refusal.kind, .call)
            XCTAssertTrue(try XCTUnwrap(refusal.reasons.first).contains("Put it in the plan as a step"), "the fix crosses with it")
        }

        // `login` over the wire, against the stand-in `gh`: a token the host holds crosses on the runner's standard input
        // and reaches the CLI's; the sign-in page is answered while the CLI still waits, which a runner that handed the
        // CLI its pipe to the host could not do.
        let state = try Self.folder()
        addTeardownBlock {
            FileManager.default.createFile(atPath: state.appendingPathComponent("entered").path, contents: Data())
            try? FileManager.default.removeItem(at: state)
        }
        var signing = ProcessInfo.processInfo.environment
        signing[RecordedRunner.variable] = nil
        signing["PATH"] = GitSigninTests.stand.path + ":/usr/bin:/bin"
        signing["GIT_SIGNIN_STATE"] = state.path
        // git's own config for the test, which `gh auth setup-git` writes after a login: never the person's.
        signing["GIT_CONFIG_GLOBAL"] = state.appendingPathComponent("gitconfig").path
        let login = try JSONSerialization.data(withJSONObject: ["action": "login"])
        let token = "tok_madeup_0123456789"
        let signedIn = try await AgentProcess(executable: executable, environment: signing)
            .perform(word: "git", input: login, host: AgentHost(directory: project.path, ask: "sign in to GitHub", phase: .craft, support: support,
                                                                secrets: ["GH_TOKEN": token]))
        XCTAssertEqual(try JSONDecoder().decode(GitResult.self, from: signedIn).did?.map(\.state), [.created])
        XCTAssertEqual(try String(contentsOf: state.appendingPathComponent("stdin"), encoding: .utf8), token, "the CLI read it on its standard input")
        XCTAssertFalse(try String(contentsOf: state.appendingPathComponent("argv"), encoding: .utf8).contains(token), "never an argument")
        XCTAssertFalse(String(decoding: signedIn, as: UTF8.self).contains(token), "never in what crosses back")

        try FileManager.default.removeItem(at: state.appendingPathComponent("signed-in"))
        let began = Date()
        let waiting = try await AgentProcess(executable: executable, environment: signing)
            .perform(word: "git", input: login, host: AgentHost(directory: project.path, ask: "sign in to GitHub", phase: .craft, support: support))
        XCTAssertLessThan(Date().timeIntervalSince(began), 15, "answered while the sign-in waits up to 30 seconds")
        XCTAssertEqual(try JSONDecoder().decode(GitResult.self, from: waiting).interactions,
                       [.signin(url: "https://github.com/login/device", code: "WDJB-MJHT", title: "Sign gh in to GitHub")])
        let record = try XCTUnwrap(Signins(support: support)?.read(.github))
        XCTAssertEqual(kill(record.pid, 0), 0, "the sign-in outlives the runner that started it")
        FileManager.default.createFile(atPath: state.appendingPathComponent("entered").path, contents: Data())
        for _ in 0..<200 where kill(record.pid, 0) == 0 { try await Task.sleep(nanoseconds: 50_000_000) }
        let done = try await AgentProcess(executable: executable, environment: signing)
            .perform(word: "git", input: login, host: AgentHost(directory: project.path, ask: "sign in to GitHub", phase: .craft, support: support))
        XCTAssertEqual(try JSONDecoder().decode(GitResult.self, from: done).did?.map(\.state), [.created], "a later call reads the login back")
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("git-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
