import Foundation

/// The actions that look and change nothing: owners, list, show, runs, secrets.
extension GitRun {
    func owners(_ request: GitRequest) async throws -> GitOutcome {
        var outcome = GitOutcome(action: "owners", host: request.host)
        let hosts = request.host.map { [$0] } ?? GitHost.allCases
        var found: [OwnerFacts] = []
        var first: GitError?
        for host in hosts {
            do {
                found.append(try await client(host).account())
            } catch let error as GitError where hosts.count > 1 && (error.kind == .device || error.kind == .reach) {
                // Asked of both hosts: one that cannot answer is a fact about that host, with its fix.
                found.append(OwnerFacts(host: host, signedIn: false, note: error.description))
                first = first ?? error
            }
        }
        if !found.contains(where: \.signedIn), let first { throw first }
        outcome.owners = found
        for account in found where account.signedIn {
            outcome.note("\(account.host.title): signed in as \(account.user ?? "?")\(account.orgs.isEmpty ? ", with no organizations" : "; also " + account.orgs.joined(separator: ", ")).")
        }
        return outcome
    }

    func list(_ request: GitRequest) async throws -> GitOutcome {
        let what = request.what ?? .repositories
        var outcome = GitOutcome(action: "list")
        let local = try await openIfAny(request)
        switch what {
        case .repositories:
            var origin: RepoRef?
            if let local, let address = try await local.address() { origin = RepoRef(remote: address) }
            // With no owner and no remote, the folder's owner is routed as `create` routes it (the routes kept for it and
            // the folders beside it), so a list with nothing named shows where this folder's work goes, not only the login's.
            var routed: OwnerRouting.Decision?
            if request.owner == nil, origin == nil, let local {
                let near = routes?.near(local.directory) ?? (own: [], beside: [])
                routed = try? OwnerRouting.local(OwnerRouting.Facts(host: request.host, own: near.own, beside: near.beside,
                                                                    siblings: Siblings.read(beside: local.directory)))
            }
            let host = request.host ?? origin?.host ?? routed?.host ?? .github
            let client = client(host)
            // GitLab lists a person's projects and a group's by different routes, so who is signed in is asked there.
            let user = request.owner == nil && origin == nil || host == .gitlab ? try await client.account().user : nil
            guard let owner = request.owner ?? (origin?.host == host ? origin?.owner : nil) ?? routed?.owner ?? user else {
                throw GitError.call("Whose repositories? Say the owner with `owner`.")
            }
            if let routed, routed.owner == owner {
                outcome.note("\(owner): \(routed.why)\(user.map { $0.lowercased() == owner.lowercased() ? "" : "; signed in as \($0)" } ?? "").")
            }
            let repos = try await client.repos(owner: owner, user: user, limit: request.count)
            outcome.host = host
            outcome.repositories = repos
            outcome.note("\(owner) on \(host.title): \(repos.count) repositor\(repos.count == 1 ? "y" : "ies")\(repos.count == request.count ? " (the newest \(request.count); `limit` reads more)" : "").")
        case .pulls:
            let ref = try await target(request, local: local)
            let pulls = try await client(ref.host).pulls(ref, head: request.branch, limit: request.count)
            outcome.host = ref.host; outcome.repository = ref.full
            outcome.pulls = pulls
            outcome.note("\(ref.full): \(pulls.count) open \(ref.host == .github ? "pull" : "merge") request\(pulls.count == 1 ? "" : "s").")
        case .releases:
            let ref = try await target(request, local: local)
            let releases = try await client(ref.host).releases(ref, limit: request.count)
            outcome.host = ref.host; outcome.repository = ref.full
            outcome.releases = releases
            outcome.note("\(ref.full): \(releases.count) release\(releases.count == 1 ? "" : "s")\(releases.first.map { ", the newest \($0.tag)" } ?? "").")
        case .workflows:
            let ref = try await target(request, local: local)
            let workflows = try await client(ref.host).workflows(ref)
            outcome.host = ref.host; outcome.repository = ref.full
            outcome.workflows = workflows
            outcome.note("\(ref.full): \(workflows.isEmpty ? "no workflows" : workflows.map { workflow in workflow.path.map { "\(workflow.name) (\(URL(fileURLWithPath: $0).lastPathComponent))" } ?? workflow.name }.joined(separator: ", ")).")
        case .tags:
            guard let local else {
                throw GitError.call("Tags are read from the project's folder and its remote, and this call has no folder that is a git repository.")
            }
            let tags = try await mergedTags(local, host: (try await local.address()).flatMap(RepoRef.init(remote:))?.host)
            let convention = TagConvention.read(tags)
            outcome.tags = Array(tags.suffix(request.count))
            outcome.convention = convention
            outcome.note("Tags: \(convention.said).\(convention.next.isEmpty ? "" : " The next would be \(convention.next.prefix(3).joined(separator: " or ")).")")
        }
        return outcome
    }

    /// The folder's tags and the remote's as one list, each saying where it is.
    func mergedTags(_ local: LocalRepo, host: GitHost?) async throws -> [TagFacts] {
        var tags = try await local.tags()
        guard try await local.address() != nil else { return tags }
        let there = try await local.remoteRefs("refs/tags/", host: host)
        for index in tags.indices { tags[index].remote = there[tags[index].name]?.commit }
        let known = Set(tags.map(\.name))
        for (name, found) in there.sorted(by: { $0.key < $1.key }) where !known.contains(name) {
            tags.append(TagFacts(name: name, remote: found.commit, annotated: found.commit != found.object))
        }
        return tags
    }

