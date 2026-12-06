import Foundation

/// What a call with no action answers: where the folder stands (sourcing, craft), the route a plan needs
/// (strategizing), and what was pushed read back with its checks watched to their end (test).
extension GitRun {
    // MARK: Where the folder stands

    func status(_ request: GitRequest) async throws -> GitOutcome {
        var outcome = GitOutcome(action: "status")
        try await readBack(&outcome, changes: request.moment?.changes ?? true)
        let local: LocalRepo
        do {
            local = try await open(request)
        } catch let error as GitError where error.kind == .call && outcome.signin != nil {
            // A sign-in read back is said whatever the folder is: one that is not a repository yet is beside it.
            outcome.problem(error.kind.rawValue, "Where the folder stands was not read: \(error.description)")
            return outcome
        }
        let found: RepoRef?
        do {
            found = try await stand(&outcome, local)
        } catch let error as GitError where error.kind == .reach && outcome.signin?.state == .waiting {
            // While a sign-in waits on the person, a host that answers nothing without a login is why, not a refusal.
            outcome.problem("reach", error.description)
            return outcome
        }
        guard let ref = found else { return outcome }
        // The checks of the commit the host has: the head when it was pushed, else the remote's own head.
        if let commit = outcome.folder?.inStep == true ? outcome.folder?.head : outcome.folder?.remoteHead {
            let checks = try await client(ref.host).checks(ref, commit: commit)
            outcome.checks = checks
            if !checks.isEmpty { outcome.note("Checks on \(Self.short(commit)): " + Self.said(checks) + ".") }
        }
        return outcome
    }

    /// The reads `status`, `route` and `verify` share: the folder, its remote as the host says it, and the branch on
    /// the remote against the branch here. Answers the repository when the host has it.
    func stand(_ outcome: inout GitOutcome, _ local: LocalRepo) async throws -> RepoRef? {
        var folder = try await folderFacts(local)
        outcome.folder = folder
        let branch = folder.branch ?? "no branch"
        guard let address = folder.origin else {
            outcome.note("The folder has no remote: it is on this Mac only, on \(branch)\(folder.head == nil ? ", with no commit yet" : ""). `create` makes its repository (private unless asked otherwise) and pushes.")
            return nil
        }
        guard let ref = RepoRef(remote: address) else {
            outcome.note("The folder's remote is \(address), which is neither GitHub nor GitLab: this agent reads those two.")
            return nil
        }
        outcome.host = ref.host
        outcome.repository = ref.full
        guard let remote = try await client(ref.host).repo(ref) else {
            outcome.note("The folder's remote names \(ref.full), and \(ref.host.title) has no such repository (or this login cannot see it). `create` makes it.")
            return nil
        }
        outcome.remote = remote
        var line = "\(ref.full) on \(ref.host.title) is \(remote.visibility?.rawValue ?? "of unknown visibility")"
        if let name = folder.branch, let head = folder.head {
            do {
                folder.remoteHead = try await local.remoteRef("refs/heads/\(name)", host: ref.host)
            } catch let error as GitError {
                // The host answered and the remote itself did not: said, with the rest of what was read.
                outcome.folder = folder
                outcome.note(line + ".")
                outcome.problem(error.kind.rawValue, error.description)
                return ref
            }
            if let there = folder.remoteHead {
                if there == head {
                    folder.inStep = true; folder.ahead = 0; folder.behind = 0
                    line += "; \(name) is in step with it at \(Self.short(head))"
                } else if try await local.has(there), let counts = try await local.aheadBehind(of: there) {
                    folder.inStep = false; folder.ahead = counts.ahead; folder.behind = counts.behind
                    line += "; \(name) is \(counts.ahead) ahead and \(counts.behind) behind it"
                } else {
                    folder.inStep = false
                    line += "; its \(name) is at \(Self.short(there)), a commit this folder has not fetched"
                }
            } else {
                folder.inStep = false
                line += "; it has no branch \(name): nothing of it has been pushed"
            }
        } else {
            line += folder.head == nil ? "; the folder has no commit yet" : "; the folder is on no branch"
        }
        if folder.uncommitted > 0 { line += "; \(folder.uncommitted) changed files are not committed" }
        outcome.folder = folder
        outcome.note(line + ".")
        return ref
    }

