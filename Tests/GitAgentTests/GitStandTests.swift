import Foundation
import GitCore
import GraniteAgents
import XCTest
@testable import GitAgent

/// The real agent against stand-in CLIs: `gh` and `glab` scripts that answer as the real ones do, over a state folder
/// and bare repositories that stand in for the hosts, so a whole flow runs (create, push, read back, pull request,
/// tag, release, a failing run's log, visibility) and nothing real is reached. Gated: `GIT_STAND` is the absolute
/// path of the stand folder (its `standenv.py`, `lib/stand_git.py`, `seeds/example-git.json`, `bin/gh`, `bin/glab`).
final class GitStandTests: XCTestCase {
    /// One run's world: a state folder seeded with the example scenario, the environment the stand gives a run, and a
    /// folder to work in.
    struct Stand {
        let folder: URL
        let state: URL
        let work: URL
        let support: URL
        let environment: [String: String]

        init(stand: String) throws {
            folder = URL(fileURLWithPath: stand, isDirectory: true)
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("git-stand-\(UUID().uuidString.prefix(8))", isDirectory: true).resolvingSymlinksInPath()
            state = root.appendingPathComponent("state", isDirectory: true)
            work = root.appendingPathComponent("work", isDirectory: true)
            support = root.appendingPathComponent("support", isDirectory: true)
            for url in [state, work, support] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
            // The run's environment, as the stand prints it: `export K='V'` lines and one `unset` line.
            var environment = ProcessInfo.processInfo.environment
            let shell = try Self.sh(["/usr/bin/python3", "-I", folder.appendingPathComponent("standenv.py").path, "shell", state.path], in: root, environment: environment)
            for line in shell.split(separator: "\n") {
                if line.hasPrefix("export "), let equals = line.firstIndex(of: "=") {
                    let key = String(line[line.index(line.startIndex, offsetBy: 7)..<equals])
                    var value = String(line[line.index(after: equals)...])
                    if value.hasPrefix("'"), value.hasSuffix("'"), value.count >= 2 { value = String(value.dropFirst().dropLast()).replacingOccurrences(of: "'\\''", with: "'") }
                    environment[key] = value
                } else if line.hasPrefix("unset ") {
                    for key in line.split(separator: " ").dropFirst() { environment[String(key)] = nil }
                }
            }
            self.environment = environment
            _ = try Self.sh(["/usr/bin/python3", "-I", folder.appendingPathComponent("lib/stand_git.py").path, "seed", folder.appendingPathComponent("seeds/example-git.json").path],
                            in: root, environment: environment)
        }

