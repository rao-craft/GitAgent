import Foundation

/// A host's CLI, called through the one door: `gh` for GitHub, `glab` for GitLab. What stands between a call and any
/// answer is read here, once, as a refusal that names its fix: the CLI that is not installed, the call that did not
/// answer in time, the login that is not there, the host that is out of reach.
struct HostCLI: Sendable {
    let host: GitHost
    let runner: any CommandRunning
    let limits: GitLimits

    /// Runs the CLI. A result that comes back is one the host gave: its exit may still say no, and the caller reads it.
    func call(_ arguments: [String], in directory: String? = nil, seconds: Double? = nil) async throws -> CommandResult {
        let result = try await ask(arguments, in: directory, seconds: seconds)
        if result.status != 0 {
            let said = result.said.lowercased()
            if Self.signedOut.contains(where: said.contains) {
                throw GitError.reach("`\(host.tool)` has no login \(host.title) takes. Call `login` to sign it in (\(host.loginWay)), or run `\(host.login)` in a terminal; then call again.")
            }
            if Self.unreachable.contains(where: said.contains) {
                throw GitError.reach("\(host.title) is out of reach: \(result.tail(1)). Try again when the network answers.")
            }
        }
        return result
    }

    /// Runs the CLI and answers whatever it said, a login it lacks included: for the commands that read or make the
    /// login itself. Only a CLI that is not there, or that did not answer in time, is a refusal. `input` is what the
    /// command reads on its standard input (a token), never an argument.
    func ask(_ arguments: [String], in directory: String? = nil, seconds: Double? = nil, input: CommandInput? = nil) async throws -> CommandResult {
        let command = Command(host.tool, arguments, in: directory, seconds: seconds ?? limits.call, input: input)
        let result = await runner.run(command)
        switch result.ending {
        case .missing:
            throw missing
        case .timedOut:
            throw GitError.reach("`\(Self.shown(command))` did not answer in \(Int(command.seconds)) seconds and was ended: \(host.title) is out of reach, or the CLI is waiting on something. Try again when it answers.")
        case .exited:
            return result
        }
    }

    /// The refusal for a CLI that is not on the PATH: what installs it, and what signs it in.
    var missing: GitError {
        .device("`\(host.tool)` is not on the PATH, and \(host.title) is reached only through it. Call `setup` to install it, or run `\(host.install)` in a terminal; then sign it in (call `login`, or run `\(host.login)`), and call again.")
    }

    /// Whether what a CLI said is the network failing, not the host answering.
    static func outOfReach(_ result: CommandResult) -> Bool {
        let said = result.said.lowercased()
        return unreachable.contains(where: said.contains)
    }

    /// A command for a sentence: its first words, never a body or a note it carried.
    static func shown(_ command: Command) -> String { ([command.tool] + command.arguments.prefix(3)).joined(separator: " ") }

    static let signedOut = ["auth login", "not logged in", "bad credentials", "http 401", "401 unauthorized", "authentication required"]
    static let unreachable = ["error connecting to", "could not resolve host", "no such host", "dial tcp", "connection refused",
                              "network is unreachable", "i/o timeout", "tls handshake timeout", "context deadline exceeded"]

    /// An exit the caller did not expect, as a refusal: the host's own words, and whose it is to fix.
    func failure(_ result: CommandResult, doing: String) -> GitError {
        let said = result.said.lowercased()
        let words = result.tail(3)
        if said.contains("http 5") || said.contains(" 500 ") || said.contains(" 502 ") || said.contains(" 503 ") {
            return .reach("\(doing) failed on \(host.title)'s side: \(words). Try again later.")
        }
        if said.contains("http 403") || said.contains("403 forbidden") || said.contains("resource not accessible") || said.contains("must have admin rights") {
            return .reach("\(doing) was refused: this \(host.title) login is not allowed to (\(words)). Someone with the right on the repository has to do it, or grant it.")
        }
        return .call("\(doing) failed, and `\(host.tool)` said: \(words). Fix what it names and call again.")
    }

    /// Whether an exit says the thing asked for is not there.
    static func notFound(_ result: CommandResult) -> Bool {
        let said = result.said.lowercased()
        return ["could not resolve to a repository", "http 404", "404 not found", "404 project not found", "not found", "404 {message"].contains(where: said.contains)
    }
}
