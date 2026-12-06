import Foundation
import GitCore
import GraniteAgents
import XCTest
@testable import GitAgent

/// `login` as a host calls it, through the roster and Granite's checks: the sign-in page and code as a `signin`
/// interaction, the login read back by a later call, a token the host holds reaching the CLI's standard input and no
/// answer, GitLab's token asked for by name, and git's credential helper made `gh`'s after a login it made. The real
/// `ProcessRunner` runs a stand-in `gh` (`Fixtures/signin/gh`) that prints a code and a page and waits for the test to
/// say the person entered it; it reaches nothing, and git's config is a file of the test's own (`GIT_CONFIG_GLOBAL`).
final class GitSigninTests: XCTestCase {
    static let stand = GitAgentTests.fixtures.deletingLastPathComponent().appendingPathComponent("signin", isDirectory: true)
    /// A made-up token: nothing real is ever handed to a test.
    let token = "tok_madeup_0123456789"

    var root: URL!
    var state: URL!
    var support: URL!
    var work: URL!
    var gitConfig: URL!
    var path: String?
    var global: String?

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("git-signin-\(UUID().uuidString.prefix(8))", isDirectory: true)
        state = root.appendingPathComponent("state", isDirectory: true)
        support = root.appendingPathComponent("support", isDirectory: true)
        work = root.appendingPathComponent("work", isDirectory: true)
        for url in [state, support, work] { try FileManager.default.createDirectory(at: url!, withIntermediateDirectories: true) }
        gitConfig = root.appendingPathComponent("gitconfig")
        path = ProcessInfo.processInfo.environment["PATH"]
        global = ProcessInfo.processInfo.environment["GIT_CONFIG_GLOBAL"]
        setenv("PATH", Self.stand.path + ":/usr/bin:/bin", 1)
        setenv("GIT_SIGNIN_STATE", state.path, 1)
        // git's own config for the test: never the person's.
        setenv("GIT_CONFIG_GLOBAL", gitConfig.path, 1)
        unsetenv(RecordedRunner.variable)
    }

    override func tearDownWithError() throws {
        // A sign-in a failed test left waiting is told the person finished, so it ends.
        FileManager.default.createFile(atPath: state.appendingPathComponent("entered").path, contents: Data())
        if let path { setenv("PATH", path, 1) }
        if let global { setenv("GIT_CONFIG_GLOBAL", global, 1) } else { unsetenv("GIT_CONFIG_GLOBAL") }
        unsetenv("GIT_SIGNIN_STATE")
        unsetenv(RecordedRunner.variable)
        try? FileManager.default.removeItem(at: root)
    }

    func call(_ input: [String: Any], secrets: AgentHostSecrets = .none) async throws -> (data: Data, object: [String: Any]) {
        let data = try await AnyAgentPackage(GitAgent.self).perform(try JSONSerialization.data(withJSONObject: input),
                                                                   host: AgentHost(directory: work.path, ask: "sign in to GitHub", phase: .craft,
                                                                                   support: support.path, secrets: secrets))
        return (data, try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any]))
    }

    func testTheTokensItMayAskForAreDeclared() {
        let git = AnyAgentPackage(GitAgent.self)
        XCTAssertEqual(git.secrets.map(\.name), ["GH_TOKEN", "GITLAB_TOKEN"])
        XCTAssertTrue(git.secrets.allSatisfy { $0.url?.hasPrefix("https://") == true && !$0.why.isEmpty })
        XCTAssertTrue(try XCTUnwrap(git.secrets.first?.why).contains("`repo`, `read:org`, `gist` and `workflow`"))
    }

    func testALoginAnswersTheSignInPageAndALaterOneReadsTheLoginBack() async throws {
        let began = Date()
        let (_, waiting) = try await call(["action": "login"])
        XCTAssertLessThan(Date().timeIntervalSince(began), 15, "answered while the sign-in still waits")
        let interactions = try XCTUnwrap(waiting["interactions"] as? [[String: Any]])
        XCTAssertEqual(interactions.count, 1)
        XCTAssertEqual(interactions[0]["kind"] as? String, "signin")
        XCTAssertEqual(interactions[0]["url"] as? String, "https://github.com/login/device")
        XCTAssertEqual(interactions[0]["code"] as? String, "WDJB-MJHT")
        XCTAssertEqual(interactions[0]["title"] as? String, "Sign gh in to GitHub")
        XCTAssertNil(interactions[0]["paths"], "about no file")
        XCTAssertEqual((waiting["signin"] as? [String: Any])?["state"] as? String, "waiting")
        XCTAssertEqual((waiting["expected"] as? [[String: Any]])?.compactMap { $0["kind"] as? String }, ["login"])
        XCTAssertEqual((waiting["made"] as? [Any])?.count, 0)
        let argv = try String(contentsOf: state.appendingPathComponent("argv"), encoding: .utf8)
        XCTAssertTrue(argv.contains("auth login --web --hostname github.com\n"))
        XCTAssertFalse(argv.contains("--git-protocol"), "gh's own setting is left as it is")
        XCTAssertFalse(argv.contains("auth setup-git"), "git is left as it is while the person has yet to finish")
        let record = try XCTUnwrap(Signins(support: support.path)?.read(.github))
        XCTAssertEqual(kill(record.pid, 0), 0, "the sign-in runs on after the call answered")

        // The person enters the code; the stand-in signs in and ends.
        FileManager.default.createFile(atPath: state.appendingPathComponent("entered").path, contents: Data())
        for _ in 0..<200 where kill(record.pid, 0) == 0 { try await Task.sleep(nanoseconds: 50_000_000) }
        let (_, done) = try await call(["action": "login"])
        let did = try XCTUnwrap(done["did"] as? [[String: Any]])
        XCTAssertEqual(did.first?["kind"] as? String, "login")
        XCTAssertEqual(did.first?["state"] as? String, "created")
        XCTAssertEqual((done["made"] as? [[String: Any]])?.first?["name"] as? String, "github.com")
        XCTAssertEqual((done["interactions"] as? [Any])?.count, 0)
        XCTAssertEqual((done["signin"] as? [String: Any])?["user"] as? String, "mara")
        XCTAssertNil(Signins(support: support.path)?.read(.github))
        try assertGitPushesWithGh(done)
    }

    /// The login just made is the one git pushes with over https: `gh auth setup-git` ran, git's config names `gh`'s
    /// helper after the empty one that clears the rest, and the answer says so with no problem.
    func assertGitPushesWithGh(_ answer: [String: Any], file: StaticString = #filePath, line: UInt = #line) throws {
        let argv = try String(contentsOf: state.appendingPathComponent("argv"), encoding: .utf8)
        XCTAssertTrue(argv.contains("auth setup-git --hostname github.com"), file: file, line: line)
        let config = try String(contentsOf: gitConfig, encoding: .utf8)
        XCTAssertTrue(config.contains("[credential \"https://github.com\"]"), config, file: file, line: line)
        XCTAssertTrue(config.contains("auth git-credential"), config, file: file, line: line)
        XCTAssertTrue(try XCTUnwrap(answer["notes"] as? [String]).contains { $0.contains("made `gh` git's credential helper for https://github.com") }, file: file, line: line)
        XCTAssertEqual((answer["problems"] as? [Any])?.count, 0, file: file, line: line)
    }

    func testATokenTheHostHoldsReachesOnlyTheCLIsStandardInput() async throws {
        let (data, object) = try await call(["action": "login"], secrets: ["GH_TOKEN": token])
        XCTAssertEqual((object["did"] as? [[String: Any]])?.first?["state"] as? String, "created")
        XCTAssertEqual(try String(contentsOf: state.appendingPathComponent("stdin"), encoding: .utf8), token, "read on standard input")
        let argv = try String(contentsOf: state.appendingPathComponent("argv"), encoding: .utf8)
        XCTAssertTrue(argv.contains("auth login --hostname github.com --with-token"))
        XCTAssertFalse(argv.contains(token), "never an argument")
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(token), "never in the answer")
        XCTAssertTrue(try XCTUnwrap(object["notes"] as? [String]).contains { $0.contains("with the GH_TOKEN the host holds") })
        try assertGitPushesWithGh(object)
    }

    func testGitLabAsksForItsTokenByNameAndTheAnswerHoldsNoValue() async throws {
        let recorded = root.appendingPathComponent("recorded.json")
        try #"[{"command":"glab auth status --hostname gitlab.com","status":1,"err":"gitlab.com\n  x gitlab.com: API call failed: GET https://gitlab.com/api/v4/user: 401 {message: 401 Unauthorized}\n"}]"#
            .write(to: recorded, atomically: true, encoding: .utf8)
        setenv(RecordedRunner.variable, recorded.path, 1)
        let (_, object) = try await call(["action": "login", "host": "gitlab"])
        let interactions = try XCTUnwrap(object["interactions"] as? [[String: Any]])
        XCTAssertEqual(interactions.count, 1)
        XCTAssertEqual(interactions[0]["kind"] as? String, "secret")
        XCTAssertEqual(interactions[0]["name"] as? String, "GITLAB_TOKEN")
        XCTAssertEqual(interactions[0]["url"] as? String, GitHost.gitlab.secret.url)
        XCTAssertTrue(Set(interactions[0].keys).isSubset(of: Set(AgentInteraction.secretKeys)), "nothing beside the name that could hold a value")
        XCTAssertEqual((object["signin"] as? [String: Any])?["state"] as? String, "asked")
        XCTAssertEqual((object["problems"] as? [[String: Any]])?.first?["kind"] as? String, "signin")
    }
}
