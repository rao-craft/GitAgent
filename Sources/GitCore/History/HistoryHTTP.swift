import Foundation

/// The one door a `history` read goes through for a REST page or a GraphQL query: `gh api --include` as `gh`'s login or
/// with a held GH_TOKEN in that child's environment, or `curl --include` with no token. It reads the status line,
/// headers and body, and says GitHub's refusals once, as `history` refuses: SAML single sign-on, a rate limit, GitHub's
/// side failing, the network failing, a page that never answered. Every other status is the caller's to read, among
/// those it accepts; one it does not accept is refused with GitHub's words.
///
/// PIN: EACH PAGE IS ONE PROCESS, WITH ITS OWN LIMIT. No `--paginate`: a page that does not answer in `limits.call` is
/// ended and refused, naming the record and the page.
/// PIN: NO TOKEN IN ARGV, AND NONE FOR CURL. `curl` runs with `-q` first (no `.curlrc`), no Authorization header and no
/// `--netrc`; a token reaches only `gh`, as `GH_TOKEN` in its environment.
struct HistoryHTTP: Sendable {
    let runner: any CommandRunning
    let limits: GitLimits
    /// `owner/name#number`, for a sentence.
    let subject: String

    static let accept = "Accept: application/vnd.github+json"
    static let version = "X-GitHub-Api-Version: 2022-11-28"
    /// What GitHub allows an address that reads with no token, and a login, each hour.
    static let anonymousLimit = 60
    static let signedInLimit = 5_000

    /// One REST page. `what` and `page` name it in a refusal.
    func get(_ route: String, as reader: HistoryReader, what: String, page: Int = 1, accept: Set<Int> = []) async throws -> HistoryAnswer {
        let command: Command
        switch reader.reads {
        case .gh, .token:
            command = Command("gh", ["api", "--include", "-H", Self.accept, "-H", Self.version, route], seconds: limits.call, environment: reader.environment)
        case .anonymous:
            command = Command("curl", ["-q", "--silent", "--show-error", "--include", "--max-time", String(Int(limits.call)), "-H", Self.accept, "-H", Self.version,
                                       "https://api.github.com/" + route], seconds: limits.call + 5)
        }
        return try await send(command, as: reader, what: what, page: page, accept: accept)
    }

    /// One GraphQL query through `gh`: `arguments` after `gh api graphql --include`, the query first (`-f query=…`),
    /// then its variables, strings through `-f` (so a name made of digits stays a string) and numbers through `-F`.
    func query(_ arguments: [String], as reader: HistoryReader, what: String, page: Int = 1) async throws -> HistoryAnswer {
        let command = Command("gh", ["api", "graphql", "--include"] + arguments, seconds: limits.call, environment: reader.environment)
        let answer = try await send(command, as: reader, what: what, page: page, accept: [])
        // GraphQL says a rate limit inside a 200.
        if let object = answer.json as? [String: Any], let errors = object["errors"] as? [[String: Any]],
           errors.contains(where: { ($0["type"] as? String) == "RATE_LIMITED" }) {
            throw rateLimited(answer, as: reader, what: what, page: page)
        }
        return answer
    }

    func send(_ command: Command, as reader: HistoryReader, what: String, page: Int, accept: Set<Int>) async throws -> HistoryAnswer {
        let result = await runner.run(command)
        switch result.ending {
        case .missing:
            if command.tool == "gh" { throw HostCLI(host: .github, runner: runner, limits: limits).missing }
            throw GitError.device("`curl` is not on the PATH, and a repository is read with no login through it. Sign `gh` in (call `login`), or install curl, then call again.")
        case .timedOut:
            throw GitError.reach("`\(HostCLI.shown(command))` (\(what), page \(page)) did not answer in \(Int(limits.call)) seconds and was ended: GitHub is out of reach, or the CLI is waiting on something. Try again when it answers.")
        case .exited:
            break
        }
        guard let answer = Self.answer(result, tool: command.tool) else {
            if Self.unreachable(result, tool: command.tool) {
                throw GitError.reach("GitHub is out of reach while reading \(what) (\(result.tail(1))). Try again when the network answers.")
            }
            throw GitError.reach("Reading \(what) gave no answer from GitHub (`\(HostCLI.shown(command))` said: \(result.tail(2))). Try again when it answers.")
        }
        if answer.ok || accept.contains(answer.status) { return answer }
        if Self.saml(answer) { throw saml(answer, as: reader) }
        if Self.rateLimited(answer) { throw rateLimited(answer, as: reader, what: what, page: page) }
        if answer.status >= 500 {
            throw GitError.reach("Reading \(what) failed on GitHub's side (\(answer.status): \(answer.message)). Try again later.")
        }
        throw GitError.reach("GitHub answered \(answer.status) to \(what) of \(subject), read \(reader.said) (\(answer.message)). Fix what it names, then call again.")
    }

