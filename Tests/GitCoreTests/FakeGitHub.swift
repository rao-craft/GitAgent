import Foundation
@testable import GitCore

/// GitHub as `history` reaches it, for tests, with no network: `gh` and `curl` answered route by route as GitHub's REST
/// and GraphQL APIs answer (`--include` heads, `gh`'s exit and last words on an HTTP error, curl's exit 0 for any
/// status), and `git` run for real against a fixture origin (`HistoryOrigin`) that `https://github.com/harbor/tidebook.git`
/// is rewritten to. Every command is kept, its environment by names alone, in the order it was asked.
///
/// A reply is keyed by the route (`repos/harbor/tidebook/pulls/7`, a page's query and all), or for GraphQL by the
/// query's name and its cursor (`graphql GitHistoryTimeline after=c1`, `graphql GitHistoryEditsMore id=IC_202`); a key
/// that begins with a reader (`gh `, `token `, `anonymous `) answers that reader alone and wins over one that does not.
/// A key with several replies gives them in order and repeats the last. A route with none answers 404, as GitHub does
/// for what is not there, and is kept in `unanswered`.
final class FakeGitHub: CommandRunning, @unchecked Sendable {
    enum Who: String { case gh, token, anonymous }

    /// One answer: an HTTP response, or what the process did instead (`ending`, `status`, `err`), or a process that
    /// never answers and is ended at its command's own limit.
    struct Reply {
        var status: Int
        var headers: [String: String]
        var body: String
        var process: CommandResult?
        var hangs = false

        init(_ status: Int, _ body: Any, headers: [String: String] = [:]) {
            self.status = status
            self.headers = headers
            if let text = body as? String {
                self.body = text
            } else {
                self.body = String(decoding: (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self)
            }
        }

        /// A process that printed no response.
        static func process(_ result: CommandResult) -> Reply {
            var reply = Reply(0, "")
            reply.process = result
            return reply
        }

        static func ok(_ body: Any, headers: [String: String] = [:]) -> Reply { Reply(200, body, headers: headers) }

        /// A page that never answers.
        static var hang: Reply {
            var reply = Reply(0, "")
            reply.hangs = true
            return reply
        }

        static let notFound = Reply(404, ["message": "Not Found", "documentation_url": "https://docs.github.com/rest", "status": "404"])

        /// GitHub's answer for a commit it no longer has.
        static let unprocessable = Reply(422, ["message": "No commit found for SHA: 1111111111111111111111111111111111111111", "status": "422"])
    }

    /// What GitHub's REST API says of the rate with every response.
    static func rate(limit: Int = 5_000, remaining: Int = 4_990, reset: Int = 1_772_362_800) -> [String: String] {
        ["X-Ratelimit-Limit": String(limit), "X-Ratelimit-Remaining": String(remaining), "X-Ratelimit-Reset": String(reset),
         "X-Ratelimit-Resource": "core"]
    }

    private let lock = NSLock()
    private var replies: [String: [Reply]] = [:]
    private var asked: [Command] = []
    private var missed: [String] = []
    private var given: Set<String> = []

    /// Who `gh auth status` says is signed in; nil for signed out.
    var login: String? = "dev-one"
    /// Where `gh` is; nil for a Mac without it.
    var gh: String? = "/fake/bin/gh"
    /// Whether `curl` is there.
    var curl = true
    /// Who a held GH_TOKEN reads as (`gh api user`).
    var tokenUser: String? = "dev-two"
    /// Whether a `git fetch` never answers, and is ended at its own limit.
    var fetchHangs = false
    /// The sign-ins `gh auth login --web` starts.
    let starts = RecordedRunner()
    let git: ProcessRunner

    init(origin: URL) { git = ProcessRunner(environment: HistoryOrigin.environment(origin: origin)) }

    /// Adds a reply for a key, after any it already has.
    @discardableResult
    func on(_ key: String, _ reply: Reply) -> FakeGitHub {
        lock.lock()
        replies[key, default: []].append(reply)
        lock.unlock()
        return self
    }

    /// Replaces every reply a key has with one.
    @discardableResult
    func now(_ key: String, _ reply: Reply) -> FakeGitHub {
        lock.lock()
        replies[key] = [reply]
        lock.unlock()
        return self
    }

    /// Every command asked, in order, each environment by names alone.
    var calls: [Command] {
        lock.lock()
        defer { lock.unlock() }
        return asked
    }

    var lines: [String] { calls.map(\.line) }

    /// The routes asked that had no reply.
    var unanswered: [String] {
        lock.lock()
        defer { lock.unlock() }
        return missed
    }

    /// The GH_TOKEN values children were given (made-up, in a test): a read with a held token reaches gh this way.
    var tokens: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return given
    }

    func locate(_ tool: String) -> String? {
        switch tool {
        case "gh": return gh
        case "curl": return curl ? "/usr/bin/curl" : nil
        default: return "/usr/bin/" + tool
        }
    }

