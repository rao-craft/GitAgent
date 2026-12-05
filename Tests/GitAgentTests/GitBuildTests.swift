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
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("git-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
