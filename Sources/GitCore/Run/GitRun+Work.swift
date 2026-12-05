import Foundation

/// The actions that work on a repository that is there: a pull request, a workflow, its settings, a mirror.
extension GitRun {
    /// Keeps the folder's route after a create or a push that was read back. A route that cannot be written is said;
    /// it does not undo what was done.
    func keep(_ outcome: inout GitOutcome, folder: String, _ ref: RepoRef) {
        guard let routes else { return }
        do {
            try routes.keep(folder: folder, ref)
        } catch {
            outcome.problem("route", "The route to \(ref.full) could not be kept in \(routes.file.path): \(error.localizedDescription). The next folder beside this one will not learn its owner from it.")
        }
    }

    // MARK: pr

    /// Opens a pull request from the branch, or updates the one that is open. It never merges one.
    func pull(_ request: GitRequest) async throws -> GitOutcome {
        var outcome = GitOutcome(action: "pr")
        let local = try await open(request)
        let (ref, _) = try await origin(local, for: "open a pull request")
        outcome.host = ref.host
        outcome.repository = ref.full
        let client = client(ref.host)
        let word = ref.host == .github ? "pull request" : "merge request"
        let bodyFile = try request.notes.map { try Self.file($0, under: local.directory, field: "notes") }

        if let number = request.number {
            guard let before = try await client.pull(ref, number: number) else {
                throw GitError.call("\(ref.full) has no \(word) \(number). `list` with `what: pulls` lists the open ones.")
            }
            let name = "\(before.head) → \(before.base)"
            outcome.want("pr", name)
            try await update(&outcome, client, ref, before: before, name: name, request: request, bodyFile: bodyFile, directory: local.directory)
            return outcome
        }

        guard let remote = try await client.repo(ref) else {
            throw GitError.call("\(ref.host.title) has no repository \(ref.full): there is nothing to open a \(word) on. The step before this is `create`.")
        }
        let current = try await local.branch()
        guard let head = request.branch ?? current else {
            throw GitError.call("No branch is checked out, and a \(word) is opened from a branch. Check one out, or say it with `branch`.")
        }
        let base = request.base ?? remote.defaultBranch ?? "main"
        guard head != base else {
            throw GitError.call("A \(word) needs a branch of its own, and the folder is on \(base), the branch it would go into. Make a branch (`git switch -c <name>`), commit there, and call again.")
        }
        let name = "\(head) → \(base)"
        outcome.want("pr", name)
        if let open = try await client.pulls(ref, head: head, limit: 10).first(where: { request.base == nil || $0.base == base }) {
            try await update(&outcome, client, ref, before: open, name: name, request: request, bodyFile: bodyFile, directory: local.directory)
            return outcome
        }

        // The branch is on the remote, at the commit that is here, before a pull request is opened from it.
        var title = request.title
        if head == current {
            try await pushBranch(&outcome, local: local, ref: ref, request: GitRequest(ask: request.ask, directory: request.directory))
            if title == nil { title = try await local.subject() }
        } else if try await local.remoteRef("refs/heads/\(head)", host: ref.host) == nil {
            throw GitError.call("\(ref.full) has no branch \(head): check it out and call again, and it is pushed first.")
        }
        guard let title, !title.isEmpty else { throw GitError.call("What is the \(word) called? Say it with `title`.") }
        note("opening a \(word) from \(head) into \(base)")
        let number = try await client.openPull(ref, head: head, base: base, title: title, body: request.body, bodyFile: bodyFile, directory: local.directory)
        guard let made = try await client.pull(ref, number: number), made.state == "open" else {
            throw GitError.reach("`\(ref.host.tool)` said it opened \(word) \(number), and reading it back did not show it open. It is not said to be done: look at \(ref.full), then call again.")
        }
        outcome.pull = made
        outcome.done("pr", name, .created, checked: "`\(ref.host.tool)` read \(word) \(number) back: open, \(made.head) into \(made.base)")
        outcome.notes.insert("Opened \(word) \(number), \"\(made.title)\", from \(head) into \(base)\(made.url.map { ": \($0)" } ?? "."). Merging it is the person's.", at: 0)
        return outcome
    }

