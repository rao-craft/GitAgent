import Foundation

/// `history`: a pull request's whole record on GitHub, in any state (open, a draft, closed without merge, merged by any
/// method, its head branch or fork deleted, force-pushed), read into a folder outside the project's that the caller
/// names. It fetches the pull request's commits into a bare repository there and writes GitHub's own records beside
/// it, every page, then answers a manifest (`HistoryFacts`): the pull request, the store and its refs, each record with
/// its count and whether it is whole, what could not be fetched or read and why, and how it was read.
///
/// H1 names the pull request (a link, or `number` of the repository named or the folder's remote); H2 checks `into`;
/// H3 reads a kept sign-in; H4 finds who reads (`HistoryProbe`); H5, when no one can, answers the sign-in `login`
/// gives; H6 and H7 read the REST and GraphQL records; H8 fetches the store; H9 reads commits GitHub's git no longer
/// serves; H10 the checks; H11 the merge kind; H12 the rate; H13 moves the records into place.
///
/// PIN: IT LOOKS, IN EVERY PHASE (2026-12-06). Nothing is written in the host's folder (`into` inside it is refused),
/// nothing on GitHub changes, gh's login and git's config are left as they are, and no credential is stored anywhere
/// in `into`. A sign-in it starts for a repository no reader can see changes nothing until the person enters the code
/// at GitHub's page, and it never replaces a login gh already has.
/// PIN: THE LINK'S REPOSITORY NEED NOT BE THE FOLDER'S. Given a link, or `owner` and `name`, nothing in the host's folder
/// is read; only a bare `number` reads the folder's remote.
extension GitRun {
    func history(_ request: GitRequest) async throws -> GitOutcome {
        // H1, H2.
        let named = try await pullNamed(request)
        let into = try historyInto(request)
        // H3: a sign-in still waiting is said again below if nothing can read.
        let kept = signins?.read(.github)
        // H4.
        let client = client(.github)
        let subject = "\(named.ref.full)#\(named.number)"
        let http = HistoryHTTP(runner: runner, limits: limits, subject: subject)
        let probe = HistoryProbe(http: http, runner: runner, limits: limits, ref: named.ref, number: named.number, token: token(GitHost.github.secret.name))
        note("reading \(subject) from GitHub")
        switch try await probe.run(client: client) {
        case .nobody(let nobody):
            return try await historySignin(named: named, into: into, nobody: nobody, kept: kept, client: client)
        case .read(let reader, let pull, let tried):
            return try await historyRead(named: named, into: into, reader: reader, pull: pull, tried: tried, http: http)
        }
    }

    // MARK: H1, H2

    /// The pull request a call names: by its link (whose repository need not be the folder's), or by `number` of the
    /// repository `owner` and `name` name, or of the folder's GitHub remote.
    func pullNamed(_ request: GitRequest) async throws -> (ref: RepoRef, number: Int, link: HistoryLink?) {
        if request.host == .gitlab {
            throw GitError.call("`history` reads GitHub pull requests only, for now, and the call names GitLab. Name a GitHub pull request with `url`.")
        }
        if let url = request.url {
            let link = try PullLink.read(url)
            var owner = request.owner
            var name = request.name
            if let full = request.name, full.contains("/") {
                let parts = full.split(separator: "/").map(String.init)
                owner = owner ?? parts.first
                name = parts.last
            }
            let differs = (request.number.map { $0 != link.number } ?? false) || (owner.map { $0.lowercased() != link.owner.lowercased() } ?? false)
                || (name.map { $0.lowercased() != link.name.lowercased() } ?? false)
            if differs {
                throw GitError.call("`url` names \(link.said), and `owner`/`name`/`number` name \(owner ?? link.owner)/\(name ?? link.name)#\(request.number ?? link.number): give one.")
            }
            return (RepoRef(host: .github, owner: link.owner, name: link.name), link.number, HistoryLink(given: link.given, tail: link.tail, fragment: link.fragment))
        }
        guard let number = request.number else {
            throw GitError.call("Which pull request? Give `url`, or `number` (with `owner` and `name` for a repository that is not the folder's).")
        }
        guard number > 0 else { throw GitError.input("`number` reads \(number): a pull request's number is 1 or more.") }
        // Given owner and name, the folder's remote is never asked.
        let named = request.name?.contains("/") == true || (request.owner != nil && request.name != nil)
        let ref = try await target(request, local: named ? nil : try await openIfAny(request))
        guard ref.host == .github else {
            throw GitError.call("`history` reads GitHub pull requests only, for now, and the folder's remote is on GitLab. Name a GitHub pull request with `url`.")
        }
        guard PullLink.isOwner(ref.owner), PullLink.isName(ref.name) else {
            throw GitError.input("`\(ref.full)` is no GitHub repository's `owner/name`: give the pull request's `url`, or `owner` and `name` as GitHub writes them.")
        }
        return (ref, number, nil)
    }