    static func said(_ checks: [CheckFacts]) -> String {
        checks.map { "\($0.name) \($0.conclusion ?? $0.status)" }.joined(separator: ", ")
    }

    // MARK: The route a plan needs

    func route(_ request: GitRequest) async throws -> GitOutcome {
        var outcome = GitOutcome(action: "route")
        let local = try await open(request)
        let folder = try await folderFacts(local)
        outcome.folder = folder
        let convention = TagConvention.read(try await local.tags())
        outcome.convention = convention
        let script = ReleaseScript.find(in: local.directory)
        var conventions = ["Tags: \(convention.said)."]
        if let script { conventions.append("Releases go through the repository's own \(script): the plan runs it, and never tags or releases by hand around it.") }

        if let address = folder.origin {
            guard let ref = RepoRef(remote: address) else {
                outcome.note("The folder's remote is \(address), which is neither GitHub nor GitLab: this agent plans for those two.")
                return outcome
            }
            outcome.host = ref.host
            outcome.repository = ref.full
            let remote = try await client(ref.host).repo(ref)
            outcome.remote = remote
            if let branch = folder.branch, let main = remote?.defaultBranch {
                conventions.append(branch == main ? "A push goes to \(branch), the default branch." : "The folder is on \(branch) and the default branch is \(main): a push goes to \(branch), and reaches \(main) through a pull request (`pr`).")
            }
            outcome.route = RouteFacts(host: ref.host, owner: ref.owner, name: ref.name, why: "the folder's own remote is \(ref.full) on \(ref.host.title)",
                                       exists: remote != nil, nameFree: remote == nil ? true : nil, visibility: remote?.visibility ?? .private,
                                       branch: folder.branch, defaultBranch: remote?.defaultBranch, conventions: conventions, releaseScript: script,
                                       needsWord: Self.needsWord)
            outcome.note(remote == nil
                ? "The folder's remote names \(ref.full), which \(ref.host.title) does not have yet: the plan's first step is `create`, private unless the person asked otherwise."
                : "The route is \(ref.full) on \(ref.host.title) (\(remote?.visibility?.rawValue ?? "unknown")): the folder's own remote. A step that pushes is `push`.")
            return outcome
        }

        let decision = try await decide(request, directory: local.directory, origin: nil)
        let name = request.name ?? URL(fileURLWithPath: local.directory).lastPathComponent
        let ref = RepoRef(host: decision.host, owner: decision.owner, name: name)
        outcome.host = ref.host
        outcome.repository = ref.full
        let existing = try await client(ref.host).repo(ref)
        let visibility = request.visibility ?? (request.isPublic == true ? .public : .private)
        if let branch = folder.branch { conventions.append("A push goes to \(branch), the branch the folder is on.") }
        outcome.route = RouteFacts(host: ref.host, owner: ref.owner, name: ref.name, why: decision.why, exists: existing != nil, nameFree: existing == nil,
                                   visibility: existing?.visibility ?? visibility, branch: folder.branch, defaultBranch: existing?.defaultBranch,
                                   conventions: conventions, releaseScript: script, needsWord: Self.needsWord)
        if existing == nil {
            outcome.note("A new repository would be \(ref.full) on \(ref.host.title), \(visibility.rawValue): \(decision.why). The name is free. The step is `create`.")
        } else {
            outcome.problem("name", "\(ref.full) is already on \(ref.host.title) and is not this folder's remote: the plan gives another `name`, or the person says it is this project's.")
        }
        return outcome
    }

    // MARK: What was pushed, read back

    func verify(_ request: GitRequest) async throws -> GitOutcome {
        var outcome = GitOutcome(action: "verify")
        let local = try await open(request)
        guard let ref = try await stand(&outcome, local), let folder = outcome.folder, let head = folder.head, let branch = folder.branch else {
            outcome.problem("unpushed", "There is nothing on a host to check this folder against yet.")
            return outcome
        }
        guard folder.inStep == true else {
            // A remote that could not be read has already said why.
            if outcome.problems.isEmpty {
                outcome.problem("unpushed", "The remote's \(branch) is \(folder.remoteHead.map(Self.short) ?? "not there") and the folder's is \(Self.short(head)): what is here has not been pushed. The step that pushes is `push`.")
            }
            return outcome
        }
        outcome.note("What was pushed is what is here: `git ls-remote origin refs/heads/\(branch)` answered \(Self.short(head)), the local head.")
        let client = client(ref.host)
        let watched = try await watchRuns(client, ref, commit: head, workflow: nil, branch: nil, limit: 20, awaitFirst: true)
        outcome.runs = watched.runs
        outcome.checks = try await client.checks(ref, commit: head)
        try await conclude(&outcome, client, ref, runs: watched.runs, timedOut: watched.timedOut, commit: head)
        return outcome
    }

