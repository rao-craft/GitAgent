import Foundation

/// The actions that put the folder's work on a host: create, push, tag, release.
extension GitRun {
    // MARK: create

    func create(_ request: GitRequest) async throws -> GitOutcome {
        var outcome = GitOutcome(action: "create")
        let local = try await open(request)
        guard try await local.head() != nil else {
            throw GitError.call("The folder has no commit yet, so there is nothing to put in a new repository. Commit first, then call `create`.")
        }
        let address = try await local.address()
        var origin: RepoRef?
        if let address {
            guard let found = RepoRef(remote: address) else {
                throw GitError.call("The folder already has a remote, \(address), which is neither GitHub nor GitLab. `mirror` copies the repository to one of them and leaves that remote as it is.")
            }
            if let owner = request.owner, owner.lowercased() != found.owner.lowercased() {
                throw GitError.call("The folder's remote already names \(found.full), not something under \(owner). Leave `owner` out to make \(found.full), or `mirror` to copy it elsewhere.")
            }
            origin = found
        }

        let ref: RepoRef
        let why: String
        if let origin {
            ref = origin
            why = "the folder's own remote names it"
        } else {
            let decision = try await decide(request, directory: local.directory, origin: nil)
            let name = request.name ?? URL(fileURLWithPath: local.directory).lastPathComponent
            guard name.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
                throw GitError.input("A repository's name is letters, digits, dots, dashes and underscores, and \"\(name)\" is not. Give one in `name`.")
            }
            ref = RepoRef(host: decision.host, owner: decision.owner, name: name)
            why = decision.why
            // The call's owner wins; when the folder's own routing names another, the answer says so.
            if request.owner != nil {
                let near = routes?.near(local.directory) ?? (own: [], beside: [])
                if let nearer = try? OwnerRouting.local(OwnerRouting.Facts(host: request.host, own: near.own, beside: near.beside,
                                                                           siblings: Siblings.read(beside: local.directory))),
                   nearer.owner.lowercased() != decision.owner.lowercased() {
                    outcome.note("The call named \(decision.owner), and \(nearer.why): this folder's work goes to \(nearer.owner) by everything else here.")
                }
            }
        }
        outcome.host = ref.host
        outcome.repository = ref.full
        let client = client(ref.host)

        // The owner is one this login can create under: said before anything is made, with the owners it has.
        let account = try await client.account()
        guard account.all.contains(where: { $0.lowercased() == ref.owner.lowercased() || ref.owner.lowercased().hasPrefix($0.lowercased() + "/") }) else {
            throw GitError.call("\(account.user ?? "This login") cannot create under \(ref.owner) on \(ref.host.title): its owners are \(account.all.joined(separator: ", ")). Say one of them with `owner`.")
        }
        if let existing = try await client.repo(ref) {
            if origin != nil {
                throw GitError.call("\(ref.full) is already on \(ref.host.title) (\(existing.visibility?.rawValue ?? "unknown")) and is this folder's remote: there is nothing to create. The step is `push`.")
            }
            throw GitError.call("\(ref.full) is taken: \(ref.host.title) already has it (\(existing.visibility?.rawValue ?? "unknown")), and it is not this folder's remote. Give another `name`; or, if it is this project's, add it as the remote (`git remote add origin \(ref.address(.https))`) and call `push`.")
        }

        // Private unless the call says public: a repository is never made public by default.
        let visibility = request.visibility ?? (request.isPublic == true ? .public : .private)
        outcome.want("repository", ref.full)
        note("creating \(ref.full) on \(ref.host.title), \(visibility.rawValue)")
        let remoteMade = try await client.create(ref, visibility: visibility, description: request.description, homepage: request.homepage,
                                                 directory: origin == nil ? local.directory : nil)
        guard let made = try await client.repo(ref), made.visibility == visibility else {
            throw GitError.reach("`\(ref.host.tool)` said it created \(ref.full), and reading it back did not show a \(visibility.rawValue) repository of that name. It is not said to be done: look at \(ref.host.title), then call again.")
        }
        outcome.remote = made
        outcome.done("repository", ref.full, .created, checked: "`\(Self.view(ref))` answered it, \(visibility.rawValue)")
        if request.homepage != nil, ref.host == .gitlab { outcome.problem("settings", "GitLab keeps no homepage for a project: `homepage` was not set.") }
        if origin == nil, !remoteMade {
            let added = try await local.git("remote", "add", "origin", ref.address(try await client.scheme()))
            guard added.ok else { throw GitError.call("\(ref.full) was created, and the folder's remote could not be added: \(added.tail(2)).") }
        }

