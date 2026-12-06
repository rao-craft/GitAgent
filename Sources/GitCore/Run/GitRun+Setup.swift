import Foundation

/// The actions on this Mac: `setup` installs the host's CLI and reads it back by its version; `login` signs it in,
/// through a page the person opens (a sign-in the CLI runs detached and waits on) or a token the host holds (given on
/// the CLI's standard input), and reads the login back by the CLI's own status. `status` reads back a sign-in that was
/// left waiting.
///
/// PIN: THE SIGN-IN OUTLIVES THE CALL. `gh auth login --web` waits up to 15 minutes for the person, and a call answers
/// at once: the CLI is started detached in the agent's own folder, its page and code are read from what it prints, and
/// the call answers with them. Its process and code are kept (`Signins`), so a later `login` or `status` says it again
/// while it waits and reads the login back once it ends.
/// PIN: A LOGIN THIS AGENT MADE IS ONE GIT PUSHES WITH. With no terminal the CLI's login leaves git as it was, so after
/// a login read back as made (`created`), on a host whose remotes are written over https, the CLI is made git's
/// credential helper for the host and that is read back from git's own config. A login that was already there is
/// left as it is, and so is git.
/// PIN: A TOKEN IS ASKED FOR BY NAME. With no sign-in page (GitLab), or a token the host refused, the answer names the
/// token (`GH_TOKEN`, `GITLAB_TOKEN`), what it is for and where to make one; the person enters it into the host, never
/// into the conversation.
extension GitRun {
    // MARK: setup

    func setup(_ request: GitRequest) async throws -> GitOutcome {
        let host = await machine(request)
        var outcome = GitOutcome(action: "setup", host: host)
        outcome.want("cli", host.tool)
        let version = Command(host.tool, ["--version"], seconds: limits.call)
        let before = await runner.run(version)
        if before.ok, let line = Self.firstLine(before) {
            outcome.cli = CLIFacts(tool: host.tool, version: line)
            outcome.done("cli", host.tool, .unchanged, checked: "`\(host.tool) --version` answered \(line)")
            outcome.note("`\(host.tool)` is already installed (\(line)): nothing was installed. `login` signs it in when `owners` says it is not.")
            return outcome
        }
        note("installing \(host.tool) with Homebrew")
        let brew = await runner.run(Command("brew", ["install", host.tool], seconds: limits.install))
        switch brew.ending {
        case .missing:
            throw GitError.device("Homebrew (`brew`) is not on the PATH, and `setup` installs `\(host.tool)` with it. Install Homebrew (https://brew.sh), or `\(host.tool)` another way (\(Self.home(host))), then call again.")
        case .timedOut:
            throw GitError.reach("`\(host.install)` did not finish in \(Int(limits.install)) seconds and was ended. Try again, or run `\(host.install)` in a terminal.")
        case .exited:
            break
        }
        guard brew.ok else {
            if HostCLI.outOfReach(brew) { throw GitError.reach("Homebrew is out of reach of the network: \(brew.tail(1)). Try again when it answers.") }
            throw GitError.device("`\(host.install)` failed: \(brew.tail(3)). Fix what it names, or run `\(host.install)` in a terminal, then call again.")
        }
        let after = await runner.run(version)
        guard after.ok, let line = Self.firstLine(after) else {
            throw GitError.device("`\(host.install)` finished, and `\(host.tool) --version` does not answer on the PATH this agent was started with. Put Homebrew's `bin` folder on that PATH (`brew --prefix` says where Homebrew is), then call again.")
        }
        outcome.cli = CLIFacts(tool: host.tool, version: line)
        outcome.done("cli", host.tool, .created, checked: "`\(host.tool) --version` answered \(line)")
        outcome.note("Installed `\(host.tool)` with Homebrew (\(line)). `login` signs it in.")
        return outcome
    }

    // MARK: login