    /// The runs of a commit (or a listing), looked at again until none is still going or the time for watching is up.
    /// With `awaitFirst`, a commit whose runs have not shown up is given a moment, where the repository has runs.
    func watchRuns(_ client: any HostClient, _ ref: RepoRef, commit: String?, workflow: String?, branch: String?, limit: Int,
                   awaitFirst: Bool) async throws -> (runs: [RunFacts], timedOut: Bool) {
        let began = Date()
        var runs = try await client.runs(ref, commit: commit, workflow: workflow, branch: branch, limit: limit)
        if runs.isEmpty, awaitFirst, commit != nil, !(try await client.runs(ref, commit: nil, workflow: nil, branch: nil, limit: 1)).isEmpty {
            while runs.isEmpty, Date().timeIntervalSince(began) < limits.appear {
                try await pause()
                runs = try await client.runs(ref, commit: commit, workflow: workflow, branch: branch, limit: limit)
            }
        }
        var told = false
        while runs.contains(where: \.running), Date().timeIntervalSince(began) < limits.watch {
            if !told { note("watching \(runs.filter(\.running).map { $0.workflow ?? "run \($0.id)" }.joined(separator: ", ")) to its end"); told = true }
            try await pause()
            runs = try await client.runs(ref, commit: commit, workflow: workflow, branch: branch, limit: limit)
        }
        return (runs, runs.contains(where: \.running))
    }

    /// One run, looked at again until it has ended or the time for watching is up.
    func watchRun(_ client: any HostClient, _ ref: RepoRef, run: RunFacts) async throws -> (run: RunFacts, timedOut: Bool) {
        let began = Date()
        var current = run
        if current.running { note("watching \(current.workflow ?? "run") \(current.id) to its end") }
        while current.running, Date().timeIntervalSince(began) < limits.watch {
            try await pause()
            guard let next = try await client.run(ref, id: current.id) else { break }
            current = next
        }
        return (current, current.running)
    }

    /// What the runs came to, said: each one's end, the run still going when the watching stopped, and the newest
    /// failed run with its jobs and the end of its log.
    func conclude(_ outcome: inout GitOutcome, _ client: any HostClient, _ ref: RepoRef, runs: [RunFacts], timedOut: Bool, commit: String?) async throws {
        if runs.isEmpty {
            if let commit { outcome.note("No run has started for \(Self.short(commit)).") }
            return
        }
        outcome.note("Runs: " + runs.prefix(6).map { "\($0.workflow ?? "run") \($0.id) \($0.conclusion ?? $0.status)" }.joined(separator: ", ") + ".")
        if timedOut {
            outcome.problem("watch", "A run was still going after \(Int(limits.watch)) seconds of watching, and the watching stopped: call `runs` with `watch` again to see it end.")
        }
        guard let failed = runs.first(where: \.failed) else { return }
        try await explain(&outcome, client, ref, failed: failed)
    }

    /// A failed run with its jobs, the steps that failed, and the end of its log.
    func explain(_ outcome: inout GitOutcome, _ client: any HostClient, _ ref: RepoRef, failed: RunFacts) async throws {
        let detail = try await client.run(ref, id: failed.id) ?? failed
        outcome.run = detail
        let log = Self.tail(try await client.failedLog(ref, run: detail))
        outcome.log = log.isEmpty ? nil : log
        let steps = (detail.jobs ?? []).flatMap { job in (job.failedSteps ?? []).map { "\(job.name) › \($0)" } }
        outcome.problem("checks", "\(detail.workflow ?? "The run") \(detail.id) failed\(steps.isEmpty ? "" : " at " + steps.joined(separator: ", ")): `log` is the end of what it printed. Fix what it names, commit, and push again.")
    }
}