        @discardableResult
        static func sh(_ words: [String], in directory: URL, environment: [String: String]) throws -> String {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = words
            process.currentDirectoryURL = directory
            process.environment = environment
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            try process.run()
            let printed = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let complained = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw NSError(domain: "stand", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "\(words.joined(separator: " ")): \(complained)\(printed)"])
            }
            return printed
        }

        @discardableResult
        func git(_ words: String..., in directory: URL) throws -> String {
            try Self.sh(["git"] + words, in: directory, environment: environment).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        /// A project folder with one commit.
        func project(_ name: String) throws -> URL {
            let url = work.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try git("init", "-q", "-b", "main", in: url)
            try identify(url)
            try "# \(name)\n".write(to: url.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
            try git("add", "-A", in: url)
            try git("commit", "-q", "-m", "Start \(name)", in: url)
            return url
        }

        func clone(_ address: String, as name: String) throws -> URL {
            let url = work.appendingPathComponent(name, isDirectory: true)
            try git("clone", "-q", address, url.path, in: work)
            try identify(url)
            return url
        }

        func identify(_ url: URL) throws {
            try git("config", "user.name", "Mara Tide", in: url)
            try git("config", "user.email", "mara@example.invalid", in: url)
        }

        func commit(_ file: String, _ text: String, _ message: String, in url: URL) throws -> String {
            try text.write(to: url.appendingPathComponent(file), atomically: true, encoding: .utf8)
            try git("add", "-A", in: url)
            try git("commit", "-q", "-m", message, in: url)
            return try git("rev-parse", "HEAD", in: url)
        }

        /// The agent, as a host calls it, with the stand's tools on its PATH.
        func call(_ input: GitAgent.Input, in directory: URL, ask: String? = nil, phase: AgentPhase? = nil) async throws -> GitResult {
            let git = GitRun(runner: ProcessRunner(environment: environment), routes: Routes(support: support.path),
                             limits: GitLimits(call: 30, push: 60, watch: 20, poll: 0.2, appear: 2))
            return try await GitAgent.perform(input, ask: ask, phase: phase, directory: directory.path, git: git)
        }

        /// Every call a stand-in logged, newest last.
        func log() throws -> [[String: Any]] {
            let text = (try? String(contentsOf: state.appendingPathComponent("calls.ndjson"), encoding: .utf8)) ?? ""
            return try text.split(separator: "\n").map { try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
        }

        /// A host's half of the stand's state.
        func hostState(_ host: String) throws -> [String: Any] {
            let data = try Data(contentsOf: state.appendingPathComponent("git.json"))
            let all = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            return try XCTUnwrap(all[host] as? [String: Any])
        }

        func repository(_ full: String, on host: String = "github") throws -> [String: Any]? {
            (try hostState(host)["repos"] as? [String: Any])?[full] as? [String: Any]
        }
    }

    func stand() throws -> Stand {
        let path = ProcessInfo.processInfo.environment["GIT_STAND"] ?? ""
        try XCTSkipUnless(path.hasPrefix("/"), "set GIT_STAND to the absolute path of the stand folder to run the agent against the stand-in CLIs")
        let made = try Stand(stand: path)
        // The run's world goes with the test: its state, its bare remotes, its work folder.
        addTeardownBlock { try? FileManager.default.removeItem(at: made.state.deletingLastPathComponent()) }
        return made
    }

    func refused(_ work: @autoclosure () async throws -> GitResult, file: StaticString = #filePath, line: UInt = #line) async -> AgentRefusal {
        do {
            let result = try await work()
            XCTFail("answered instead of refusing: \(result.notes)", file: file, line: line)
        } catch {
            if let refusal = AgentRefusal.of(error) { return refusal }
            XCTFail("not a refusal: \(error)", file: file, line: line)
        }
        return AgentRefusal(.host, "none")
    }

    func testTheStandInsAreTheToolsOnThePath() throws {
        let stand = try stand()
        // A run finds the tools the stand builds outside its own folder (`standenv.tools()`: launchers and compiled
        // programs, no source), so the stand-in on the PATH is in that folder, not in the stand's own bin/.
        let built = try Stand.sh(["/usr/bin/python3", "-I", "-c", "import sys; sys.path.insert(0, sys.argv[1]); import standenv; print(standenv.tools())", stand.folder.path],
                                 in: stand.work, environment: ProcessInfo.processInfo.environment).trimmingCharacters(in: .whitespacesAndNewlines)
        for tool in ["gh", "glab"] {
            XCTAssertEqual(ToolFinder.find(tool, path: stand.environment["PATH"]), built + "/bin/\(tool)", "\(tool) is the stand-in")
        }
    }

    /// A new project beside two of the studio's repositories: where it stands, the route, the refusal to act in a
    /// plan, then created under the org the folders beside it are under, pushed, and read back.
    func testANewProjectIsRoutedCreatedUnderTheOrgPushedAndReadBack() async throws {
        let stand = try stand()
        _ = try stand.clone("https://github.com/tidewater/tidegauge.git", as: "tidegauge")
        _ = try stand.clone("https://github.com/tidewater/harbor-notes.git", as: "harbor-notes")
        let project = try stand.project("tidebook")

        let standing = try await stand.call(.init(), in: project, phase: .sourcing)
        XCTAssertEqual(standing.action, "status")
        XCTAssertEqual(standing.folder?.branch, "main")
        XCTAssertNil(standing.repository)
        XCTAssertTrue(standing.notes[0].contains("has no remote"))

        let planned = try await stand.call(.init(), in: project, ask: "Put this on GitHub", phase: .strategizing)
        let route = try XCTUnwrap(planned.route)
        XCTAssertEqual([route.owner, route.name], ["tidewater", "tidebook"])
        XCTAssertEqual(route.why, "the 2 repositories beside this folder are all under tidewater (GitHub)")
        XCTAssertEqual(route.nameFree, true)
        XCTAssertEqual(route.visibility, .private)

        let early = await refused(try await stand.call(.init(action: .create), in: project, ask: "Put this on GitHub", phase: .strategizing))
        XCTAssertEqual(early.kind, .call)
        XCTAssertNil(try stand.repository("tidewater/tidebook"), "nothing was made while the plan was written")

        let created = try await stand.call(.init(action: .create, description: "The harbour's tide book"), in: project, ask: "Put this on GitHub", phase: .craft)
        XCTAssertEqual(created.repository, "tidewater/tidebook")
        XCTAssertEqual(created.did?.map { "\($0.kind) \($0.name) \($0.state.rawValue)" }, ["repository tidewater/tidebook created", "push tidewater/tidebook@main created"])
        XCTAssertEqual(created.expected.map(\.kind), ["repository", "push"])
        XCTAssertEqual(created.made.map(\.kind), ["repository", "push"])
        XCTAssertTrue(created.problems.isEmpty, "\(created.problems)")
        XCTAssertEqual(created.paths, [])
        let head = try stand.git("rev-parse", "HEAD", in: project)
        XCTAssertEqual(try stand.git("ls-remote", "origin", "refs/heads/main", in: project).split(separator: "\t").first.map(String.init), head, "the remote has the local head")
        let made = try XCTUnwrap(try stand.repository("tidewater/tidebook"))
        XCTAssertEqual(made["visibility"] as? String, "private", "private unless asked otherwise")
        XCTAssertEqual(made["description"] as? String, "The harbour's tide book")
        let logged = try XCTUnwrap(try stand.log().last { $0["action"] as? String == "create" })
        XCTAssertEqual(logged["owner"] as? String, "tidewater")
        XCTAssertEqual(logged["private"] as? Bool, true)
        let routes = try XCTUnwrap(Routes(support: stand.support.path)).all()
        XCTAssertEqual(routes.map { "\($0.owner)/\($0.name)" }, ["tidewater/tidebook"], "the route is kept once the push was read back")

        // Another commit, pushed and read back; then checked, with nothing to watch.
        let next = try stand.commit("tides.md", "# Tides\n", "List the tides", in: project)
        let pushed = try await stand.call(.init(action: .push), in: project, phase: .craft)
        XCTAssertEqual(pushed.did?.map(\.state), [.updated])
        XCTAssertTrue(try XCTUnwrap(pushed.did?.first?.checked).contains(String(next.prefix(7))))
        let checked = try await stand.call(.init(), in: project, phase: .test)
        XCTAssertEqual(checked.action, "verify")
        XCTAssertEqual(checked.folder?.inStep, true)
        XCTAssertTrue(checked.problems.isEmpty, "\(checked.problems)")
        XCTAssertFalse(try stand.log().contains { $0["unsupported"] as? Bool == true }, "every command the agent ran is one the stand-in answers")
    }

    /// A repository with a workflow: a push that breaks it is read back, its run watched, and its log read; then the
    /// fix. A branch becomes a pull request, a commit a tag and a release with a file.
    func testAFailingRunsLogAPullRequestATagAndARelease() async throws {
        let stand = try stand()
        let project = try stand.clone("https://github.com/tidewater/tidegauge.git", as: "tidegauge")

        let bad = try stand.commit("tidegauge/gauge.py", "def level(reading):\n    return reading * 0.1\n", "Scale the reading", in: project)
        let pushed = try await stand.call(.init(action: .push), in: project, phase: .craft)
        XCTAssertEqual(pushed.did?.first?.state, .updated)
        let checked = try await stand.call(.init(), in: project, phase: .test)
        XCTAssertEqual(checked.runs?.first?.commit, bad)
        XCTAssertEqual(checked.runs?.first?.conclusion, "failure")
        XCTAssertEqual(checked.run?.jobs?.first?.failedSteps, ["Run tests"])
        XCTAssertTrue(try XCTUnwrap(checked.log).contains("AssertionError: 4.2 != 0.42"), "the failed run's log is in the answer")
        XCTAssertEqual(checked.problems.map(\.kind), ["checks"])
        XCTAssertEqual(checked.checks?.first?.conclusion, "failure")

        let listed = try await stand.call(.init(action: .runs, limit: 5), in: project)
        XCTAssertEqual(listed.runs?.count, 2)
        let failedRun = try XCTUnwrap(listed.runs?.first?.id)
        let one = try await stand.call(.init(action: .runs, run: failedRun), in: project)
        XCTAssertTrue(try XCTUnwrap(one.log).contains("FAILED (failures=1)"))

        _ = try stand.commit("tidegauge/gauge.py", "def level(reading):\n    return reading * 0.01\n", "Put the scale back", in: project)
        _ = try await stand.call(.init(action: .push), in: project, phase: .craft)
        let fixed = try await stand.call(.init(), in: project, phase: .test)
        XCTAssertEqual(fixed.runs?.first?.conclusion, "success")
        XCTAssertTrue(fixed.problems.isEmpty, "\(fixed.problems)")

        // A tag the way this repository tags (annotated, with a v), and one that is taken.
        let tagged = try await stand.call(.init(action: .tag, tag: "v0.3.0", title: "tidegauge 0.3.0"), in: project, phase: .craft)
        XCTAssertEqual(tagged.did?.map { "\($0.kind) \($0.name) \($0.state.rawValue)" }, ["tag v0.3.0 created"])
        XCTAssertEqual(tagged.convention?.prefix, "v")
        XCTAssertEqual(tagged.convention?.annotated, true)
        XCTAssertEqual(try stand.git("cat-file", "-t", "v0.3.0", in: project), "tag", "annotated, as its tags are")
        let taken = await refused(try await stand.call(.init(action: .tag, tag: "v0.2.0"), in: project, phase: .craft))
        XCTAssertEqual(taken.kind, .call)
        XCTAssertTrue(taken.description.contains("v0.2.0 is taken"))
        XCTAssertTrue(taken.description.contains("v0.3.1"), "the next ones are named")

        // A release for the tag, with a file, read back by name and size.
        try "not a real archive either\n".write(to: project.appendingPathComponent("tidegauge-0.3.0.tar.gz"), atomically: true, encoding: .utf8)
        let released = try await stand.call(.init(action: .release, tag: "v0.3.0", title: "tidegauge 0.3.0", body: "- Lists the moorings.", files: ["tidegauge-0.3.0.tar.gz"]),
                                            in: project, phase: .craft)
        XCTAssertEqual(released.did?.map { "\($0.kind) \($0.name) \($0.state.rawValue)" }, ["release v0.3.0 created", "asset tidegauge-0.3.0.tar.gz created"])
        XCTAssertEqual(released.release?.assets?.map(\.size), [26])
        XCTAssertTrue(released.problems.isEmpty, "\(released.problems)")
        let releases = try XCTUnwrap(try stand.repository("tidewater/tidegauge")?["releases"] as? [[String: Any]])
        XCTAssertTrue(releases.contains { $0["tag"] as? String == "v0.3.0" && $0["name"] as? String == "tidegauge 0.3.0" })

        // A branch of its own becomes a pull request: pushed first, opened, then updated; never merged.
        try stand.git("switch", "-q", "-c", "moorings", in: project)
        _ = try stand.commit("moorings.md", "# Moorings\n", "List the moorings", in: project)
        let opened = try await stand.call(.init(action: .pr, body: "The list."), in: project, ask: "open a pull request for the moorings", phase: .craft)
        XCTAssertEqual(opened.did?.map { "\($0.kind) \($0.state.rawValue)" }, ["push created", "pr created"])
        XCTAssertEqual(opened.pull?.title, "List the moorings", "the head commit's subject when no title is given")
        XCTAssertEqual(opened.pull?.base, "main")
        let number = try XCTUnwrap(opened.pull?.number)
        let updated = try await stand.call(.init(action: .pr, title: "Moorings, listed"), in: project, phase: .craft)
        XCTAssertEqual(updated.did?.map { "\($0.kind) \($0.state.rawValue)" }, ["pr updated"])
        XCTAssertEqual(updated.pull?.number, number)
        XCTAssertEqual(updated.pull?.title, "Moorings, listed")
        let log = try stand.log()
        XCTAssertFalse(log.contains { $0["action"] as? String == "pr-merge" }, "a pull request is never merged")
        XCTAssertFalse(log.contains { $0["unsupported"] as? Bool == true }, "every command the agent ran is one the stand-in answers")
    }

    /// Who can see a repository changes only on the person's own words.
    func testVisibilityIsRefusedWithoutThePersonsWordsAndDoneWithThem() async throws {
        let stand = try stand()
        let project = try stand.clone("https://github.com/tidewater/harbor-notes.git", as: "harbor-notes")
        let refusal = await refused(try await stand.call(.init(action: .visibility, visibility: .private), in: project, ask: "tidy up the harbor notes", phase: .craft))
        XCTAssertEqual(refusal.kind, .call)
        XCTAssertTrue(refusal.description.contains("the person's own word"))
        XCTAssertEqual(try stand.repository("tidewater/harbor-notes")?["visibility"] as? String, "public", "nothing changed")
        XCTAssertFalse(try stand.log().contains { $0["action"] as? String == "visibility" })

        let done = try await stand.call(.init(action: .visibility, visibility: .private), in: project, ask: "make harbor-notes private", phase: .craft)
        XCTAssertEqual(done.did?.map { "\($0.kind) \($0.state.rawValue)" }, ["settings updated"])
        XCTAssertTrue(try XCTUnwrap(done.did?.first?.checked).contains("answered private; it was public"), "it says how it was checked")
        XCTAssertEqual(done.remote?.visibility, .private)
        XCTAssertEqual(try stand.repository("tidewater/harbor-notes")?["visibility"] as? String, "private")

        // A delete needs its word and the repository's name; a look needs neither.
        let kept = await refused(try await stand.call(.init(action: .delete, owner: "mara", name: "sandbox"), in: project, ask: "clean things up", phase: .craft))
        XCTAssertEqual(kept.kind, .call)
        XCTAssertNotNil(try stand.repository("mara/sandbox"))
        let gone = try await stand.call(.init(action: .delete, owner: "mara", name: "sandbox"), in: project, ask: "delete my sandbox repository", phase: .craft)
        XCTAssertEqual(gone.did?.map { "\($0.kind) \($0.name) \($0.state.rawValue)" }, ["repository mara/sandbox deleted"])
        XCTAssertEqual(gone.made.map(\.state), [.removed])
        XCTAssertTrue(gone.expected.isEmpty, "a thing asked to be gone, and gone, is not owed")
        XCTAssertNil(try stand.repository("mara/sandbox"))

        let owners = try await stand.call(.init(action: .owners), in: project, phase: .sourcing)
        XCTAssertEqual(owners.owners?.first?.user, "mara")
        XCTAssertEqual(owners.owners?.first?.orgs, ["tidewater", "quill-press"])
        let secrets = try await stand.call(.init(action: .secrets, owner: "tidewater", name: "tidegauge"), in: project, phase: .sourcing)
        XCTAssertEqual(secrets.secrets, ["DOCS_DEPLOY_KEY", "PYPI_TOKEN"])
    }

    /// The same actions on GitLab, through the `glab` stand-in (written from glab's documentation, as the agent's
    /// GitLab half is): a pipeline that fails and its log, a new project, a merge request, a release.
    func testGitLabThroughItsStandIn() async throws {
        let stand = try stand()
        let project = try stand.clone("https://gitlab.com/tidewater/pier.git", as: "pier")
        let standing = try await stand.call(.init(), in: project, phase: .sourcing)
        XCTAssertEqual(standing.host, .gitlab)
        XCTAssertEqual(standing.remote?.visibility, .private)
        XCTAssertEqual(standing.folder?.inStep, true)
        XCTAssertEqual(standing.checks?.first?.conclusion, "success")

        _ = try stand.commit("pier/book.py", "SLOTS = 0\n", "No slots", in: project)
        _ = try await stand.call(.init(action: .push), in: project, phase: .craft)
        let checked = try await stand.call(.init(), in: project, phase: .test)
        XCTAssertEqual(checked.runs?.first?.conclusion, "failure")
        XCTAssertTrue(try XCTUnwrap(checked.log).contains("AssertionError: no slots"))
        XCTAssertEqual(checked.problems.map(\.kind), ["checks"])

        try stand.git("switch", "-q", "-c", "berths", in: project)
        _ = try stand.commit("berths.md", "# Berths\n", "List the berths", in: project)
        let opened = try await stand.call(.init(action: .pr, title: "Berths", body: "The list."), in: project, phase: .craft)
        XCTAssertEqual(opened.did?.map { "\($0.kind) \($0.state.rawValue)" }, ["push created", "pr created"])
        XCTAssertEqual(opened.pull?.head, "berths")

        let fresh = try stand.project("quay")
        let created = try await stand.call(.init(action: .create, host: .gitlab, owner: "tidewater"), in: fresh, phase: .craft)
        XCTAssertEqual(created.did?.map { "\($0.kind) \($0.name) \($0.state.rawValue)" }, ["repository tidewater/quay created", "push tidewater/quay@main created"])
        XCTAssertEqual(try stand.git("config", "--get", "remote.origin.url", in: fresh), "https://gitlab.com/tidewater/quay.git", "the remote is the agent's to add on GitLab")
        XCTAssertEqual(try stand.repository("tidewater/quay", on: "gitlab")?["visibility"] as? String, "private")

        let released = try await stand.call(.init(action: .release, tag: "v0.1.0", body: "- A quay."), in: fresh, phase: .craft)
        XCTAssertEqual(released.did?.map { "\($0.kind) \($0.name) \($0.state.rawValue)" }, ["tag v0.1.0 created", "release v0.1.0 created"])
        let names = try await stand.call(.init(action: .secrets, owner: "tidewater", name: "pier"), in: project, phase: .sourcing)
        XCTAssertEqual(names.secrets, ["DEPLOY_HOST"])
        XCTAssertFalse(try stand.log().contains { $0["unsupported"] as? Bool == true }, "every command the agent ran is one the stand-in answers")
    }
}
