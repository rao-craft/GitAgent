//  WHAT: One call, from what was asked to what is answered. It reads the moment the call was made in: with no action
//        it does what that moment needs (where the folder stands while a turn gathers and while it works, the route
//        a plan needs while one is written, what was pushed read back while the work is checked: `GitMoment.bare`),
//        and an action that changes something is refused while nothing may change. Each is handed only the fields it
//        reads (`GitAction.reads`, `GitDefault.reads`).
//  IN:   GitRequest: the action and its fields, the folder, the person's own words, the moment.
//  OUT:  GitOutcome: the facts read, what was done with how each was read back, what was asked, what was done only
//        in part. A call that cannot be answered throws a GitError that names its fix.
//  PIN:  DONE MEANS READ BACK. Nothing is said to be done on a CLI's exit: a push is compared with `git ls-remote`, a
//        repository, a release, a pull request and a setting are read again from the host, and `checked` says which
//        read showed it. A change whose read-back disagrees is refused, never reported.
//  PIN:  ONLY ON THE PERSON'S OWN WORDS. Changing who can see a repository, renaming it, deleting it and a forced
//        push are held to what the person asked (`PersonWords`), which the host hands over and no model writes.
//  PIN:  A TOKEN IS THE HOST'S, HANDED TO ONE COMMAND. `token` reads one the host holds for the agent, by name, and
//        `login` gives it to the CLI's own token login on its standard input; `history` reads with it in the
//        environment of the one `gh` or `git` child that reads (`GH_TOKEN`). No request, outcome, note or file holds it.

import Foundation

public struct GitRun: Sendable {
    public var runner: any CommandRunning
    /// The routes kept between calls; nil when the host offers no folder, and then none is kept.
    public var routes: Routes?
    /// The sign-ins started and not yet read back; nil when the host offers no folder, and then none is kept.
    public var signins: Signins?
    public var limits: GitLimits
    /// A line of progress for the host to show.
    public var note: @Sendable (String) -> Void
    /// A token the host holds for the agent, by name (`GH_TOKEN`); nil when it holds none.
    public var token: @Sendable (String) -> String?
    /// The folder the host gives the agent for what it keeps; nil when it gives none. `history` with no `into` writes
    /// under it (`history/`).
    public var support: String?

    public init(runner: any CommandRunning, routes: Routes? = nil, signins: Signins? = nil, limits: GitLimits = .standard,
                note: @escaping @Sendable (String) -> Void = { _ in }, token: @escaping @Sendable (String) -> String? = { _ in nil },
                support: String? = nil) {
        self.runner = runner; self.routes = routes; self.signins = signins; self.limits = limits; self.note = note; self.token = token
        self.support = support
    }

    public func run(_ request: GitRequest) async throws -> GitOutcome {
        guard let action = request.action else {
            // No action: what the moment needs (with no moment, where the folder stands), with the fields it reads.
            let bare = request.moment?.bare ?? .status
            let request = request.reading(bare.reads)
            switch bare {
            case .status: return try await status(request)
            case .route: return try await route(request)
            case .verify: return try await verify(request)
            }
        }
        if action.acts, let moment = request.moment, !moment.changes {
            throw GitError.call("`\(action.rawValue)` changes something, and nothing changes while a turn is \(moment.rawValue). Put it in the plan as a step (\(Self.step(action))), and call it when that step is carried out.")
        }
        // Only the fields the action reads reach it: what it declares it reads is what it is handed.
        let request = request.reading(action.reads)
        switch action {
        case .status: return try await status(request)
        case .owners: return try await owners(request)
        case .list: return try await list(request)
        case .show: return try await show(request)
        case .runs: return try await runs(request)
        case .secrets: return try await secrets(request)
        case .history: return try await history(request)
        case .create: return try await create(request)
        case .push: return try await push(request)
        case .tag: return try await tag(request)
        case .release: return try await release(request)
        case .pr: return try await pull(request)
        case .workflow: return try await workflow(request)
        case .settings: return try await settings(request)
        case .mirror: return try await mirror(request)
        case .setup: return try await setup(request)
        case .login: return try await login(request)
        case .visibility: return try await visibility(request)
        case .rename: return try await rename(request)
        case .delete: return try await delete(request)
        }
    }

    /// The plan step an acting call belongs in, as a refusal names it.
    static func step(_ action: GitAction) -> String {
        switch action {
        case .create: return "\"create the repository and push\""
        case .push: return "\"push the branch\""
        case .tag: return "\"tag the commit\""
        case .release: return "\"publish the release\""
        case .pr: return "\"open the pull request\""
        case .workflow: return "\"start the workflow\""
        case .settings: return "\"set the repository's description and topics\""
        case .mirror: return "\"mirror the repository\""
        case .setup: return "\"install the host's CLI\""
        case .login: return "\"sign the host's CLI in\""
        case .visibility: return "\"change who can see the repository\""
        case .rename: return "\"rename the repository\""
        case .delete: return "\"delete the repository\""
        default: return "\"\(action.rawValue)\""
        }
    }

    // MARK: What every action shares