    func login(_ request: GitRequest) async throws -> GitOutcome {
        let host = await machine(request)
        let client = client(host)
        var outcome = GitOutcome(action: "login", host: host)
        outcome.want("login", host.site)
        let pending = signins?.read(host)
        let status = try await client.login()
        if status.signedIn {
            if let pending { end(pending) }
            let user = status.user ?? "an account"
            outcome.signin = SigninFacts(host: host, state: .signedIn, user: status.user)
            outcome.done("login", host.site, pending == nil ? .unchanged : .created, checked: "\(Self.read(client)) answered: signed in as \(user)")
            outcome.note(pending == nil
                ? "`\(host.tool)` is already signed in to \(host.title) as \(user): nothing was started."
                : "`\(host.tool)` is signed in to \(host.title) as \(user): the person finished the sign-in page.")
            if pending != nil { await gitLogin(&outcome, client: client) }
            return outcome
        }
        let secret = host.secret
        if let token = token(secret.name) {
            // A token the host holds wins over a page still waiting: the person chose it.
            if let pending { end(pending) }
            return try await login(&outcome, client: client, token: token)
        }
        if let pending {
            if runner.alive(pending.pid), pending.live() {
                waiting(&outcome, pending)
                return outcome
            }
            signins?.forget(host)
            outcome.note("The sign-in started at \(pending.started) ended without a login: a new one is started.")
        }
        guard let arguments = client.signin else {
            ask(&outcome, host: host, why: "`\(host.tool)` signs in to \(host.title) with a token, and the host holds none.")
            return outcome
        }
        return try await start(&outcome, client: client, arguments: arguments)
    }

    /// Signs the CLI in with the token the host holds, on its standard input, and reads the login back.
    func login(_ outcome: inout GitOutcome, client: any HostClient, token: String) async throws -> GitOutcome {
        let host = client.host
        let secret = host.secret
        note("signing \(host.tool) in to \(host.title) with \(secret.name)")
        let result = try await client.login(token: CommandInput(token))
        guard result.ok else {
            if HostCLI.outOfReach(result) { throw GitError.reach("\(host.title) is out of reach: \(result.tail(1)). Try again when the network answers.") }
            ask(&outcome, host: host, why: "\(host.title) refused the \(secret.name) the host holds (`\(host.tool) \(client.tokenLogin.prefix(2).joined(separator: " "))` said: \(result.tail(1))).")
            return outcome
        }
        let after = try await client.login()
        guard after.signedIn else {
            throw GitError.reach("`\(host.tool) \(client.tokenLogin.prefix(2).joined(separator: " "))` took \(secret.name) and exited clean, and \(Self.read(client)) answered no login (\(after.note ?? "")). It is not said to be done: call `login` again.")
        }
        let user = after.user ?? "an account"
        outcome.signin = SigninFacts(host: host, state: .signedIn, user: after.user)
        outcome.done("login", host.site, .created, checked: "\(Self.read(client)) answered: signed in as \(user)")
        outcome.note("Signed `\(host.tool)` in to \(host.title) as \(user) with the \(secret.name) the host holds, given on the CLI's standard input.")
        await gitLogin(&outcome, client: client)
        return outcome
    }

    /// Starts the CLI's sign-in detached, reads the page and code it prints, and answers with them. `action` is the
    /// call that reads the login back (`login`, or `history`, which reads the pull request once it is there).
    func start(_ outcome: inout GitOutcome, client: any HostClient, arguments: [String], for action: String = "login") async throws -> GitOutcome {
        let host = client.host
        // With no folder from the host the sign-in still runs; its log goes to a folder of its own, and nothing is kept.
        let place = signins ?? Signins(folder: FileManager.default.temporaryDirectory.appendingPathComponent("git-signin-\(UUID().uuidString.prefix(8))", isDirectory: true))
        do {
            try place.prepare()
        } catch {
            throw GitError.device("The folder for the sign-in's log, \(place.folder.path), could not be made: \(error.localizedDescription).")
        }
        let log = place.log(host)
        let shown = ([host.tool] + arguments.prefix(3)).joined(separator: " ")
        note("starting `\(shown)`, which waits for the person")
        let began = Date()
        let pid: Int32
        switch await runner.start(Command(host.tool, arguments, in: place.folder.path, seconds: Signins.lifetime), log: log.path) {
        case .missing: throw client.cli.missing
        case .failed(let why): throw GitError.device("`\(shown)` could not be started: \(why). Run `\(host.login)` in a terminal instead.")
        case .running(let id): pid = id
        }
        var text = ""
        var url: String?
        while true {
            text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            url = SigninLog.url(in: text)
            if url != nil || !runner.alive(pid) { break }
            if Date().timeIntervalSince(began) >= limits.signin {
                runner.stop(pid)
                place.forget(host)
                throw GitError.reach("`\(shown)` printed no page to open in \(Int(limits.signin)) seconds and was ended\(Self.said(text)). Try again, or run `\(host.login)` in a terminal.")
            }
            do {
                try await Task.sleep(nanoseconds: 100_000_000)
            } catch {
                runner.stop(pid)
                place.forget(host)
                throw error
            }
        }
        guard let url, runner.alive(pid) else {
            place.forget(host)
            if HostCLI.outOfReach(CommandResult(out: text)) { throw GitError.reach("\(host.title) is out of reach\(Self.said(text)). Try again when the network answers.") }
            throw GitError.reach("`\(shown)` ended before the person could sign in\(Self.said(text)). Try again, or run `\(host.login)` in a terminal.")
        }
        let record = Signins.Record(host: host, pid: pid, url: url, code: SigninLog.code(in: text), started: ISO8601DateFormatter().string(from: began))
        if signins != nil {
            do {
                try place.keep(record)
            } catch {
                outcome.problem("signin", "The sign-in could not be kept (\(error.localizedDescription)): a later `login` starts another instead of reading this one back.")
            }
        }
        waiting(&outcome, record, for: action)
        return outcome
    }

