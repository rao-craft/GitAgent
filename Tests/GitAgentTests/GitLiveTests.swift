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
/// command that deletes it, which is the person's to run.
final class GitLiveTests: XCTestCase {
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
