import Foundation
import GitCore
import GraniteAgents
import XCTest
@testable import GitAgent

/// One run against GitHub itself, with the `gh` that is signed in on this Mac. Gated (`GIT_LIVE=1`), and never run
/// by the suite: it makes a real repository.
///
/// What it does, all of it: makes a PRIVATE repository named `craft-parity-<stamp>` under the person `gh` is signed
/// in as, pushes one commit to it, and reads both back. It deletes nothing: it prints the repository's name and the
/// command that deletes it, which is the person's to run. With `GIT_LIVE_PULL` naming a public merged pull request's
/// link, `history` reads it twice into temporary folders, with no login and as `gh`, and changes nothing anywhere.
final class GitLiveTests: XCTestCase {
    func testAPublicMergedPullRequestsHistoryIsReadWithNoLoginAndAsGh() async throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["GIT_LIVE"] == "1", "set GIT_LIVE=1 to read a pull request on GitHub")
        let link = try XCTUnwrap(environment["GIT_LIVE_PULL"].flatMap { $0.isEmpty ? nil : $0 },
                                 "set GIT_LIVE_PULL to a public merged pull request's link")
        let into = FileManager.default.temporaryDirectory.appendingPathComponent("git-live-history-\(Self.stamp())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: into) }
        // No login: a PATH without gh, and no token.
        var bare = environment
        bare["PATH"] = "/usr/bin:/bin"
        let anonymous = try await GitRun(runner: ProcessRunner(environment: bare), limits: GitLimits(call: 60, fetch: 600))
            .run(GitRequest(action: .history, url: link, into: into.appendingPathComponent("anonymous").path))
        let read = try XCTUnwrap(anonymous.history)
        XCTAssertEqual(read.access.as, .anonymous)
        XCTAssertEqual(read.pull?.state, .merged)
        XCTAssertNotEqual(read.pull?.merged?.kind, nil)
        XCTAssertEqual(read.unread?.map(\.record), [.header, .timeline, .threads, .edits])
        print("GIT_LIVE history with no login: \(anonymous.notes)")
        // As gh's own login.
        let signedIn = try await GitRun(runner: ProcessRunner(), limits: GitLimits(call: 60, fetch: 600))
            .run(GitRequest(action: .history, url: link, into: into.appendingPathComponent("gh").path))
        XCTAssertEqual(signedIn.history?.access.as, .gh)
        XCTAssertEqual(signedIn.history?.unread?.filter { $0.why == .anonymous }, [])
        XCTAssertEqual(signedIn.history?.pull?.merged?.kind, read.pull?.merged?.kind, "read from the same commits")
        print("GIT_LIVE history as gh: \(signedIn.notes)")
    }

    func testAPrivateRepositoryIsCreatedPushedAndReadBack() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GIT_LIVE"] == "1", "set GIT_LIVE=1 to create a private repository on GitHub")
        let runner = ProcessRunner()
        let git = GitRun(runner: runner, routes: nil, limits: GitLimits(call: 60, push: 120, watch: 60, poll: 3, appear: 5))

        // Who is signed in: the repository goes under the person, never an organization.
        let owners = try await git.run(GitRequest(action: .owners, host: .github))
        let user = try XCTUnwrap(owners.owners?.first?.user, "`gh` is signed in")

        let stamp = Self.stamp()
        let name = "craft-parity-\(stamp)"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "# \(name)\n\nA repository a test made. It can be deleted.\n".write(to: folder.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        for arguments in [["init", "-q", "-b", "main"], ["add", "README.md"],
                          ["-c", "user.name=Craft parity", "-c", "user.email=parity@example.invalid", "commit", "-q", "-m", "One commit"]] {
            let result = await runner.run(Command("git", arguments, in: folder.path, seconds: 30))
            XCTAssertTrue(result.ok, "git \(arguments.joined(separator: " ")): \(result.said)")
        }

        let created = try await GitAgent.perform(GitAgent.Input(action: .create, owner: user, description: "Made by a test; safe to delete"),
                                                 ask: "create a private repository for this and push it", phase: .craft, directory: folder.path, git: git)
        print("GIT_LIVE created the PRIVATE repository \(user)/\(name). Delete it with: gh repo delete \(user)/\(name) --yes")
        XCTAssertEqual(created.repository, "\(user)/\(name)")
        XCTAssertEqual(created.remote?.visibility, .private, "private: nothing asked for anything else")
        XCTAssertEqual(created.did?.map(\.kind), ["repository", "push"])
        XCTAssertEqual(created.did?.map(\.state), [.created, .created])
        XCTAssertTrue(created.problems.isEmpty, "\(created.problems)")

        // Read back by a call of its own, as a turn's check would.
        let checked = try await GitAgent.perform(GitAgent.Input(), ask: nil, phase: .test, directory: folder.path, git: git)
        XCTAssertEqual(checked.action, "verify")
        XCTAssertEqual(checked.folder?.inStep, true, "the remote's head is the local head")
        XCTAssertEqual(checked.remote?.visibility, .private)

        // A second create is refused: the repository is there.
        do {
            _ = try await GitAgent.perform(GitAgent.Input(action: .create), ask: nil, phase: .craft, directory: folder.path, git: git)
            XCTFail("created a repository that was already there")
        } catch let error as GitError {
            XCTAssertEqual(error.kind, .call)
        }
        print("GIT_LIVE left \(user)/\(name) on GitHub, private. Delete it with: gh repo delete \(user)/\(name) --yes")
    }

    static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
