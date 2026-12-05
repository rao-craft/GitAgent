import Foundation

/// The folder's own git, asked through the one door every process goes through. It reads where the folder stands and
/// does the few things only git does: a push, a tag, a remote's address.
public struct LocalRepo: Sendable {
    public let directory: String
    let runner: any CommandRunning
    let limits: GitLimits

    /// The folder as a git repository; refused when it is not one, or when git itself is missing.
    static func open(_ directory: String?, runner: any CommandRunning, limits: GitLimits) async throws -> LocalRepo {
        guard let directory, !directory.isEmpty else {
            throw GitError.call("No folder: this needs the project's folder, and the host gave none. Name the repository with `owner` and `name` for a call that only looks.")
        }
        let repo = LocalRepo(directory: directory, runner: runner, limits: limits)
        let inside = try await repo.git("rev-parse", "--is-inside-work-tree")
        guard inside.ok, inside.text == "true" else {
            throw GitError.call("\(directory) is not a git repository. Run `git init` there and commit, then call again.")
        }
        return repo
    }

    /// One git command in the folder. A git that is missing or does not answer is a refusal; anything else is the
    /// caller's to read.
    @discardableResult
    func git(_ arguments: String..., seconds: Double? = nil) async throws -> CommandResult {
        try await git(arguments, seconds: seconds)
    }

    @discardableResult
    func git(_ arguments: [String], seconds: Double? = nil) async throws -> CommandResult {
        let result = await runner.run(Command("git", arguments, in: directory, seconds: seconds ?? limits.call))
        if result.ending == .missing {
            throw GitError.device("git is not on the PATH. Install the command line tools (`xcode-select --install`) and call again.")
        }
        return result
    }

    /// The branch the folder is on; nil when no branch is checked out.
    func branch() async throws -> String? {
        let result = try await git("symbolic-ref", "--short", "-q", "HEAD")
        return result.ok && !result.text.isEmpty ? result.text : nil
    }

    /// The head commit; nil before the first commit.
    func head() async throws -> String? {
        let result = try await git("rev-parse", "-q", "--verify", "HEAD")
        return result.ok && !result.text.isEmpty ? result.text : nil
    }

    func subject() async throws -> String? {
        let result = try await git("log", "-1", "--format=%s")
        return result.ok && !result.text.isEmpty ? result.text : nil
    }

    /// A remote's address as the folder's config writes it (a rewrite in git's own config is not applied, so the
    /// address still names its host).
    func address(of remote: String = "origin") async throws -> String? {
        let result = try await git("config", "--get", "remote.\(remote).url")
        return result.ok && !result.text.isEmpty ? result.text : nil
    }

    /// How many files are changed and not committed.
    func uncommitted() async throws -> Int {
        let result = try await git("status", "--porcelain")
        return result.ok ? result.out.split(separator: "\n").filter { !$0.isEmpty }.count : 0
    }

    /// What a ref names on a remote, asked of the remote itself: the commit, or nil when it does not have the ref.
    /// A remote that cannot be read is a refusal that names why.
    func remoteRef(_ ref: String, on remote: String = "origin", host: GitHost?) async throws -> String? {
        // A tag is asked for with its peeled name beside it: an exact name does not match `name^{}` on its own.
        let result = try await git(["ls-remote", remote, ref] + (ref.hasPrefix("refs/tags/") ? [ref + "^{}"] : []), seconds: limits.call)
        guard result.ok else {
            throw PushFailure.read(result, host: host, remote: (try? await address(of: remote)) ?? remote, doing: "Reading `\(remote)`")
        }
        // A tag object answers twice: itself, then the commit it names (`^{}`); a branch answers once.
        var found: String?
        for line in result.out.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            guard parts.count == 2 else { continue }
            if parts[1] == ref + "^{}" { return String(parts[0]) }
            if parts[1] == ref { found = String(parts[0]) }
        }
        return found
    }

    /// Every ref under a prefix on a remote: name to commit, a tag object read through to the commit it names, and
    /// the tag object's own name beside it (what a moving tag's lease is held to).
    func remoteRefs(_ prefix: String, on remote: String = "origin", host: GitHost?) async throws -> [String: (commit: String, object: String)] {
        let result = try await git(["ls-remote", remote, prefix + "*"], seconds: limits.call)
        guard result.ok else {
            throw PushFailure.read(result, host: host, remote: (try? await address(of: remote)) ?? remote, doing: "Reading `\(remote)`")
        }
        var found: [String: (commit: String, object: String)] = [:]
        for line in result.out.split(separator: "\n") {
            let parts = line.split(separator: "\t").map(String.init)
            guard parts.count == 2, parts[1].hasPrefix(prefix) else { continue }
            if parts[1].hasSuffix("^{}") {
                let name = String(parts[1].dropFirst(prefix.count).dropLast(3))
                found[name] = (parts[0], found[name]?.object ?? parts[0])
            } else {
                let name = String(parts[1].dropFirst(prefix.count))
                found[name] = (found[name]?.commit ?? parts[0], parts[0])
            }
        }
        return found
    }

    /// Whether the folder has a commit.
    func has(_ commit: String) async throws -> Bool {
        try await git("cat-file", "-e", commit + "^{commit}").ok
    }

    /// (ahead, behind) of the head against a commit the folder has.
    func aheadBehind(of commit: String) async throws -> (ahead: Int, behind: Int)? {
        let result = try await git("rev-list", "--left-right", "--count", commit + "...HEAD")
        let parts = result.text.split { $0 == "\t" || $0 == " " }.compactMap { Int($0) }
        return result.ok && parts.count == 2 ? (parts[1], parts[0]) : nil
    }

    /// The folder's tags: name, the commit each names, whether it is annotated.
    func tags() async throws -> [TagFacts] {
        let result = try await git("for-each-ref", "refs/tags", "--format=%(refname:short)%09%(objecttype)%09%(objectname)%09%(*objectname)")
        guard result.ok else { return [] }
        return result.out.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3 else { return nil }
            let annotated = parts[1] == "tag"
            return TagFacts(name: parts[0], commit: annotated && parts.count > 3 && !parts[3].isEmpty ? parts[3] : parts[2], annotated: annotated)
        }
    }

    /// Every branch of the folder: name to its head commit.
    func heads() async throws -> [String: String] {
        let result = try await git("for-each-ref", "refs/heads", "--format=%(refname:short)%09%(objectname)")
        var found: [String: String] = [:]
        for line in result.out.split(separator: "\n") {
            let parts = line.split(separator: "\t").map(String.init)
            if parts.count == 2 { found[parts[0]] = parts[1] }
        }
        return found
    }

    /// The branch's upstream, when it has one.
    func upstream(of branch: String) async throws -> String? {
        let result = try await git("config", "--get", "branch.\(branch).remote")
        return result.ok && !result.text.isEmpty ? result.text : nil
    }
}