    func show(_ request: GitRequest) async throws -> GitOutcome {
        let local = try await openIfAny(request)
        let ref = try await target(request, local: local)
        let client = client(ref.host)
        var outcome = GitOutcome(action: "show", host: ref.host, repository: ref.full)
        if let number = request.number {
            guard let pull = try await client.pull(ref, number: number) else {
                throw GitError.call("\(ref.full) has no \(ref.host == .github ? "pull request #" : "merge request !")\(number). `list` with `what: pulls` lists the open ones.")
            }
            outcome.pull = pull
            outcome.note("#\(pull.number) \(pull.title): \(pull.state), \(pull.head) into \(pull.base).")
        } else if let tag = request.tag {
            guard let release = try await client.release(ref, tag: tag) else {
                throw GitError.call("\(ref.full) has no release for the tag \(tag). `list` with `what: releases` lists the ones it has.")
            }
            outcome.release = release
            outcome.note("Release \(release.tag)\(release.name.map { " (\($0))" } ?? ""): \((release.assets ?? []).count) file\((release.assets ?? []).count == 1 ? "" : "s").")
        } else if let commit = request.commit {
            guard let found = try await client.commit(ref, at: commit) else {
                throw GitError.call("\(ref.full) has no commit \(commit) on \(ref.host.title): it may not have been pushed.")
            }
            outcome.commit = found
            outcome.checks = try await client.checks(ref, commit: found.sha)
            outcome.note("\(Self.short(found.sha)) \(found.subject)\((outcome.checks ?? []).isEmpty ? "" : ": " + Self.said(outcome.checks ?? [])).")
        } else if let path = request.path {
            guard let file = try await client.file(ref, path: path, at: request.branch) else {
                throw GitError.call("\(ref.full) has no \(path)\(request.branch.map { " at \($0)" } ?? ""). Give a folder in `path` to list what is there.")
            }
            outcome.file = file
            outcome.note(file.kind == "folder" ? "\(file.path): \((file.entries ?? []).count) entries." : "\(file.path): \(file.size ?? 0) bytes\(file.cut == true ? ", cut at \(FileFacts.limit) characters" : "").")
        } else {
            guard let remote = try await client.repo(ref) else {
                throw GitError.call("\(ref.host.title) has no repository \(ref.full), or this login cannot see it. `list` lists the ones an owner has.")
            }
            outcome.remote = remote
            outcome.note("\(ref.full) on \(ref.host.title) is \(remote.visibility?.rawValue ?? "of unknown visibility"); its default branch is \(remote.defaultBranch ?? "not set").")
        }
        return outcome
    }

    func runs(_ request: GitRequest) async throws -> GitOutcome {
        let local = try await openIfAny(request)
        let ref = try await target(request, local: local)
        let client = client(ref.host)
        var outcome = GitOutcome(action: "runs", host: ref.host, repository: ref.full)
        // While the work is checked, a run still going is watched to its end without being asked.
        let watch = request.watch ?? (request.moment == .test)
        if let id = request.run {
            guard var run = try await client.run(ref, id: id) else {
                throw GitError.call("\(ref.full) has no run \(id). `runs` with no `run` lists the newest.")
            }
            var timedOut = false
            if watch, run.running { (run, timedOut) = try await watchRun(client, ref, run: run) }
            outcome.run = run
            outcome.note("\(run.workflow ?? "Run") \(run.id): \(run.conclusion ?? run.status).")
            if timedOut { outcome.problem("watch", "The run was still going after \(Int(limits.watch)) seconds of watching, and the watching stopped: call again to see it end.") }
            if run.failed { try await explain(&outcome, client, ref, failed: run) }
            return outcome
        }
        if request.workflow != nil, ref.host == .gitlab {
            outcome.problem("workflow", "A GitLab project has one pipeline, so `workflow` chose nothing: its pipelines are listed.")
        }
        let limit = min(request.limit ?? 10, 50)
        var runs: [RunFacts]
        var timedOut = false
        if watch {
            (runs, timedOut) = try await watchRuns(client, ref, commit: request.commit, workflow: request.workflow, branch: request.branch, limit: limit, awaitFirst: false)
        } else {
            runs = try await client.runs(ref, commit: request.commit, workflow: request.workflow, branch: request.branch, limit: limit)
        }
        outcome.runs = runs
        if let commit = request.commit { outcome.checks = try await client.checks(ref, commit: commit) }
        if runs.isEmpty {
            outcome.note("\(ref.full) has no runs\(request.commit.map { " for \(Self.short($0))" } ?? "").")
            return outcome
        }
        // The newest commit's runs are what a person means by "the run": a push starts one run per workflow, often in the
        // same second, so a failure among them is explained, whichever is newest. Runs of older commits are listed.
        let newest = runs[0].commit
        let latest = newest == nil ? Array(runs.prefix(1)) : runs.filter { $0.commit == newest }
        try await conclude(&outcome, client, ref, runs: latest, timedOut: timedOut, commit: request.commit)
        if runs.count > 1 { outcome.note("\(runs.count) runs listed, newest first.") }
        return outcome
    }

    func secrets(_ request: GitRequest) async throws -> GitOutcome {
        let local = try await openIfAny(request)
        let ref = try await target(request, local: local)
        var outcome = GitOutcome(action: "secrets", host: ref.host, repository: ref.full)
        let names = try await client(ref.host).secrets(ref)
        outcome.secrets = names
        outcome.note("\(ref.full) has \(names.count) secret\(names.count == 1 ? "" : "s")\(names.isEmpty ? "" : ": " + names.joined(separator: ", ")). Names only: a value is never read.")
        return outcome
    }
}