        // The push is the agent's own, so a push that is refused is read for what it is. The repository stands either
        // way, and the answer says which half is done.
        do {
            try await pushBranch(&outcome, local: local, ref: ref, request: GitRequest(ask: request.ask, directory: request.directory))
            keep(&outcome, folder: local.directory, ref)
            outcome.notes.insert("Created \(ref.full) on \(ref.host.title), \(visibility.rawValue), and pushed \((try await local.branch()) ?? "the branch"): \(why).", at: 0)
        } catch let error as GitError {
            outcome.problem(error.kind.rawValue, "\(ref.full) was created, and the push did not go. \(error.description) Then call `push`: the repository is already there.")
            outcome.notes.insert("Created \(ref.full) on \(ref.host.title), \(visibility.rawValue): \(why). Nothing is in it yet.", at: 0)
        }
        return outcome
    }

    static func view(_ ref: RepoRef) -> String {
        ref.host == .github ? "gh repo view \(ref.full) --json visibility" : "glab api projects/\(GitLabClient.encoded(ref.full))"
    }

    // MARK: push

    func push(_ request: GitRequest) async throws -> GitOutcome {
        var outcome = GitOutcome(action: "push")
        let local = try await open(request)
        let (ref, _) = try await origin(local, for: "push")
        outcome.host = ref.host
        outcome.repository = ref.full
        try await pushBranch(&outcome, local: local, ref: ref, request: request)
        keep(&outcome, folder: local.directory, ref)
        return outcome
    }

    /// Pushes the branch the folder is on to `origin`, and reads the remote's head back against the local head.
    ///
    /// PIN: THE BRANCH THE FOLDER IS ON. No branch is made and none is chosen: a call that names another branch is
    /// refused. A forced push is `--force-with-lease`, always, and only when the person's own words say force.
    func pushBranch(_ outcome: inout GitOutcome, local: LocalRepo, ref: RepoRef, request: GitRequest) async throws {
        guard let branch = try await local.branch() else {
            throw GitError.call("No branch is checked out (the head is detached), and a push goes to the branch the folder is on. Check out a branch and call again.")
        }
        if let asked = request.branch, asked != branch {
            throw GitError.call("The folder is on \(branch), and a push goes to the branch the folder is on. Leave `branch` out to push \(branch), or check out \(asked) first. A new branch is made only when the person asked for one.")
        }
        guard let head = try await local.head() else {
            throw GitError.call("The folder has no commit yet: there is nothing to push. Commit first.")
        }
        let name = "\(ref.full)@\(branch)"
        outcome.want("push", name)
        let force = request.force == true
        if force, !PersonWords(request.ask).saysForce {
            throw GitError.call("A forced push overwrites what the remote has, so it needs the person's own word: \"force\" is not in what they asked. Ask them; never force on your own.")
        }
        let reading = "git ls-remote origin refs/heads/\(branch)"
        let before = try await local.remoteRef("refs/heads/\(branch)", host: ref.host)
        if before == head {
            outcome.done("push", name, .unchanged, checked: "`\(reading)` answered \(Self.short(head)), the local head: there was nothing to send")
            outcome.note("\(branch) is already on \(ref.full) at \(Self.short(head)): nothing was pushed.")
        } else {
            var arguments = ["push"]
            if force { arguments.append("--force-with-lease") }
            if try await local.upstream(of: branch) == nil { arguments.append("-u") }
            arguments += ["origin", branch]
            note("pushing \(branch) to \(ref.full)")
            let result = try await local.git(arguments, seconds: limits.push)
            guard result.ok else {
                throw PushFailure.read(result, host: ref.host, remote: ref.full, doing: "The push of \(branch) to \(ref.full)")
            }
            let after = try await local.remoteRef("refs/heads/\(branch)", host: ref.host)
            guard after == head else {
                throw GitError.reach("The push of \(branch) exited clean, and the remote's \(branch) reads \(after.map(Self.short) ?? "nothing") where the local head is \(Self.short(head)). It is not said to be done: look at \(ref.full), then call again.")
            }
            outcome.done("push", name, before == nil ? .created : .updated, checked: "`\(reading)` answered \(Self.short(head)), the local head")
            outcome.note("Pushed \(branch) to \(ref.full)\(force ? ", forced with a lease" : ""): the remote's head is \(Self.short(head)), the local head.")
        }
        let uncommitted = try await local.uncommitted()
        if uncommitted > 0 {
            outcome.problem("uncommitted", "\(uncommitted) changed file\(uncommitted == 1 ? " is" : "s are") not committed: the remote has the commits, not \(uncommitted == 1 ? "it" : "them").")
        }
    }

    // MARK: tag

    func tag(_ request: GitRequest) async throws -> GitOutcome {
        var outcome = GitOutcome(action: "tag")
        let local = try await open(request)
        let (ref, _) = try await origin(local, for: "tag")
        outcome.host = ref.host
        outcome.repository = ref.full
        _ = try await tagged(&outcome, local: local, ref: ref, request: request)
        if let script = ReleaseScript.find(in: local.directory) {
            outcome.problem("release-script", "This repository releases through its own \(script): a tag made by hand may not be what it expects. For a release, run it.")
        }
        return outcome
    }

    /// Makes the tag on the head commit and pushes it, by the repository's own convention, and reads it back.
    /// Answers the name the tag was given.
    ///
    /// PIN: A TAG THAT IS OUT IS NOT MOVED. Only a name the repository itself moves (a `latest`, a version with
    /// numbered builds beside it) moves, with a lease on what it named. Where the repository numbers a taken name the
    /// next number is used; anywhere else a taken name is refused, with the next ones.
    func tagged(_ outcome: inout GitOutcome, local: LocalRepo, ref: RepoRef, request: GitRequest) async throws -> String {
        let here = try await local.tags()
        let there = try await local.remoteRefs("refs/tags/", host: ref.host)
        var all = here
        for index in all.indices { all[index].remote = there[all[index].name]?.commit }
        let known = Set(here.map(\.name))
        for (name, found) in there where !known.contains(name) { all.append(TagFacts(name: name, remote: found.commit, annotated: found.commit != found.object)) }
        let convention = TagConvention.read(all)
        outcome.convention = convention
        let next = convention.next.isEmpty ? "" : " The next would be \(convention.next.prefix(3).joined(separator: " or "))."
        guard let asked = request.tag, !asked.isEmpty else {
            throw GitError.call("Which tag? Say it with `tag`. Here: \(convention.said).\(next)")
        }
        guard asked.range(of: #"^[A-Za-z0-9][A-Za-z0-9._/+-]*$"#, options: .regularExpression) != nil, !asked.contains("..") else {
            throw GitError.input("\"\(asked)\" is not a name a tag can have. Give one like \(convention.next.first ?? "v0.1.0") in `tag`.")
        }
        guard let head = try await local.head() else { throw GitError.call("The folder has no commit yet: there is nothing to tag. Commit first.") }
        var name = asked
        let message = request.title ?? asked
        let reading = "git ls-remote origin refs/tags/"

        if let out = there[asked] {
            if out.commit == head {
                outcome.want("tag", asked)
                outcome.done("tag", asked, .unchanged, checked: "`\(reading)\(asked)` answered \(Self.short(head)), the head commit")
                outcome.note("\(asked) is already on \(ref.full) at \(Self.short(head)).")
                return asked
            }
            if convention.floating.contains(asked) {
                // A name this repository moves: moved to the head, with a lease on what it named, so a move made
                // elsewhere in between is not thrown away.
                outcome.want("tag", asked)
                try await makeTag(local, asked, message: message, annotated: convention.annotated, force: true)
                let pushed = try await local.git(["push", "origin", "refs/tags/\(asked)", "--force-with-lease=refs/tags/\(asked):\(out.object)"], seconds: limits.push)
                guard pushed.ok else { throw PushFailure.read(pushed, host: ref.host, remote: ref.full, doing: "Moving the tag \(asked)") }
                guard try await local.remoteRef("refs/tags/\(asked)", host: ref.host) == head else {
                    throw GitError.reach("The tag \(asked) was pushed, and the remote does not read it at \(Self.short(head)). It is not said to be done: look at \(ref.full), then call again.")
                }
                outcome.done("tag", asked, .updated, checked: "`\(reading)\(asked)` answered \(Self.short(head)), the head commit; it named \(Self.short(out.commit))")
                outcome.note("Moved \(asked) to \(Self.short(head)): this repository moves it with each release.\(convention.numbered ? next : "")")
                return asked
            }
            guard convention.numbered else {
                throw GitError.call("The tag \(asked) is taken: on \(ref.full) it names \(Self.short(out.commit)), and the head is \(Self.short(head)). A tag that is out is not moved. Give the next one in `tag`.\(next)")
            }
            // This repository numbers a taken name: the next number after the ones it has.
            let base = TagConvention.build(of: asked)?.base ?? asked
            let taken = Set(there.keys).union(known)
            var number = (taken.compactMap { TagConvention.build(of: $0) }.filter { $0.base == base }.map(\.number).max() ?? 1) + 1
            while taken.contains("\(base)-\(number)") { number += 1 }
            name = "\(base)-\(number)"
            outcome.note("\(asked) is taken (it names \(Self.short(out.commit))), and this repository numbers a taken name: the tag is \(name).")
        }

        outcome.want("tag", name)
        if let mine = here.first(where: { $0.name == name }) {
            guard mine.commit == head else {
                throw GitError.call("The folder already has a tag \(name) on \(mine.commit.map(Self.short) ?? "another commit"), never pushed, and the head is \(Self.short(head)). Delete it (`git tag -d \(name)`) or give another `tag`.")
            }
        } else {
            try await makeTag(local, name, message: request.title ?? name, annotated: convention.annotated, force: false)
        }
        let pushed = try await local.git(["push", "origin", "refs/tags/\(name)"], seconds: limits.push)
        guard pushed.ok else { throw PushFailure.read(pushed, host: ref.host, remote: ref.full, doing: "The push of the tag \(name)") }
        guard try await local.remoteRef("refs/tags/\(name)", host: ref.host) == head else {
            throw GitError.reach("The tag \(name) was pushed, and the remote does not read it at \(Self.short(head)). It is not said to be done: look at \(ref.full), then call again.")
        }
        outcome.done("tag", name, .created, checked: "`\(reading)\(name)` answered \(Self.short(head)), the head commit")
        outcome.note("Tagged \(Self.short(head)) as \(name) (\(convention.annotated ? "annotated" : "lightweight"), as this repository's tags are) and pushed it.")
        return name
    }

    func makeTag(_ local: LocalRepo, _ name: String, message: String, annotated: Bool, force: Bool) async throws {
        var arguments = ["tag"]
        if annotated { arguments += ["-a"] }
        if force { arguments += ["-f"] }
        arguments.append(name)
        if annotated { arguments += ["-m", message] }
        let made = try await local.git(arguments)
        guard made.ok else { throw GitError.call("The tag \(name) could not be made, and git said: \(made.tail(2)). Fix what it names and call again.") }
    }

    // MARK: release

    func release(_ request: GitRequest) async throws -> GitOutcome {
        var outcome = GitOutcome(action: "release")
        let local = try await open(request)
        let (ref, _) = try await origin(local, for: "release")
        outcome.host = ref.host
        outcome.repository = ref.full
        // A repository with a release script of its own is released through it: told so, and nothing is tagged.
        if let script = ReleaseScript.find(in: local.directory) {
            throw GitError.call("This repository releases through its own \(script): run that, which tags, builds and publishes the way this project expects. Nothing was tagged or released by hand.")
        }
        guard let asked = request.tag, !asked.isEmpty else {
            let convention = TagConvention.read(try await local.tags())
            throw GitError.call("Which tag is released? Say it with `tag`. Here: \(convention.said).\(convention.next.isEmpty ? "" : " The next would be \(convention.next.prefix(3).joined(separator: " or ")).")")
        }
        let files = try request.files.map { try Self.file($0, under: local.directory, field: "files") }
        let notesFile = try request.notes.map { try Self.file($0, under: local.directory, field: "notes") }
        let client = client(ref.host)

        // The tag is on the remote before the release is made from it: made here, and read back, when it is not.
        var tag = asked
        if try await local.remoteRef("refs/tags/\(asked)", host: ref.host) == nil {
            tag = try await tagged(&outcome, local: local, ref: ref, request: request)
        }
        outcome.want("release", tag)
        let names = files.map { URL(fileURLWithPath: $0).lastPathComponent }
        for name in names { outcome.want("asset", name) }

        let before = try await client.release(ref, tag: tag)
        note("\(before == nil ? "creating" : "updating") the release \(tag) on \(ref.full)")
        if before == nil {
            try await client.createRelease(ref, tag: tag, title: request.title, notes: request.body, notesFile: notesFile, files: files, directory: local.directory)
        } else {
            try await client.updateRelease(ref, tag: tag, title: request.title, notes: request.body, notesFile: notesFile, files: files, directory: local.directory)
        }
        guard let now = try await client.release(ref, tag: tag) else {
            throw GitError.reach("`\(ref.host.tool)` said the release \(tag) was made, and reading it back found none. It is not said to be done: look at \(ref.full), then call again.")
        }
        outcome.release = now
        outcome.done("release", tag, before == nil ? .created : .updated, checked: "`\(ref.host.tool)` read the release \(tag) back\(now.name.map { ", titled \($0)" } ?? "")")
        for (path, name) in zip(files, names) {
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.intValue
            guard let asset = now.assets?.first(where: { $0.name == name }) else {
                outcome.problem("asset", "\(name) is not among the release's files when read back: upload it again with `release` and the same `tag`.")
                continue
            }
            if let there = asset.size, let size, there != size {
                outcome.problem("asset", "\(name) is on the release at \(there) bytes, and the file here is \(size): upload it again with `release` and the same `tag`.")
                continue
            }
            let had = before?.assets?.contains { $0.name == name } ?? false
            outcome.done("asset", name, had ? .updated : .created, checked: "the release lists \(name)\(asset.size.map { ", \($0) bytes, the file's size" } ?? "")")
        }
        outcome.notes.insert("\(before == nil ? "Released" : "Updated the release") \(tag) on \(ref.full)\(names.isEmpty ? "" : " with \(names.joined(separator: ", "))")\(now.url.map { ": \($0)" } ?? ".")", at: 0)
        return outcome
    }
}