    private func update(_ outcome: inout GitOutcome, _ client: any HostClient, _ ref: RepoRef, before: PullFacts, name: String, request: GitRequest,
                        bodyFile: String?, directory: String) async throws {
        let word = ref.host == .github ? "pull request" : "merge request"
        guard before.state == "open" else {
            throw GitError.call("The \(word) \(before.number) is \(before.state): it is not changed. Open a new one from a branch with commits of its own.")
        }
        let base = request.base.flatMap { $0 == before.base ? nil : $0 }
        guard request.title != nil || request.body != nil || bodyFile != nil || base != nil else {
            outcome.pull = before
            outcome.done("pr", name, .unchanged, checked: "`\(ref.host.tool)` read \(word) \(before.number): open, \(before.head) into \(before.base)")
            outcome.note("The \(word) \(before.number), \"\(before.title)\", is already open from \(before.head) into \(before.base)\(before.url.map { ": \($0)" } ?? "."). Give `title` or `body` to change it. Merging it is the person's.")
            return
        }
        note("updating \(word) \(before.number)")
        try await client.updatePull(ref, number: before.number, title: request.title, body: request.body, bodyFile: bodyFile, base: base, directory: directory)
        guard let now = try await client.pull(ref, number: before.number) else {
            throw GitError.reach("The \(word) \(before.number) could not be read back after the change. It is not said to be done: look at \(ref.full), then call again.")
        }
        if let title = request.title, now.title != title {
            throw GitError.reach("The \(word) \(before.number) reads \"\(now.title)\" after the change, not \"\(title)\". It is not said to be done: look at \(ref.full), then call again.")
        }
        outcome.pull = now
        outcome.done("pr", name, .updated, checked: "`\(ref.host.tool)` read \(word) \(now.number) back: \"\(now.title)\", \(now.head) into \(now.base)")
        outcome.note("Updated \(word) \(now.number), \"\(now.title)\"\(now.url.map { ": \($0)" } ?? "."). Merging it is the person's.")
    }

    // MARK: workflow

    func workflow(_ request: GitRequest) async throws -> GitOutcome {
        let local = try await openIfAny(request)
        let ref = try await target(request, local: local)
        let client = client(ref.host)
        var outcome = GitOutcome(action: "workflow", host: ref.host, repository: ref.full)
        var branch = request.branch
        if branch == nil, let local, (try await local.address()).flatMap(RepoRef.init(remote:)) == ref { branch = try await local.branch() }
        if branch == nil { branch = try await client.repo(ref)?.defaultBranch }
        guard let branch else {
            throw GitError.call("On which branch? \(ref.full) could not be read for its default branch: say one with `branch`.")
        }
        let name = request.workflow ?? "pipeline"
        outcome.want("run", name)
        // The newest run before the start, so the one the start makes can be told from it.
        let newest = try await client.runs(ref, commit: nil, workflow: request.workflow, branch: nil, limit: 1).first?.id ?? 0
        note("starting \(name) on \(branch)")
        var id = try await client.dispatch(ref, workflow: request.workflow, branch: branch)
        let began = Date()
        while id == nil {
            id = try await client.runs(ref, commit: nil, workflow: request.workflow, branch: nil, limit: 5).first { $0.id > newest }?.id
            if id != nil || Date().timeIntervalSince(began) >= limits.appear { break }
            try await pause()
        }
        guard let id, var run = try await client.run(ref, id: id) else {
            outcome.problem("run", "\(name) was started on \(branch), and its run had not shown up after \(Int(limits.appear)) seconds: `runs` lists it when it does.")
            return outcome
        }
        outcome.done("run", name, .created, checked: "`\(ref.host.tool)` read run \(id) back: \(run.conclusion ?? run.status), on \(run.branch ?? branch)")
        var timedOut = false
        if request.watch ?? (request.moment == .test), run.running { (run, timedOut) = try await watchRun(client, ref, run: run) }
        outcome.run = run
        outcome.note("Started \(name) on \(branch): run \(run.id) is \(run.conclusion ?? run.status)\(run.url.map { " (\($0))" } ?? "").\(run.running ? " `runs` with `run: \(run.id)` and `watch: true` follows it to its end." : "")")
        if timedOut { outcome.problem("watch", "The run was still going after \(Int(limits.watch)) seconds of watching, and the watching stopped: call `runs` with `run: \(run.id)` to see it end.") }
        if run.failed { try await explain(&outcome, client, ref, failed: run) }
        return outcome
    }

    // MARK: settings