    /// The folder `history` writes into: `into` as given (absolute), else `history/` in the agent's own folder. Refused
    /// when it is the host's folder or inside it, read through symlinks on both sides.
    func historyInto(_ request: GitRequest) throws -> String {
        let into: String
        if let given = request.into {
            guard given.hasPrefix("/") else { throw GitError.input("`into` reads \(given): give an absolute folder.") }
            into = Self.normalized(given)
        } else if let support, !support.isEmpty {
            into = Self.normalized(support + "/history")
        } else {
            throw GitError.call("`history` writes into a folder outside the project's, and this call gave no `into` and the host gave git no folder of its own. Give `into`.")
        }
        if let directory = request.directory, !directory.isEmpty {
            let folder = Self.resolved(directory)
            let target = Self.resolved(into)
            if target == folder || target.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/") {
                throw GitError.call("`into` is inside the project's folder (\(into)): `history` writes nothing there. Give a folder of your own, such as your support folder.")
            }
        }
        do {
            try FileManager.default.createDirectory(atPath: into, withIntermediateDirectories: true)
        } catch {
            throw GitError.device("`into`, \(into), could not be made: \(error.localizedDescription). Give a folder that can be made.")
        }
        return into
    }

    /// A path with its longest existing prefix resolved through symlinks (`realpath`), the rest joined on as written.
    /// Built as text: Foundation's URLs drop a `/private` they find on a folder that exists and keep it on one that does
    /// not, so two paths of one folder would compare apart.
    static func resolved(_ path: String) -> String {
        var parts = components(path)
        var rest: [String] = []
        while !parts.isEmpty, !FileManager.default.fileExists(atPath: "/" + parts.joined(separator: "/")) {
            rest.insert(parts.removeLast(), at: 0)
        }
        var real = "/" + parts.joined(separator: "/")
        if let pointer = realpath(real, nil) {
            real = String(cString: pointer)
            free(pointer)
        }
        return rest.isEmpty ? real : (real == "/" ? "" : real) + "/" + rest.joined(separator: "/")
    }

    /// An absolute path with `.`, `..` and empty parts taken out, and nothing else changed.
    static func normalized(_ path: String) -> String { "/" + components(path).joined(separator: "/") }

    static func components(_ path: String) -> [String] {
        var parts: [String] = []
        for part in path.split(separator: "/").map(String.init) where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        return parts
    }

    // MARK: H5

    /// No reader could read the pull request, and the repository did not answer either: the sign-in `login` gives,
    /// with the reason. gh missing is gh's own refusal; a token GitHub refused, or a login that cannot see the
    /// repository, asks for GH_TOKEN by name (a web sign-in would replace gh's login); gh signed out with no token
    /// says a sign-in still waiting again, or starts gh's own.
    func historySignin(named: (ref: RepoRef, number: Int, link: HistoryLink?), into: String, nobody: HistoryProbe.Nobody, kept: Signins.Record?,
                       client: any HostClient) async throws -> GitOutcome {
        if nobody.ghMissing { throw client.cli.missing }
        let subject = "\(named.ref.full)#\(named.number)"
        var outcome = GitOutcome(action: "history", host: .github, repository: named.ref.full)
        let refused = nobody.tried.filter { $0.status == 401 }
        let reason: HistoryReason
        if !refused.isEmpty {
            reason = .tokenRefused
        } else if nobody.ghSignedIn || nobody.tokenHeld {
            reason = .privateOrMissing
        } else {
            reason = .signedOut
        }
        outcome.history = HistoryFacts(number: named.number, url: "https://github.com/\(named.ref.full)/pull/\(named.number)", link: named.link, into: into,
                                       access: HistoryAccess(read: false, reason: reason, tried: nobody.tried))
        let readers = nobody.tried.filter { $0.status != nil }.map { attempt -> String in
            switch attempt.as {
            case .gh: return "gh as \(attempt.user ?? "its login")"
            case .token: return "the GH_TOKEN the host holds"
            case .anonymous: return "an anonymous reader"
            }
        }
        switch reason {
        case .tokenRefused:
            let token = refused.contains { $0.as == .token }
            outcome.note("\(subject) could not be read: GitHub refused \(token ? "the GH_TOKEN the host holds" : "gh's own login") (401). Once the person has entered a GH_TOKEN GitHub takes, the same `history` call reads it.")
            ask(&outcome, host: .github, why: token ? "GitHub refused the GH_TOKEN the host holds (401)." : "GitHub refused gh's own login (401).", for: "history")
        case .privateOrMissing:
            outcome.note("\(subject) could not be read: GitHub answers 404 to \(Self.joined(readers)), as it does for a private repository this login cannot see and for one that is not there. Once the person has entered a GH_TOKEN of an account that can see it, the same `history` call reads it.")
            ask(&outcome, host: .github, why: nobody.ghSignedIn
                ? "`gh` is signed in as an account GitHub shows no \(subject) to: a GH_TOKEN of an account that can see it reads it, and `gh`'s own login is left as it is."
                : "The GH_TOKEN the host holds sees no \(subject): one of an account that can see it replaces it.", for: "history")
        case .signedOut:
            outcome.note("\(subject) could not be read: `gh` is not signed in, the host holds no GH_TOKEN, and GitHub answers 404 to an anonymous reader, as it does for a private repository and for one that is not there. Once the person has signed in, the same `history` call reads it.")
            if let kept, runner.alive(kept.pid), kept.live() {
                waiting(&outcome, kept, for: "history")
                return outcome
            }
            if let kept { outcome.note("The sign-in started at \(kept.started) ended without a login: a new one is started.") }
            guard let arguments = client.signin else {
                ask(&outcome, host: .github, why: "`gh` signs in with a token, and the host holds none.", for: "history")
                return outcome
            }
            return try await start(&outcome, client: client, arguments: arguments, for: "history")
        }
        return outcome
    }

    // MARK: H6–H13

    func historyRead(named: (ref: RepoRef, number: Int, link: HistoryLink?), into: String, reader: HistoryReader, pull answer: HistoryAnswer, tried: [HistoryTry],
                     http: HistoryHTTP) async throws -> GitOutcome {
        guard let object = answer.json as? [String: Any] else {
            throw GitError.reach("GitHub answered \(named.ref.full)#\(named.number) with no pull request (\(answer.message)). Try again later.")
        }
        let pull = Read(object)
        // GitHub's own case names every path.
        let full = pull["base"]["repo"]["full_name"].string ?? named.ref.full
        let parts = full.split(separator: "/").map(String.init)
        guard parts.count == 2, PullLink.isOwner(parts[0]), PullLink.isName(parts[1]) else {
            throw GitError.reach("GitHub answered \(full) as the repository of \(named.ref.full)#\(named.number), which is no `owner/name`. Try again later.")
        }
        let ref = RepoRef(host: .github, owner: parts[0], name: parts[1])
        let number = named.number
        guard let facts = Self.pull(pull) else {
            throw GitError.reach("GitHub answered \(full)#\(number) without its head or base commit. Try again later.")
        }
        let records = try HistoryRecords.begin(into: into, owner: ref.owner, name: ref.name, number: number)
        do {
            var read = HistoryRead(http: http, reader: reader, ref: ref, number: number, records: records)
            read.noteRate(answer)
            let base = "repos/\(full)"

            // H6: REST.
            try read.one(.pull, object)
            let commits = try await read.list(.commits, route: "\(base)/pulls/\(number)/commits", total: pull["commits"].int, cap: 250)
            try await read.list(.files, route: "\(base)/pulls/\(number)/files", total: pull["changed_files"].int, cap: 3_000)
            try await read.list(.reviews, route: "\(base)/pulls/\(number)/reviews")
            let reviewComments = try await read.list(.reviewComments, route: "\(base)/pulls/\(number)/comments", total: pull["review_comments"].int)
            try await read.list(.issueComments, route: "\(base)/issues/\(number)/comments", total: pull["comments"].int)

            // H7: GraphQL, or anonymously the REST timeline.
            var pushes: [(sha: String?, role: HistoryFetchRole)] = []
            if reader.reads == .anonymous {
                let events = try await read.list(.timelineRest, route: "\(base)/issues/\(number)/timeline")
                for event in events.map { Read($0) } where event["event"].string == "head_ref_force_pushed" {
                    pushes.append((event["commit_id"].string, .after))
                }
                for name in [HistoryRecordName.header, .timeline, .threads, .edits] {
                    read.unread.append(HistoryUnread(record: name, why: .anonymous))
                }
            } else {
                try await read.header()
                let timeline = try await read.nodes(.timeline, query: HistoryQueries.timeline, key: "timelineItems") ?? []
                try await read.nodes(.threads, query: HistoryQueries.threads, key: "reviewThreads")
                var ids: [String] = []
                for node in timeline.map { Read($0) } {
                    let kind = node["__typename"].string
                    if kind == "HeadRefForcePushedEvent" {
                        pushes.append((node["beforeCommit"]["oid"].string, .before))
                        pushes.append((node["afterCommit"]["oid"].string, .after))
                    }
                    if kind == "IssueComment" || kind == "PullRequestReview", node["lastEditedAt"].string != nil, let id = node["id"].string { ids.append(id) }
                }
                for comment in reviewComments.map { Read($0) } {
                    if let id = comment["node_id"].string, let created = comment["created_at"].string, let updated = comment["updated_at"].string, created != updated {
                        ids.append(id)
                    }
                }
                var seen: Set<String> = []
                try await read.edits(ids.filter { seen.insert($0).inserted })
            }

            // H8: the store.
            let store = HistoryBareRepo(runner: runner, limits: limits, path: URL(fileURLWithPath: into).appendingPathComponent(ref.owner)
                .appendingPathComponent(ref.name + ".git").path, ref: ref, number: number)
            let gh = reader.reads == .anonymous ? nil : runner.locate("gh")
            if reader.reads != .anonymous, gh == nil { throw client(.github).cli.missing }
            note("fetching \(full)#\(number)'s commits into \(store.path)")
            var wanted: [(sha: String?, role: HistoryFetchRole)] = [(facts.base.sha, .baseSha)]
            if let merged = facts.merged { wanted.append((merged.sha, .merge)) }
            wanted += pushes
            let fetch = try await historyFetch(store, base: facts.base.ref, wanted: wanted, reader: reader, gh: gh)

            // H9: what GitHub's git no longer serves, read from REST.
            let unserved = fetch.unfetched.filter { $0.why == .notServed && ($0.as == .before || $0.as == .after) }.compactMap(\.sha)
            var ordered: [String] = []
            for sha in unserved where !ordered.contains(sha) { ordered.append(sha) }
            let answered = try await read.unserved(ordered, store: store)

            // H10: checks of every commit the pull request had, and every pushed head that has a commit.
            var shas = Set(commits.compactMap { Read($0)["sha"].string })
            for push in pushes {
                guard let sha = push.sha else { continue }
                if fetch.fetched.contains(where: { $0.sha == sha }) || answered.contains(sha) { shas.insert(sha) }
            }
            try await read.checks(shas.filter(HistoryBareRepo.isSha).sorted())

            // H11: how it was merged.
            var landed = facts
            if let merged = facts.merged {
                let kind = try await HistoryMerge(store: store).kind(merge: merged.sha, head: fetch.head ?? facts.head.sha, base: facts.base.sha)
                landed.merged = HistoryMerged(sha: merged.sha, at: merged.at, by: merged.by, kind: kind)
            }

            // H12, H13.
            try records.commit()
            let manifest = read.manifest
            var outcome = GitOutcome(action: "history", host: .github, repository: full)
            outcome.history = HistoryFacts(number: number, url: "https://github.com/\(full)/pull/\(number)", link: named.link, into: into,
                                           access: HistoryAccess(read: true, as: reader.reads, user: reader.user, visibility: Self.visibility(pull), tried: tried),
                                           pull: landed,
                                           store: HistoryStore(path: store.path, head: store.head, base: fetch.baseFetched ? store.base : nil, seen: store.seen),
                                           records: manifest, fetched: fetch.fetched, unfetched: fetch.unfetched, unread: read.unread,
                                           rate: read.rate.core == nil && read.rate.graphql == nil ? nil : read.rate)
            let unique = Set(fetch.fetched.map(\.sha)).count
            let missing = Set(fetch.unfetched.compactMap(\.sha)).count
            outcome.note("Read \(full)#\(number) (\(Self.said(landed))) \(reader.said): \(manifest.count) records, \(unique) commit\(unique == 1 ? "" : "s") fetched\(missing == 0 ? "" : ", \(missing) not served by GitHub").")
            if reader.reads == .anonymous {
                outcome.note("Read with no login: GitHub's GraphQL API answers no anonymous caller, so `header`, `timeline`, `threads` and `edits` are in `unread`; `rate.core` says how many requests are left this hour.")
            }
            for record in manifest where !record.complete {
                outcome.problem("history", "\(record.name.file) holds \(record.count)\(record.total.map { " of \($0)" } ?? "") items\(record.cap.map { ": GitHub lists at most \($0)" } ?? ""), so it is not whole.")
            }
            return outcome
        } catch {
            records.discard()
            throw error
        }
    }

    /// H8: the store made when absent, the head and the base branch fetched by name (the base alone dropped when its
    /// branch is gone), then every other commit by its sha, each one the store already has kept under `seen/`.
    func historyFetch(_ store: HistoryBareRepo, base: String, wanted: [(sha: String?, role: HistoryFetchRole)], reader: HistoryReader,
                      gh: String?) async throws -> (fetched: [HistoryFetch], unfetched: [HistoryUnfetched], head: String?, baseFetched: Bool) {
        try await store.prepare()
        let head = "+refs/pull/\(store.number)/head:\(store.head)"
        var refspecs = [head, "+refs/heads/\(base):\(store.base)"]
        var result = try await store.fetch(refspecs, as: reader, gh: gh)
        var baseFetched = result.ok
        if !result.ok, result.said.contains("couldn't find remote ref refs/heads/\(base)") {
            // The base branch was deleted: its commit is read by sha below.
            refspecs = [head]
            result = try await store.fetch(refspecs, as: reader, gh: gh)
            baseFetched = false
            try await store.forget(store.base)
        }
        guard result.ok else {
            throw GitError.reach("`git fetch` of \(HistoryBareRepo.what(refspecs)) from \(store.remote) failed (\(result.tail(1))). Try again when the network answers.")
        }
        var fetched: [HistoryFetch] = []
        let headSha = try await store.resolve(store.head)
        if let headSha { fetched.append(HistoryFetch(sha: headSha, as: .head, ref: store.head)) }
        if baseFetched, let sha = try await store.resolve(store.base) { fetched.append(HistoryFetch(sha: sha, as: .base, ref: store.base)) }

        var unfetched: [HistoryUnfetched] = []
        var refused: [String: String] = [:]
        for want in wanted {
            guard let sha = want.sha, HistoryBareRepo.isSha(sha) else {
                unfetched.append(HistoryUnfetched(as: want.role, why: .noSha))
                continue
            }
            if fetched.contains(where: { $0.sha == sha && $0.as == want.role }) || unfetched.contains(where: { $0.sha == sha && $0.as == want.role }) { continue }
            if let said = refused[sha] {
                unfetched.append(HistoryUnfetched(sha: sha, as: want.role, why: .notServed, said: said))
                continue
            }
            if try await store.has(sha) {
                try await store.keep(sha)
                fetched.append(HistoryFetch(sha: sha, as: want.role, ref: store.seen(sha)))
                continue
            }
            let got = try await store.fetch(["\(sha):\(store.seen(sha))"], as: reader, gh: gh)
            if got.ok {
                fetched.append(HistoryFetch(sha: sha, as: want.role, ref: store.seen(sha)))
            } else if HistoryBareRepo.notServed(got) {
                refused[sha] = got.tail(1)
                unfetched.append(HistoryUnfetched(sha: sha, as: want.role, why: .notServed, said: got.tail(1)))
            } else {
                throw GitError.reach("`git fetch` of \(sha) from \(store.remote) failed (\(got.tail(1))). Try again when the network answers.")
            }
        }
        return (fetched, unfetched, headSha, baseFetched)
    }

    /// The pull request as its REST record says it; nil when it carries no head or base commit.
    static func pull(_ pull: Read) -> HistoryPull? {
        guard let headSha = pull["head"]["sha"].string, let baseSha = pull["base"]["sha"].string else { return nil }
        let merged = pull["merged"].bool == true || pull["merged_at"].string != nil
        let state: HistoryState = merged ? .merged : (pull["draft"].bool == true && pull["state"].string == "open" ? .draft : (pull["state"].string == "closed" ? .closed : .open))
        return HistoryPull(title: pull["title"].string ?? "", state: state, author: pull["user"]["login"].string,
                           created: pull["created_at"].string ?? "", updated: pull["updated_at"].string ?? "",
                           head: HistoryHead(ref: pull["head"]["ref"].string ?? "", sha: headSha, repository: pull["head"]["repo"]["full_name"].string),
                           base: HistoryBase(ref: pull["base"]["ref"].string ?? "", sha: baseSha),
                           merged: merged ? pull["merge_commit_sha"].string.map { HistoryMerged(sha: $0, at: pull["merged_at"].string ?? "", by: pull["merged_by"]["login"].string, kind: .unknown) } : nil,
                           closed: !merged && pull["state"].string == "closed" ? pull["closed_at"].string.map(HistoryClosed.init) : nil)
    }

    /// Who can see the repository, as its REST record says: `visibility`, else `private`.
    static func visibility(_ pull: Read) -> GitVisibility? {
        let repo = pull["base"]["repo"]
        return GitVisibility(reading: repo["visibility"].string) ?? repo["private"].bool.map { $0 ? .private : .public }
    }

    /// A pull request's state, as a note says it.
    static func said(_ pull: HistoryPull) -> String {
        switch pull.state {
        case .open: return "open"
        case .draft: return "a draft"
        case .closed: return "closed without merge"
        case .merged:
            switch pull.merged?.kind ?? .unknown {
            case .merge: return "merged with a merge commit"
            case .squash: return "merged by squash"
            case .rebase: return "merged by rebase"
            case .unknown: return "merged, how not readable from the store"
            }
        }
    }

    /// Names joined as a sentence: "a, b and c".
    static func joined(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "no reader" }
        return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
}
