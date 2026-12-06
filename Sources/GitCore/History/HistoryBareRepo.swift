import Foundation

/// The bare repository `history` fetches a pull request's commits into (`<into>/<owner>/<name>.git`), one per GitHub
/// repository and kept across calls, and its fetches: `refs/pull/N/head` and the base branch by name, then every other
/// commit the record names by its sha, each kept reachable under `refs/history/N/`.
///
/// PIN: `refs/pull/N/head`, NEVER `refs/pull/N/merge` (2026-12-06). GitHub keeps the head ref for open, closed and
/// merged pull requests alike, in the base repository, whatever became of the head branch or its fork; the merge ref is
/// GitHub's trial merge, there only while the pull request is open and mergeable. No command names it.
/// PIN: NO CREDENTIAL IN THE STORE. No remote is configured: each fetch names `https://github.com/O/R.git` itself, with
/// no user or token in it. git runs under an isolated config (`GIT_CONFIG_GLOBAL=/dev/null`, `GIT_CONFIG_NOSYSTEM=1`,
/// `GIT_TERMINAL_PROMPT=0`), so neither the person's rewrites nor the system's keychain helper apply and nothing asks;
/// it authenticates through `gh` as its credential helper on the fetch's own command line, with `GH_TOKEN` in that
/// child's environment when the read is with a held token, and with no helper at all when it is anonymous.
struct HistoryBareRepo: Sendable {
    let runner: any CommandRunning
    let limits: GitLimits
    /// The store's path.
    let path: String
    let ref: RepoRef
    let number: Int

    static let isolated: [String: String] = ["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0"]

    /// What git says when GitHub's git does not serve what was asked for.
    static let notServedWords = ["not our ref", "couldn't find remote ref", "unadvertised object", "no such remote ref"]

    var remote: String { "https://github.com/\(ref.full).git" }
    var head: String { "refs/history/\(number)/head" }
    var base: String { "refs/history/\(number)/base" }
    var seen: String { "refs/history/\(number)/seen/" }
    func seen(_ sha: String) -> String { seen + sha }

    /// One git command on the store, under the isolated config.
    @discardableResult
    func git(_ arguments: [String], input: CommandInput? = nil, environment: [String: String] = [:], seconds: Double? = nil) async throws -> CommandResult {
        let command = Command("git", ["-C", path] + arguments, seconds: seconds ?? limits.call, input: input,
                              environment: CommandEnvironment(Self.isolated.merging(environment) { _, given in given }))
        let result = await runner.run(command)
        switch result.ending {
        case .missing: throw GitError.device("git is not on the PATH. Install the command line tools (`xcode-select --install`) and call again.")
        case .timedOut: throw GitError.reach("`git \(arguments.prefix(3).joined(separator: " "))` on the store did not answer in \(Int(command.seconds)) seconds and was ended. Try again.")
        case .exited: return result
        }
    }

    /// Makes the store when it is not there: a bare repository with no automatic gc, and nothing else configured.
    func prepare() async throws {
        guard !FileManager.default.fileExists(atPath: path) else { return }
        do {
            try FileManager.default.createDirectory(atPath: URL(fileURLWithPath: path).deletingLastPathComponent().path, withIntermediateDirectories: true)
        } catch {
            throw GitError.device("The folder for the store, \(URL(fileURLWithPath: path).deletingLastPathComponent().path), could not be made: \(error.localizedDescription).")
        }
        let made = await runner.run(Command("git", ["init", "--bare", "--quiet", path], seconds: limits.call, environment: CommandEnvironment(Self.isolated)))
        if made.ending == .missing { throw GitError.device("git is not on the PATH. Install the command line tools (`xcode-select --install`) and call again.") }
        guard made.ok else { throw GitError.device("The store \(path) could not be made: \(made.tail(2)).") }
        let config = try await git(["config", "gc.auto", "0"])
        guard config.ok else { throw GitError.device("The store \(path) could not be configured: \(config.tail(2)).") }
    }

    /// Fetches `refspecs` from GitHub, as `reader` reads: `gh` (at `gh`) as git's credential helper for github.com,
    /// with the reader's `GH_TOKEN` in this child's environment alone; none for an anonymous read.
    func fetch(_ refspecs: [String], as reader: HistoryReader, gh: String?) async throws -> CommandResult {
        var arguments = ["-c", "credential.helper="]
        if reader.reads != .anonymous, let gh { arguments += ["-c", "credential.https://github.com.helper=!\(Self.quoted(gh)) auth git-credential"] }
        arguments += ["fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--no-recurse-submodules", remote] + refspecs
        let result = await runner.run(Command("git", ["-C", path] + arguments, seconds: limits.fetch,
                                              environment: CommandEnvironment(Self.isolated.merging(reader.environment?.values ?? [:]) { _, given in given })))
        switch result.ending {
        case .missing: throw GitError.device("git is not on the PATH. Install the command line tools (`xcode-select --install`) and call again.")
        case .timedOut: throw GitError.reach("`git fetch` of \(Self.what(refspecs)) from \(remote) did not answer in \(Int(limits.fetch)) seconds and was ended. Try again when the network answers.")
        case .exited: return result
        }
    }

    /// Whether the store has `sha` as a commit.
    func has(_ sha: String) async throws -> Bool { try await git(["cat-file", "-e", sha + "^{commit}"]).ok }

    /// The commit a ref of the store names; nil when it names none.
    func resolve(_ name: String) async throws -> String? {
        let result = try await git(["rev-parse", "--verify", "-q", name + "^{commit}"])
        return result.ok && !result.text.isEmpty ? result.text : nil
    }

    /// Keeps a commit the store has reachable under this pull request's `seen/`.
    func keep(_ sha: String) async throws {
        let result = try await git(["update-ref", seen(sha), sha])
        guard result.ok else { throw GitError.device("The store \(path) could not keep \(sha): \(result.tail(1)).") }
    }

    /// Forgets a ref of the store (a base branch an earlier read fetched, now gone).
    func forget(_ name: String) async throws { try await git(["update-ref", "-d", name]) }

    /// Whether git's words say GitHub does not serve what was asked.
    static func notServed(_ result: CommandResult) -> Bool {
        let said = result.said.lowercased()
        return notServedWords.contains(where: said.contains)
    }

    /// What a fetch was of, as a refusal names it.
    static func what(_ refspecs: [String]) -> String {
        refspecs.map { $0.split(separator: ":").first.map { String($0.drop { $0 == "+" }) } ?? $0 }.joined(separator: " and ")
    }

    /// A path as a shell reads it in git's `!` helper: as it is, or in single quotes when it holds anything else.
    static func quoted(_ path: String) -> String {
        let plain = path.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "/._-+".unicodeScalars.contains($0) }
        return plain ? path : "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Whether `text` is a commit id git may be handed as one: 40 hex digits, or 64.
    static func isSha(_ text: String) -> Bool {
        (text.count == 40 || text.count == 64) && text.unicodeScalars.allSatisfy { "0123456789abcdef".unicodeScalars.contains($0) }
    }
}
