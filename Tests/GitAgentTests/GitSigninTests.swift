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
/// `history` of a private repository runs the same sign-in, then reads as the login it made: the stand-in serves
/// recorded GitHub answers, a stand-in `curl` (`Fixtures/signin/curl`) answers 404 to a reader with no login, and git
/// fetches from a fixture origin that `https://github.com/harbor/tidebook.git` is rewritten to.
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
        for name in ["GIT_SIGNIN_API", "GIT_CONFIG_COUNT", "GIT_CONFIG_KEY_0", "GIT_CONFIG_VALUE_0"] { unsetenv(name) }
        try? FileManager.default.removeItem(at: root)
    }

    func call(_ input: [String: Any], secrets: AgentHostSecrets = .none, ask: String = "sign in to GitHub",
              phase: AgentPhase = .craft) async throws -> (data: Data, object: [String: Any]) {
        let data = try await AnyAgentPackage(GitAgent.self).perform(try JSONSerialization.data(withJSONObject: input),
                                                                   host: AgentHost(directory: work.path, ask: ask, phase: phase,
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

    // MARK: history

    func testHistoryOfAPrivateRepositorySignsGhInAndThenReadsAsThatLogin() async throws {
        let head = try privateRepository()
        let into = root.appendingPathComponent("into").path
        let input: [String: Any] = ["action": "history", "url": "https://github.com/harbor/tidebook/pull/3", "into": into]

        // No one can see it: gh's own sign-in, as `login` starts it.
        let (data, waiting) = try await call(input, ask: "review this pull request", phase: .sourcing)
        let interactions = try XCTUnwrap(waiting["interactions"] as? [[String: Any]])
        XCTAssertEqual(interactions.count, 1)
        XCTAssertEqual(interactions[0]["kind"] as? String, "signin")
        XCTAssertEqual(interactions[0]["url"] as? String, "https://github.com/login/device")
        XCTAssertEqual(interactions[0]["code"] as? String, "WDJB-MJHT")
        let access = try XCTUnwrap((waiting["history"] as? [String: Any])?["access"] as? [String: Any])
        XCTAssertEqual(access["read"] as? Bool, false)
        XCTAssertEqual(access["reason"] as? String, "signed-out")
        XCTAssertEqual((waiting["signin"] as? [String: Any])?["state"] as? String, "waiting")
        for phase in AgentPhase.allCases { XCTAssertEqual(breaks(data, phase: phase), [], phase.rawValue) }
        let curled = try String(contentsOf: state.appendingPathComponent("curl-argv"), encoding: .utf8)
        XCTAssertTrue(curled.contains("https://api.github.com/repos/harbor/tidebook/pulls/3"), "read with no login first")
        let record = try XCTUnwrap(Signins(support: support.path)?.read(.github))

        // The person enters the code; the next call reads as the login it made.
        FileManager.default.createFile(atPath: state.appendingPathComponent("entered").path, contents: Data())
        for _ in 0..<200 where kill(record.pid, 0) == 0 { try await Task.sleep(nanoseconds: 50_000_000) }
        let (readData, read) = try await call(input, ask: "review this pull request", phase: .sourcing)
        let history = try XCTUnwrap(read["history"] as? [String: Any])
        let readAccess = try XCTUnwrap(history["access"] as? [String: Any])
        XCTAssertEqual(readAccess["read"] as? Bool, true)
        XCTAssertEqual(readAccess["as"] as? String, "gh")
        XCTAssertEqual(readAccess["user"] as? String, "mara")
        XCTAssertEqual(readAccess["visibility"] as? String, "private")
        XCTAssertEqual((history["pull"] as? [String: Any])?["state"] as? String, "open")
        XCTAssertEqual((read["interactions"] as? [Any])?.count, 0)
        let fetched = try XCTUnwrap(history["fetched"] as? [[String: Any]])
        XCTAssertEqual(fetched.first?["sha"] as? String, head)
        XCTAssertEqual(fetched.first?["as"] as? String, "head")
        for phase in AgentPhase.allCases { XCTAssertEqual(breaks(readData, phase: phase), [], phase.rawValue) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: into + "/harbor/tidebook/pull/3/records/pull.json"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: into + "/harbor/tidebook.git/HEAD"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: work.path), [], "nothing is written in the host's folder")
        let argv = try String(contentsOf: state.appendingPathComponent("argv"), encoding: .utf8)
        XCTAssertFalse(argv.contains("refs/pull/3/merge"))
        XCTAssertFalse(argv.contains("auth setup-git"), "git's own config is left as it is")
    }

    /// Every way a `history` answer breaks the answer standard or what `history` declares, in `phase`.
    func breaks(_ data: Data, phase: AgentPhase) -> [String] {
        let package = AnyAgentPackage(GitAgent.self)
        guard case .object(let answer)? = AgentJSON(data: data) else { return ["the answer is no object"] }
        let own = answer.filter { $0.key != "format" && $0.key != "agent" }
        return AgentAnswerCheck.problems(in: own, word: package.word, makes: package.makes, directory: work.path, quiet: phase.changes ? nil : phase,
                                         secrets: package.secrets)
            + AgentAnswerCheck.actionProblems(in: own, word: package.word, actions: package.actions, output: package.output,
                                              named: "history", phase: phase, phases: package.phases, directory: work.path)
    }

    /// GitHub's side of a private `harbor/tidebook#3` (made up): a bare origin built here, which this test's git reads
    /// `https://github.com/harbor/tidebook.git` as, with the pull request's head under `refs/pull/3/head`; and the answers
    /// the stand-in gh serves to a login (none to a reader with none). Answers the head commit.
    func privateRepository() throws -> String {
        let origin = root.appendingPathComponent("origin.git", isDirectory: true)
        let source = root.appendingPathComponent("source", isDirectory: true)
        let answers = root.appendingPathComponent("answers", isDirectory: true)
        try FileManager.default.createDirectory(at: answers, withIntermediateDirectories: true)
        func git(_ arguments: [String], in directory: URL) throws -> String {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-c", "commit.gpgsign=false"] + arguments
            process.currentDirectoryURL = directory
            process.environment = ["PATH": "/usr/bin:/bin", "HOME": root.path, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
                                   "GIT_AUTHOR_NAME": "dev-one", "GIT_AUTHOR_EMAIL": "", "GIT_COMMITTER_NAME": "dev-one", "GIT_COMMITTER_EMAIL": "",
                                   "GIT_AUTHOR_DATE": "2026-03-01T10:00:00Z", "GIT_COMMITTER_DATE": "2026-03-01T10:00:00Z"]
            let out = Pipe()
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice
            try process.run()
            let printed = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw XCTSkip("fixture git \(arguments.joined(separator: " ")) failed") }
            return String(decoding: printed, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        try git(["init", "-q", "--bare", origin.path], in: root)
        try git(["config", "uploadpack.allowAnySHA1InWant", "true"], in: origin)
        try git(["init", "-q", "-b", "main", source.path], in: root)
        try "# tidebook\n".write(to: source.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        try git(["add", "-A"], in: source)
        try git(["commit", "-q", "-m", "Start tidebook"], in: source)
        let base = try git(["rev-parse", "HEAD"], in: source)
        try git(["checkout", "-q", "-b", "moorings"], in: source)
        try "north\nsouth\n".write(to: source.appendingPathComponent("moorings.md"), atomically: true, encoding: .utf8)
        try git(["add", "-A"], in: source)
        try git(["commit", "-q", "-m", "List the moorings"], in: source)
        let head = try git(["rev-parse", "HEAD"], in: source)
        try git(["push", "-q", origin.path, "main", "moorings:refs/pull/3/head"], in: source)
        setenv("GIT_CONFIG_COUNT", "1", 1)
        setenv("GIT_CONFIG_KEY_0", "url.file://\(origin.path).insteadOf", 1)
        setenv("GIT_CONFIG_VALUE_0", "https://github.com/harbor/tidebook.git", 1)
        setenv("GIT_SIGNIN_API", answers.path, 1)

        func answer(_ key: String, _ body: Any) throws {
            let json = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
            let printed = "HTTP/2.0 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nX-Ratelimit-Limit: 5000\r\nX-Ratelimit-Remaining: 4999\r\nX-Ratelimit-Reset: 1772362800\r\n\r\n"
            try (Data(printed.utf8) + json).write(to: answers.appendingPathComponent(key + ".http"))
        }
        let rate: [String: Any] = ["limit": 5_000, "cost": 1, "remaining": 4_998, "resetAt": "2026-03-01T11:00:00Z"]
        let none: [String: Any] = ["totalCount": 0, "pageInfo": ["hasNextPage": false, "endCursor": NSNull()], "nodes": []]
        let pull = "repos_harbor_tidebook_pulls_3"
        try answer(pull, [
            "number": 3, "title": "List the moorings", "state": "open", "draft": false, "user": ["login": "dev-one"],
            "created_at": "2026-03-01T10:00:00Z", "updated_at": "2026-03-01T10:05:00Z", "merged": false, "merged_at": NSNull(), "closed_at": NSNull(),
            "merge_commit_sha": NSNull(), "merged_by": NSNull(),
            "head": ["ref": "moorings", "sha": head, "repo": ["full_name": "harbor/tidebook"]],
            "base": ["ref": "main", "sha": base, "repo": ["full_name": "harbor/tidebook", "visibility": "private", "private": true]],
            "commits": 1, "changed_files": 1, "comments": 0, "review_comments": 0,
        ] as [String: Any])
        try answer(pull + "_commits_per_page_100_page_1", [["sha": head, "commit": ["message": "List the moorings"]]])
        try answer(pull + "_files_per_page_100_page_1", [["filename": "moorings.md", "status": "added", "additions": 2, "deletions": 0]])
        try answer(pull + "_reviews_per_page_100_page_1", [Any]())
        try answer(pull + "_comments_per_page_100_page_1", [Any]())
        try answer("repos_harbor_tidebook_issues_3_comments_per_page_100_page_1", [Any]())
        try answer("graphql_GitHistoryHeader", ["data": ["rateLimit": rate, "repository": ["pullRequest": ["id": "PR_3", "title": "List the moorings", "userContentEdits": none]]]])
        try answer("graphql_GitHistoryTimeline", ["data": ["rateLimit": rate, "repository": ["pullRequest": ["timelineItems": [
            "totalCount": 1, "pageInfo": ["hasNextPage": false, "endCursor": NSNull()],
            "nodes": [["__typename": "PullRequestCommit", "id": "PRC_1", "commit": ["oid": head]]]]]]]])
        try answer("graphql_GitHistoryThreads", ["data": ["rateLimit": rate, "repository": ["pullRequest": ["reviewThreads": none]]]])
        try answer("repos_harbor_tidebook_commits_\(head)_check-runs_per_page_100_page_1",
                   ["total_count": 1, "check_runs": [["id": 9001, "name": "test", "status": "completed", "conclusion": "success", "head_sha": head]]])
        try answer("repos_harbor_tidebook_commits_\(head)_status", ["state": "success", "statuses": [], "sha": head, "total_count": 0])
        return head
    }
}