    func start(_ command: Command, log: String) async -> Detached {
        keep(command)
        if command.tool == "gh", gh == nil { return .missing }
        return await starts.start(command, log: log)
    }

    func alive(_ pid: Int32) -> Bool { starts.alive(pid) }
    func stop(_ pid: Int32) { starts.stop(pid) }

    func run(_ command: Command) async -> CommandResult {
        keep(command)
        switch command.tool {
        case "git":
            if fetchHangs, command.arguments.contains("fetch") { return await Self.hang(command) }
            return await git.run(command)
        case "gh":
            guard gh != nil else { return CommandResult(status: 127, ending: .missing) }
            switch ghAnswer(command) {
            case .done(let result): return result
            case .reply(let reply): return reply.hangs ? await Self.hang(command) : answer(reply, tool: "gh")
            }
        case "curl":
            guard curl else { return CommandResult(status: 127, ending: .missing) }
            let route = String((command.arguments.last ?? "").dropFirst("https://api.github.com/".count))
            let reply = reply(for: route, who: .anonymous)
            return reply.hangs ? await Self.hang(command) : answer(reply, tool: "curl")
        default:
            return CommandResult(status: 127, err: "no such tool in the fake: \(command.tool)")
        }
    }

    private func keep(_ command: Command) {
        lock.lock()
        asked.append(RecordedRunner.kept(command))
        if let token = command.environment?.values["GH_TOKEN"] { given.insert(token) }
        lock.unlock()
    }

    /// A command that runs until its own limit ends it: a real `sleep`, through the real runner.
    static func hang(_ command: Command) async -> CommandResult {
        await ProcessRunner(environment: ["PATH": "/bin:/usr/bin"]).run(Command("sleep", ["30"], seconds: command.seconds))
    }

    private enum GhAnswer {
        case done(CommandResult)
        case reply(Reply)
    }

    private func ghAnswer(_ command: Command) -> GhAnswer {
        let arguments = command.arguments
        let token = command.environment?.values["GH_TOKEN"] != nil
        if arguments.starts(with: ["auth", "status"]) {
            if let login { return .done(CommandResult(status: 0, out: Said.authStatus(login))) }
            return .done(CommandResult(status: 1, err: Said.authSignedOut))
        }
        if !token, login == nil { return .done(CommandResult(status: 4, err: Said.signedOut)) }
        if arguments.starts(with: ["api", "user", "--jq"]) {
            let user = token ? tokenUser : login
            return .done(user.map { CommandResult(status: 0, out: $0 + "\n") } ?? CommandResult(status: 1, err: "gh: Bad credentials (HTTP 401)\n"))
        }
        let who: Who = token ? .token : .gh
        if arguments.starts(with: ["api", "graphql"]) {
            var key = "graphql"
            var index = 0
            while index < arguments.count {
                let argument = arguments[index]
                if (argument == "-f" || argument == "-F"), index + 1 < arguments.count {
                    let value = arguments[index + 1]
                    if value.hasPrefix("query=") { key += " " + HistoryQueries.name(of: String(value.dropFirst(6))) }
                    if value.hasPrefix("id=") { key += " " + value }
                    if value.hasPrefix("after=") { key += " " + value }
                    index += 2
                    continue
                }
                index += 1
            }
            return .reply(reply(for: key, who: who))
        }
        return .reply(reply(for: arguments.last ?? "", who: who))
    }

    private func reply(for key: String, who: Who) -> Reply {
        lock.lock()
        defer { lock.unlock() }
        for name in ["\(who.rawValue) \(key)", key] {
            guard var list = replies[name], !list.isEmpty else { continue }
            let first = list.count > 1 ? list.removeFirst() : list[0]
            replies[name] = list
            return first
        }
        missed.append(key)
        return .notFound
    }

    /// A reply as the tool prints it.
    private func answer(_ reply: Reply, tool: String) -> CommandResult {
        if let process = reply.process { return process }
        let reason = Self.reasons[reply.status] ?? "Status"
        var head = "HTTP/2.0 \(reply.status) \(reason)\r\n"
        head += "Content-Type: application/json; charset=utf-8\r\n"
        for (name, value) in reply.headers.sorted(by: { $0.key < $1.key }) { head += "\(name): \(value)\r\n" }
        let printed = head + "\r\n" + reply.body
        if tool == "curl" { return CommandResult(status: 0, out: printed) }
        let ok = (200..<300).contains(reply.status)
        return CommandResult(status: ok ? 0 : 1, out: printed, err: ok ? "" : "gh: \(reason) (HTTP \(reply.status))\n")
    }

    static let reasons = [200: "OK", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 422: "Unprocessable Entity",
                          429: "Too Many Requests", 500: "Internal Server Error", 502: "Bad Gateway"]
}