    func client(_ host: GitHost) -> any HostClient {
        let cli = HostCLI(host: host, runner: runner, limits: limits)
        return host == .github ? GitHubClient(cli: cli) : GitLabClient(cli: cli)
    }

    func open(_ request: GitRequest) async throws -> LocalRepo {
        try await LocalRepo.open(request.directory, runner: runner, limits: limits)
    }

    /// The folder as a repository when it is one; nil when there is no folder or it is not a repository, for a call
    /// that names its repository itself.
    func openIfAny(_ request: GitRequest) async throws -> LocalRepo? {
        guard request.directory != nil else { return nil }
        do {
            return try await open(request)
        } catch let error as GitError where error.kind == .call {
            return nil
        }
    }

    /// The repository a call is about: the one it names, or the one the folder's remote names.
    func target(_ request: GitRequest, local: LocalRepo?) async throws -> RepoRef {
        var origin: RepoRef?
        if let local, let address = try await local.address() { origin = RepoRef(remote: address) }
        if let host = request.host, let found = origin, found.host != host {
            // A folder mirrored to the other host has a remote named after it.
            origin = nil
            if let local, let address = try await local.address(of: host.rawValue) { origin = RepoRef(remote: address) }
        }
        let host = request.host ?? origin?.host ?? .github
        if let name = request.name, name.contains("/") {
            guard let ref = RepoRef(full: name, host: host) else { throw GitError.input("`name` reads \(name): a repository is `name`, or `owner/name`.") }
            return ref
        }
        if request.owner != nil || request.name != nil {
            guard let owner = request.owner ?? origin?.owner else {
                throw GitError.call("Whose repository is \(request.name ?? "it")? Say the owner with `owner`: the folder has no remote on \(host.title) to read it from.")
            }
            guard let name = request.name ?? (request.owner == origin?.owner || request.owner == nil ? origin?.name : nil) else {
                throw GitError.call("Which repository of \(owner)? Say it with `name`. `list` lists the ones \(owner) has.")
            }
            return RepoRef(host: host, owner: owner, name: name)
        }
        guard let origin else {
            throw GitError.call("Which repository? The folder has no remote on \(request.host?.title ?? "GitHub or GitLab"). Name one with `owner` and `name`, or call `create` to make this folder's.")
        }
        return origin
    }

    /// The repository the folder's `origin` names, for an action that works on the folder's own repository.
    func origin(_ local: LocalRepo, for action: String) async throws -> (ref: RepoRef, address: String) {
        guard let address = try await local.address() else {
            throw GitError.call("The folder has no remote, so there is nothing to \(action) to. Call `create` first: it makes the repository and pushes.")
        }
        guard let ref = RepoRef(remote: address) else {
            throw GitError.call("The folder's remote is \(address), which is neither GitHub nor GitLab: this agent works on those two.")
        }
        return (ref, address)
    }

    /// Where the folder stands, from its own git alone.
    func folderFacts(_ local: LocalRepo) async throws -> FolderFacts {
        let head = try await local.head()
        return FolderFacts(branch: try await local.branch(), head: head, subject: head == nil ? nil : try await local.subject(),
                           origin: try await local.address(), uncommitted: try await local.uncommitted())
    }

    /// The owner a new repository goes under, by the order `OwnerRouting` keeps.
    func decide(_ request: GitRequest, directory: String, origin: RepoRef?) async throws -> OwnerRouting.Decision {
        let near = routes?.near(directory) ?? (own: [], beside: [])
        let facts = OwnerRouting.Facts(owner: request.owner, host: request.host, origin: origin, own: near.own, beside: near.beside,
                                       siblings: Siblings.read(beside: directory))
        if let decision = try OwnerRouting.local(facts) { return decision }
        return try OwnerRouting.account(try await client(request.host ?? .github).account())
    }

    func pause() async throws {
        if limits.poll > 0 { try await Task.sleep(nanoseconds: UInt64(limits.poll * 1_000_000_000)) } else { await Task.yield() }
        try Task.checkCancellation()
    }

    static func short(_ commit: String) -> String { String(commit.prefix(7)) }

    /// The end of a log, whole lines, within what one answer carries.
    static func tail(_ log: String) -> String {
        let trimmed = log.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > GitOutcome.logLimit else { return trimmed }
        let end = trimmed.suffix(GitOutcome.logLimit)
        return String(end.firstIndex(of: "\n").map { end[end.index(after: $0)...] } ?? end)
    }

    /// A file the call named, as a path that is there; refused when it is not.
    static func file(_ path: String, under directory: String, field: String) throws -> String {
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent(path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw GitError.input("`\(field)` names \(path), and there is no such file. Give a file that is there, relative to the project's folder.")
        }
        return url.standardizedFileURL.path
    }

    /// What only the person can ask for, as a plan is told.
    static let needsWord = [
        "changing who can see a repository that exists (`visibility`): the person says public, private or internal",
        "renaming a repository (`rename`): the person says rename",
        "deleting a repository (`delete`): the person says delete and names it",
        "a forced push (`push` with `force`): the person says force",
    ]
}