    /// An answer that a sign-in waits on the person: its page and code, said for the client and the model alike, and
    /// the call that reads it back.
    func waiting(_ outcome: inout GitOutcome, _ record: Signins.Record, for action: String = "login") {
        let host = record.host
        let then = action == "login" ? "Then `login` or `status` reads it back." : "Then the same `\(action)` call reads it."
        outcome.signin = SigninFacts(host: host, state: .waiting, url: record.url, code: record.code, started: record.started)
        outcome.note("Open \(record.url)\(record.code.map { " and enter \($0)" } ?? "") to sign `\(host.tool)` in to \(host.title): it waits for the person for \(Int(Signins.lifetime / 60)) minutes from \(record.started). \(then)")
        outcome.problem("signin", "`\(host.tool)` is not signed in until the person finishes at \(record.url): call `\(action)` again once they have.")
    }

    /// An answer that names the token the CLI signs in with, for the person to enter into the host, and the call that
    /// reads with it once it is there.
    func ask(_ outcome: inout GitOutcome, host: GitHost, why: String, for action: String = "login") {
        let secret = host.secret
        outcome.signin = SigninFacts(host: host, state: .asked, url: secret.url, secret: secret.name)
        outcome.note("\(why) The person enters \(secret.name) into the host when it asks: \(secret.why) One is made at \(secret.url). Then call `\(action)` again. Never ask for it in the conversation.")
        outcome.problem("signin", action == "login"
            ? "`\(host.tool)` is not signed in: it waits on \(secret.name), which the person enters into the host."
            : "`\(action)` waits on \(secret.name), which the person enters into the host.")
    }

    /// Ends a kept sign-in: its process stopped when it is still the one started (within its code's life), its record
    /// and log forgotten.
    func end(_ record: Signins.Record) {
        if runner.alive(record.pid), record.live() { runner.stop(record.pid) }
        signins?.forget(record.host)
    }

    // MARK: git's credential helper

    /// Makes the CLI git's credential helper for its host, so a push over https uses the login just made: read first,
    /// changed only when git names another, and read back from git's own config. What stands in the way is a problem
    /// beside the login, never a refusal: the login itself is done.
    func gitLogin(_ outcome: inout GitOutcome, client: any HostClient) async {
        guard let arguments = client.gitSetup, await gitHelped(client) == false else { return }
        let host = client.host
        let shown = "`\(([host.tool] + arguments.prefix(2)).joined(separator: " "))`"
        let fix = "A push over https may not use this login: run \(shown) in a terminal, then push."
        note("making \(host.tool) git's credential helper for \(host.site)")
        let result: CommandResult
        do {
            result = try await client.cli.ask(arguments)
        } catch {
            outcome.problem("credential", "\(shown) could not run: \((error as? GitError)?.description ?? error.localizedDescription) \(fix)")
            return
        }
        guard result.ok else {
            outcome.problem("credential", "\(shown) failed: \(result.tail(1)). \(fix)")
            return
        }
        guard await gitHelped(client) == true else {
            outcome.problem("credential", "\(shown) exited clean, and `git config --global --get-all \(client.helperKey)` does not name `\(host.tool)`. \(fix)")
            return
        }
        outcome.note("\(shown) made `\(host.tool)` git's credential helper for https://\(host.site), read back by `git config --global --get-all \(client.helperKey)`: a push over https uses this login.")
    }