    func settings(_ request: GitRequest) async throws -> GitOutcome {
        let local = try await openIfAny(request)
        let ref = try await target(request, local: local)
        let client = client(ref.host)
        var outcome = GitOutcome(action: "settings", host: ref.host, repository: ref.full)
        guard request.description != nil || request.homepage != nil || request.topics != nil else {
            throw GitError.call("What is set? Give `description`, `homepage` or `topics`. Who can see the repository is `visibility`, and its name is `rename`.")
        }
        guard let before = try await client.repo(ref) else {
            throw GitError.call("\(ref.host.title) has no repository \(ref.full), or this login cannot see it: there is nothing to set.")
        }
        outcome.want("settings", ref.full)
        let wanted = request.topics.map { $0.map { $0.lowercased() } }
        let current = before.topics ?? []
        let add = (wanted ?? []).filter { !current.contains($0) }
        let remove = wanted == nil ? [] : current.filter { !(wanted ?? []).contains($0) }
        let description = request.description.flatMap { $0 == (before.description ?? "") ? nil : $0 }
        let homepage = request.homepage.flatMap { $0 == (before.homepage ?? "") ? nil : $0 }
        guard description != nil || homepage != nil || !add.isEmpty || !remove.isEmpty else {
            outcome.remote = before
            outcome.done("settings", ref.full, .unchanged, checked: "`\(Self.view(ref))` already answered what was asked")
            outcome.note("\(ref.full) already reads as asked: nothing was changed.")
            return outcome
        }
        for said in try await client.edit(ref, description: description, homepage: homepage, addTopics: add, removeTopics: remove, topics: wanted) {
            outcome.problem("settings", said)
        }
        guard let after = try await client.repo(ref) else {
            throw GitError.reach("\(ref.full) could not be read back after the change. It is not said to be done: look at \(ref.host.title), then call again.")
        }
        outcome.remote = after
        var wrong: [String] = []
        if let description, (after.description ?? "") != description { wrong.append("its description reads \"\(after.description ?? "")\"") }
        if let homepage, ref.host == .github, (after.homepage ?? "") != homepage { wrong.append("its homepage reads \"\(after.homepage ?? "")\"") }
        if let wanted, Set(after.topics ?? []) != Set(wanted) { wrong.append("its topics read \((after.topics ?? []).joined(separator: ", "))") }
        guard wrong.isEmpty else {
            throw GitError.reach("\(ref.full) was changed, and reading it back, \(wrong.joined(separator: " and ")). It is not said to be done: look at \(ref.host.title), then call again.")
        }
        var changed: [String] = []
        if description != nil { changed.append("description") }
        if homepage != nil, ref.host == .github { changed.append("homepage") }
        if !add.isEmpty || !remove.isEmpty { changed.append("topics") }
        outcome.done("settings", ref.full, .updated, checked: "`\(Self.view(ref))` answered the new \(changed.joined(separator: ", "))")
        outcome.note("Set the \(changed.joined(separator: ", ")) of \(ref.full).")
        return outcome
    }

    // MARK: mirror