    /// What a command printed, as a response: its `--include` head and body; for a `gh` that printed no head, the
    /// status its last words name (`gh: Not Found (HTTP 404)`), or a login it lacks as 401.
    static func answer(_ result: CommandResult, tool: String) -> HistoryAnswer? {
        if let read = HistoryAnswer.read(result.out) { return read }
        guard tool == "gh" else { return nil }
        if let code = PullLink.match(#"\(HTTP (\d{3})\)"#, result.err)?.first, let status = Int(code) {
            return HistoryAnswer(status: status, headers: [:], body: result.out)
        }
        let said = result.said.lowercased()
        if HostCLI.signedOut.contains(where: said.contains) { return HistoryAnswer(status: 401, headers: [:], body: "{\"message\":\"\(result.tail(1))\"}") }
        return nil
    }

    /// Whether a command that printed no response failed at the network: `gh`'s words, or curl's exits for a host it
    /// could not resolve or connect to, a time it ran out of, and a TLS handshake that failed.
    static func unreachable(_ result: CommandResult, tool: String) -> Bool {
        if tool == "curl", [6, 7, 28, 35].contains(result.status) { return true }
        return HostCLI.outOfReach(result)
    }

    /// Whether GitHub refused for SAML single sign-on: a 403 whose body names SAML, or that carries `X-GitHub-SSO`.
    static func saml(_ answer: HistoryAnswer) -> Bool {
        answer.status == 403 && (answer.body.lowercased().contains("saml") || answer.headers["x-github-sso"] != nil)
    }

    /// Whether GitHub refused for a rate limit: a 403 or 429 with no requests left, a `retry-after`, or "rate limit" in
    /// its words.
    static func rateLimited(_ answer: HistoryAnswer) -> Bool {
        guard answer.status == 403 || answer.status == 429 else { return false }
        return answer.headers["x-ratelimit-remaining"] == "0" || answer.headers["retry-after"] != nil || answer.body.lowercased().contains("rate limit")
    }

    func saml(_ answer: HistoryAnswer, as reader: HistoryReader) -> GitError {
        let owner = subject.split(separator: "/").first.map(String.init) ?? subject
        let sso = answer.headers["x-github-sso"].flatMap { header in
            header.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.hasPrefix("url=") }.map { String($0.dropFirst(4)) }
        }
        return .reach("GitHub refused \(subject) to \(reader.whom): \(owner) requires SAML single sign-on, and this login is not authorized for it (\(answer.message)). Authorize it for \(owner) at \(sso ?? "https://github.com/orgs/\(owner)/sso"), then call again.")
    }

    func rateLimited(_ answer: HistoryAnswer, as reader: HistoryReader, what: String, page: Int) -> GitError {
        let limit = answer.headers["x-ratelimit-limit"] ?? String(reader.reads == .anonymous ? Self.anonymousLimit : Self.signedInLimit)
        let remaining = answer.headers["x-ratelimit-remaining"] ?? "0"
        let reset: String
        if let epoch = answer.headers["x-ratelimit-reset"].flatMap(Double.init) {
            reset = Self.iso(epoch)
        } else if let wait = answer.headers["retry-after"].flatMap(Double.init) {
            reset = Self.iso(Date().timeIntervalSince1970 + wait)
        } else {
            reset = "a time GitHub did not say"
        }
        var sentence = "GitHub's rate limit stopped `history` at \(what), page \(page), read \(reader.said): \(remaining) of \(limit) left, resetting at \(reset). Call again after that."
        if reader.reads == .anonymous { sentence += " Signed in (`login`, or a GH_TOKEN the host holds), the limit is 5,000 an hour." }
        return .reach(sentence)
    }

    /// Seconds since 1970 as ISO 8601, in UTC.
    static func iso(_ epoch: Double) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: Date(timeIntervalSince1970: epoch))
    }
}