    /// Whether git pushes to the host over https with the CLI's login: nil when that is not this agent's to set (a CLI
    /// it runs no such command for, or remotes written over ssh), else whether git's helpers for the host name the CLI.
    func gitHelped(_ client: any HostClient) async -> Bool? {
        guard client.gitSetup != nil, (try? await client.scheme()) != .ssh else { return nil }
        let read = await runner.run(Command("git", ["config", "--global", "--get-all", client.helperKey], seconds: limits.call))
        return read.ok && Self.helps(client.host.tool, read.out)
    }

    /// Whether git's credential helpers, as `git config --get-all` lists them, name `tool`'s own
    /// (`!/opt/homebrew/bin/gh auth git-credential`) among those after the last empty one, which clears the ones before.
    static func helps(_ tool: String, _ listed: String) -> Bool {
        var lines = listed.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        if lines.last == "" { lines.removeLast() }
        let live = lines.lastIndex(of: "").map { lines[($0 + 1)...] } ?? lines[...]
        let suffix = " auth git-credential"
        return live.contains { line in
            guard line.hasPrefix("!"), line.hasSuffix(suffix) else { return false }
            let path = line.dropFirst().dropLast(suffix.count).trimmingCharacters(in: CharacterSet(charactersIn: "'\" "))
            return URL(fileURLWithPath: path).lastPathComponent == tool
        }
    }

    // MARK: status

    /// The sign-ins this agent started, read back for `status`: one still waiting is said again with its page and
    /// code; one that ended is read against the CLI's own status, and forgotten once read. For a login it made, the CLI
    /// is made git's credential helper when the call may change something (`changes`); while nothing may change, a
    /// login git cannot push with yet is kept for the `login` that finishes it.
    func readBack(_ outcome: inout GitOutcome, changes: Bool) async throws {
        guard let signins else { return }
        for record in signins.all() {
            let host = record.host
            if runner.alive(record.pid), record.live() {
                waiting(&outcome, record)
                continue
            }
            let client = client(host)
            let status = try await client.login()
            guard status.signedIn else {
                signins.forget(host)
                outcome.signin = SigninFacts(host: host, state: .ended, url: record.url, started: record.started)
                outcome.problem("signin", "The sign-in of `\(host.tool)` started at \(record.started) ended without a login: its code lives \(Int(Signins.lifetime / 60)) minutes. Call `login` to start another.")
                continue
            }
            outcome.signin = SigninFacts(host: host, state: .signedIn, user: status.user, started: record.started)
            outcome.note("`\(host.tool)` is signed in to \(host.title) as \(status.user ?? "an account"): the person finished the sign-in started at \(record.started).")
            if changes {
                await gitLogin(&outcome, client: client)
            } else if await gitHelped(client) == false {
                outcome.problem("credential", "git does not push to \(host.site) over https with this login until `\(host.tool)` is its credential helper, which nothing sets while a turn gathers or plans: put `login` in the plan, and it sets that when the step is carried out.")
                continue
            }
            signins.forget(host)
        }
    }

    // MARK: What they share

    /// The host a call about this Mac's CLI is for: the call's, the folder's remote's, else GitHub.
    func machine(_ request: GitRequest) async -> GitHost {
        if let host = request.host { return host }
        if let local = try? await openIfAny(request), let address = try? await local.address(), let ref = RepoRef(remote: address) {
            return ref.host
        }
        return .github
    }

    /// The CLI's login status as a sentence names it.
    static func read(_ client: any HostClient) -> String { "`\(([client.host.tool] + client.loginStatus).joined(separator: " "))`" }

    /// The first line a command printed; nil when it printed nothing.
    static func firstLine(_ result: CommandResult) -> String? {
        result.said.split(separator: "\n").first.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The last line a sign-in printed, as the end of a sentence; empty when it printed nothing.
    static func said(_ text: String) -> String {
        let last = CommandResult(out: text).tail(1)
        return last.isEmpty ? "" : ": \(last)"
    }

    /// Where a host's CLI can be had without Homebrew.
    static func home(_ host: GitHost) -> String { host == .github ? "https://cli.github.com" : "https://gitlab.com/gitlab-org/cli" }
}