    /// Copies the folder's branches and tags to a repository on the other host, made there when it is not, and reads
    /// their heads back. The folder's `origin` stays as it is; the mirror is a remote named after its host.
    func mirror(_ request: GitRequest) async throws -> GitOutcome {
        var outcome = GitOutcome(action: "mirror")
        let local = try await open(request)
        guard try await local.head() != nil else { throw GitError.call("The folder has no commit yet: there is nothing to mirror. Commit first.") }
        let address = try await local.address()
        let origin = address.flatMap(RepoRef.init(remote:))
        guard let host = request.host ?? origin?.host.other else {
            throw GitError.call("Mirror to which host? Say `host`: github or gitlab. The folder's remote is on neither, so the other one cannot be read from it.")
        }
        if origin?.host == host {
            throw GitError.call("The folder's remote is already on \(host.title), and a mirror goes to the other host. Say `host: \(host.other.rawValue)`, or `push` to send it where it is.")
        }
        let client = client(host)
        let account = try await client.account()
        let remoteName = host.rawValue
        let existingRemote = try await local.address(of: remoteName)

        let target: RepoRef
        // A `name` that holds a slash is the whole `owner/name`, as `to` is and as every other action reads it. Put
        // after the owner again it made `tidewater/tidewater/tidelib`: on GitLab, a project in a group of the same name.
        let whole = request.to ?? request.name.flatMap { $0.contains("/") ? $0 : nil }
        if let whole, let named = RepoRef(full: whole, host: host) {
            target = named
        } else if request.to == nil, request.owner == nil, request.name == nil, let existingRemote, let named = RepoRef(remote: existingRemote), named.host == host {
            target = named
        } else {
            let name = request.to ?? request.name ?? origin?.name ?? URL(fileURLWithPath: local.directory).lastPathComponent
            guard !name.contains("/") else { throw GitError.input("`name` reads \(name): a repository is `name`, or `owner/name`.") }
            let owner: String
            if let asked = request.owner {
                owner = asked
            } else if let same = origin?.owner, account.all.contains(where: { $0.lowercased() == same.lowercased() }) {
                owner = same
            } else if account.orgs.isEmpty, let user = account.user {
                owner = user
            } else {
                throw GitError.call("Which owner on \(host.title)? The login there has \(account.all.joined(separator: ", ")), and none is the owner the folder's remote has. Say it with `owner`, or the whole `owner/name` with `to`.")
            }
            target = RepoRef(host: host, owner: owner, name: name)
        }
        if let existingRemote, RepoRef(remote: existingRemote) != target {
            throw GitError.call("The folder already has a remote named \(remoteName), at \(existingRemote), which is not \(target.full). Leave `to` out to mirror there, or change that remote yourself first.")
        }
        outcome.host = host
        outcome.repository = target.full
        outcome.want("mirror", target.full)

        if try await client.repo(target) == nil {
            guard account.all.contains(where: { $0.lowercased() == target.owner.lowercased() || target.owner.lowercased().hasPrefix($0.lowercased() + "/") }) else {
                throw GitError.call("\(account.user ?? "This login") cannot create under \(target.owner) on \(host.title): its owners are \(account.all.joined(separator: ", ")). Say one with `owner`.")
            }
            let visibility = request.visibility ?? (request.isPublic == true ? .public : .private)
            outcome.want("repository", target.full)
            note("creating \(target.full) on \(host.title), \(visibility.rawValue)")
            _ = try await client.create(target, visibility: visibility, description: request.description, homepage: nil, directory: nil)
            guard let made = try await client.repo(target), made.visibility == visibility else {
                throw GitError.reach("`\(host.tool)` said it created \(target.full), and reading it back did not show a \(visibility.rawValue) repository of that name. It is not said to be done: look at \(host.title), then call again.")
            }
            outcome.done("repository", target.full, .created, checked: "`\(Self.view(target))` answered it, \(visibility.rawValue)")
        }
        if existingRemote == nil {
            // Written the way the folder's own remote is written; with none to copy, the way the CLI is set to.
            let scheme: RemoteScheme
            if let known = address.flatMap(RemoteScheme.init(address:)) { scheme = known } else { scheme = try await client.scheme() }
            let added = try await local.git("remote", "add", remoteName, target.address(scheme))
            guard added.ok else { throw GitError.call("The remote \(remoteName) could not be added: \(added.tail(2)).") }
        }

        note("pushing every branch and tag to \(target.full)")
        for arguments in [["push", remoteName, "--all"], ["push", remoteName, "--tags"]] {
            let pushed = try await local.git(arguments, seconds: limits.push)
            guard pushed.ok else { throw PushFailure.read(pushed, host: host, remote: target.full, doing: "The mirror's `git \(arguments.joined(separator: " "))`") }
        }
        let heads = try await local.heads()
        let there = try await local.remoteRefs("refs/heads/", on: remoteName, host: host)
        let behind = heads.filter { there[$0.key]?.commit != $0.value }.keys.sorted()
        guard behind.isEmpty else {
            throw GitError.reach("The mirror was pushed, and \(target.full) does not read \(behind.joined(separator: ", ")) at the commit\(behind.count == 1 ? "" : "s") the folder has. It is not said to be done: look at \(target.full), then call again.")
        }
        let tags = try await local.remoteRefs("refs/tags/", on: remoteName, host: host)
        outcome.done("mirror", target.full, .updated, checked: "`git ls-remote \(remoteName)` answered the folder's \(heads.count) branch head\(heads.count == 1 ? "" : "s"), and \(tags.count) tag\(tags.count == 1 ? "" : "s")")
        keep(&outcome, folder: local.directory, target)
        outcome.notes.insert("Mirrored \(heads.count) branch\(heads.count == 1 ? "" : "es") and \(tags.count) tag\(tags.count == 1 ? "" : "s") to \(target.full) on \(host.title), as the remote `\(remoteName)`. `origin` is as it was.", at: 0)
        return outcome
    }
}
