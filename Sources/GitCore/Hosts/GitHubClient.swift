import Foundation

/// GitHub, through `gh`. Every read asks for JSON by field (`--json`), so what is parsed is what `gh` documents, not
/// a table meant for a terminal.
struct GitHubClient: HostClient {
    let cli: HostCLI

    static let repoFields = "nameWithOwner,visibility,description,url,defaultBranchRef,homepageUrl,repositoryTopics,isArchived,isFork,isEmpty,pushedAt"
    static let runFields = "databaseId,workflowName,displayTitle,status,conclusion,headBranch,headSha,event,createdAt,url"
    static let pullFields = "number,title,state,headRefName,baseRefName,url,isDraft"

    var loginStatus: [String] { ["auth", "status", "--active", "--hostname", host.site] }
    /// PIN: `--web` WITH NO TERMINAL PRINTS THE PAGE INSTEAD OF OPENING IT (gh's source, read 2026-12-06; not yet run
    /// against a real account): it writes "First copy your one-time code: …" and "Open this URL to continue in your web
    /// browser: …", then waits for the person, up to the code's 15 minutes. Both flags are in the help recorded from
    /// gh 2.103.3.
    /// PIN: NO `--git-protocol` (gh's source, read 2026-12-06). With no terminal gh asks nothing without it, and given,
    /// it writes the host's `git_protocol` over the person's own (an ssh setting turned to https).
    var signin: [String]? { ["auth", "login", "--web", "--hostname", host.site] }
    var tokenLogin: [String] { ["auth", "login", "--hostname", host.site, "--with-token"] }
    /// PIN: WITH NO TERMINAL, `gh auth login` LEAVES GIT AS IT WAS (gh's source, read 2026-12-06). Its "Authenticate
    /// Git with your GitHub credentials?" step runs only when it can prompt, so a push over https after a login this
    /// agent made has no credential until `gh auth setup-git` makes gh git's helper for the host.
    var gitSetup: [String]? { ["auth", "setup-git", "--hostname", host.site] }

    func account() async throws -> OwnerFacts {
        let user = try await cli.call(["api", "user", "--jq", ".login"])
        guard user.ok, !user.text.isEmpty else { throw cli.failure(user, doing: "Reading who `gh` is signed in as") }
        let orgs = try await cli.call(["api", "user/orgs", "--paginate", "--jq", ".[].login"])
        guard orgs.ok else { throw cli.failure(orgs, doing: "Reading the organizations of \(user.text)") }
        return OwnerFacts(host: .github, signedIn: true, user: user.text, orgs: orgs.out.split(separator: "\n").map(String.init).filter { !$0.isEmpty })
    }

    func repo(_ ref: RepoRef) async throws -> RepoFacts? {
        let result = try await cli.call(["repo", "view", ref.full, "--json", Self.repoFields])
        guard result.ok else {
            if HostCLI.notFound(result) { return nil }
            throw cli.failure(result, doing: "Reading \(ref.full)")
        }
        return Self.repo(Read(text: result.out))
    }

    static func repo(_ read: Read) -> RepoFacts? {
        guard let full = read["nameWithOwner"].string else { return nil }
        return RepoFacts(repository: full, host: .github, visibility: GitVisibility(reading: read["visibility"].string),
                         description: read["description"].words, url: read["url"].words, defaultBranch: read["defaultBranchRef"]["name"].words,
                         homepage: read["homepageUrl"].words, topics: read["repositoryTopics"].exists ? read["repositoryTopics"].list.compactMap { $0["name"].string } : nil,
                         archived: read["isArchived"].bool, fork: read["isFork"].bool, empty: read["isEmpty"].bool, pushedAt: read["pushedAt"].words)
    }

    func repos(owner: String, user: String?, limit: Int) async throws -> [RepoFacts] {
        let result = try await cli.call(["repo", "list", owner, "--limit", String(limit), "--json", "nameWithOwner,visibility,description,pushedAt,isArchived,isFork"])
        guard result.ok else { throw cli.failure(result, doing: "Listing the repositories of \(owner)") }
        return Read(text: result.out).list.compactMap(Self.repo)
    }

    func create(_ ref: RepoRef, visibility: GitVisibility, description: String?, homepage: String?, directory: String?) async throws -> Bool {
        var arguments = ["repo", "create", ref.full, "--" + visibility.rawValue]
        if let description, !description.isEmpty { arguments += ["--description", description] }
        if let homepage, !homepage.isEmpty { arguments += ["--homepage", homepage] }
        // With a folder, `gh` also makes the remote. It is not asked to push: the push is the agent's own, so a push
        // that is refused is read as one.
        if directory != nil { arguments += ["--source", ".", "--remote", "origin"] }
        let result = try await cli.call(arguments, in: directory)
        guard result.ok else {
            if result.said.lowercased().contains("name already exists") {
                throw GitError.call("\(ref.full) is taken: GitHub already has a repository of that name. Give another `name`.")
            }
            throw cli.failure(result, doing: "Creating \(ref.full)")
        }
        return directory != nil
    }

    func checks(_ ref: RepoRef, commit: String) async throws -> [CheckFacts] {
        let runs = try await cli.call(["api", "repos/\(ref.full)/commits/\(commit)/check-runs"])
        guard runs.ok else {
            if HostCLI.notFound(runs) { return [] }
            throw cli.failure(runs, doing: "Reading the checks of \(commit.prefix(7))")
        }
        var found = Read(text: runs.out)["check_runs"].list.compactMap { item -> CheckFacts? in
            guard let name = item["name"].string else { return nil }
            return CheckFacts(name: name, status: item["status"].string ?? "queued", conclusion: item["conclusion"].words, url: item["html_url"].words)
        }
        // What another service reported on the commit, beside the workflows' own jobs.
        let statuses = try await cli.call(["api", "repos/\(ref.full)/commits/\(commit)/status"])
        if statuses.ok {
            for item in Read(text: statuses.out)["statuses"].list {
                guard let name = item["context"].string, let state = item["state"].string else { continue }
                let done = state != "pending"
                found.append(CheckFacts(name: name, status: done ? "completed" : "in_progress", conclusion: done ? (state == "error" ? "failure" : state) : nil, url: item["target_url"].words))
            }
        }
        return found
    }

    func runs(_ ref: RepoRef, commit: String?, workflow: String?, branch: String?, limit: Int) async throws -> [RunFacts] {
        var arguments = ["run", "list", "-R", ref.full, "--limit", String(limit), "--json", Self.runFields]
        if let commit { arguments += ["--commit", commit] }
        if let workflow { arguments += ["--workflow", workflow] }
        if let branch { arguments += ["--branch", branch] }
        let result = try await cli.call(arguments)
        guard result.ok else { throw cli.failure(result, doing: "Listing the runs of \(ref.full)") }
        return Read(text: result.out).list.compactMap(Self.run)
    }

    func run(_ ref: RepoRef, id: Int) async throws -> RunFacts? {
        let result = try await cli.call(["run", "view", String(id), "-R", ref.full, "--json", Self.runFields + ",jobs"])
        guard result.ok else {
            if HostCLI.notFound(result) { return nil }
            throw cli.failure(result, doing: "Reading run \(id)")
        }
        return Self.run(Read(text: result.out))
    }

    static func run(_ read: Read) -> RunFacts? {
        guard let id = read["databaseId"].int else { return nil }
        let jobs: [RunFacts.Job]? = read["jobs"].exists ? read["jobs"].list.map { job in
            let failed = job["steps"].list.filter { $0["conclusion"].string == "failure" }.compactMap { $0["name"].string }
            return RunFacts.Job(id: job["databaseId"].int, name: job["name"].string ?? "job", status: job["status"].string ?? "queued",
                                conclusion: job["conclusion"].words, failedSteps: failed.isEmpty ? nil : failed)
        } : nil
        return RunFacts(id: id, workflow: read["workflowName"].words, title: read["displayTitle"].words, status: read["status"].string ?? "queued",
                        conclusion: read["conclusion"].words, branch: read["headBranch"].words, commit: read["headSha"].words,
                        event: read["event"].words, createdAt: read["createdAt"].words, url: read["url"].words, jobs: jobs)
    }

    func failedLog(_ ref: RepoRef, run: RunFacts) async throws -> String {
        let result = try await cli.call(["run", "view", String(run.id), "-R", ref.full, "--log-failed"])
        guard result.ok else { throw cli.failure(result, doing: "Reading the failed log of run \(run.id)") }
        return result.out
    }

    func pulls(_ ref: RepoRef, head: String?, limit: Int) async throws -> [PullFacts] {
        var arguments = ["pr", "list", "-R", ref.full, "--state", "open", "--limit", String(limit), "--json", Self.pullFields]
        if let head { arguments += ["--head", head] }
        let result = try await cli.call(arguments)
        guard result.ok else { throw cli.failure(result, doing: "Listing the pull requests of \(ref.full)") }
        return Read(text: result.out).list.compactMap(Self.pull)
    }

    func pull(_ ref: RepoRef, number: Int) async throws -> PullFacts? {
        let result = try await cli.call(["pr", "view", String(number), "-R", ref.full, "--json", Self.pullFields + ",body,files,headRefOid,commits"])
        guard result.ok else {
            if HostCLI.notFound(result) || result.said.lowercased().contains("could not resolve to a pullrequest") { return nil }
            throw cli.failure(result, doing: "Reading pull request #\(number)")
        }
        return Self.pull(Read(text: result.out))
    }

    static func pull(_ read: Read) -> PullFacts? {
        guard let number = read["number"].int else { return nil }
        return PullFacts(number: number, title: read["title"].string ?? "", state: (read["state"].string ?? "open").lowercased(),
                         head: read["headRefName"].string ?? "", base: read["baseRefName"].string ?? "", url: read["url"].words,
                         draft: read["isDraft"].bool, body: read["body"].string,
                         files: read["files"].exists ? read["files"].list.compactMap { $0["path"].string } : nil,
                         commit: read["headRefOid"].words, commits: read["commits"].exists ? read["commits"].list.count : nil)
    }

    func openPull(_ ref: RepoRef, head: String, base: String, title: String, body: String?, bodyFile: String?, directory: String?) async throws -> Int {
        var arguments = ["pr", "create", "-R", ref.full, "--base", base, "--head", head, "--title", title]
        arguments += bodyFile.map { ["--body-file", $0] } ?? ["--body", body ?? ""]
        let result = try await cli.call(arguments, in: directory)
        // `gh` prints the pull request's address: its last part is the number.
        guard result.ok, let number = result.text.split(separator: "\n").last.flatMap({ Int($0.split(separator: "/").last ?? "") }) else {
            throw cli.failure(result, doing: "Opening a pull request from \(head) into \(base)")
        }
        return number
    }

    func updatePull(_ ref: RepoRef, number: Int, title: String?, body: String?, bodyFile: String?, base: String?, directory: String?) async throws {
        var arguments = ["pr", "edit", String(number), "-R", ref.full]
        if let title { arguments += ["--title", title] }
        if let bodyFile { arguments += ["--body-file", bodyFile] } else if let body { arguments += ["--body", body] }
        if let base { arguments += ["--base", base] }
        let result = try await cli.call(arguments, in: directory)
        guard result.ok else { throw cli.failure(result, doing: "Updating pull request #\(number)") }
    }

    func releases(_ ref: RepoRef, limit: Int) async throws -> [ReleaseFacts] {
        let result = try await cli.call(["release", "list", "-R", ref.full, "--limit", String(limit), "--json", "tagName,name,isLatest,isDraft,isPrerelease,publishedAt"])
        guard result.ok else { throw cli.failure(result, doing: "Listing the releases of \(ref.full)") }
        return Read(text: result.out).list.compactMap(Self.release)
    }

    func release(_ ref: RepoRef, tag: String) async throws -> ReleaseFacts? {
        let result = try await cli.call(["release", "view", tag, "-R", ref.full, "--json", "tagName,name,body,isDraft,isPrerelease,publishedAt,url,assets"])
        guard result.ok else {
            if HostCLI.notFound(result) { return nil }
            throw cli.failure(result, doing: "Reading the release \(tag)")
        }
        return Self.release(Read(text: result.out))
    }

    static func release(_ read: Read) -> ReleaseFacts? {
        guard let tag = read["tagName"].string else { return nil }
        return ReleaseFacts(tag: tag, name: read["name"].words, latest: read["isLatest"].bool, draft: read["isDraft"].bool,
                            prerelease: read["isPrerelease"].bool, publishedAt: read["publishedAt"].words, url: read["url"].words, body: read["body"].string,
                            assets: read["assets"].exists ? read["assets"].list.compactMap { item in item["name"].string.map { ReleaseFacts.Asset(name: $0, size: item["size"].int) } } : nil)
    }

    func createRelease(_ ref: RepoRef, tag: String, title: String?, notes: String?, notesFile: String?, files: [String], directory: String?) async throws {
        // `--verify-tag`: the tag is already on the remote (the agent put it there and read it back), and a release
        // must never make one of its own from whatever the default branch holds.
        var arguments = ["release", "create", tag] + files + ["-R", ref.full, "--title", title ?? tag, "--verify-tag"]
        arguments += notesFile.map { ["--notes-file", $0] } ?? ["--notes", notes ?? ""]
        let result = try await cli.call(arguments, in: directory, seconds: cli.limits.push)
        guard result.ok else { throw cli.failure(result, doing: "Creating the release \(tag)") }
    }

    func updateRelease(_ ref: RepoRef, tag: String, title: String?, notes: String?, notesFile: String?, files: [String], directory: String?) async throws {
        if title != nil || notes != nil || notesFile != nil {
            var arguments = ["release", "edit", tag, "-R", ref.full]
            if let title { arguments += ["--title", title] }
            if let notesFile { arguments += ["--notes-file", notesFile] } else if let notes { arguments += ["--notes", notes] }
            let result = try await cli.call(arguments, in: directory)
            guard result.ok else { throw cli.failure(result, doing: "Updating the release \(tag)") }
        }
        if !files.isEmpty {
            let result = try await cli.call(["release", "upload", tag] + files + ["-R", ref.full, "--clobber"], in: directory, seconds: cli.limits.push)
            guard result.ok else { throw cli.failure(result, doing: "Uploading to the release \(tag)") }
        }
    }

    func workflows(_ ref: RepoRef) async throws -> [WorkflowFacts] {
        let result = try await cli.call(["workflow", "list", "-R", ref.full, "--json", "name,state,id,path"])
        guard result.ok else { throw cli.failure(result, doing: "Listing the workflows of \(ref.full)") }
        return Read(text: result.out).list.compactMap { item in
            item["name"].string.map { WorkflowFacts(name: $0, path: item["path"].words, state: item["state"].words, id: item["id"].int) }
        }
    }

    func dispatch(_ ref: RepoRef, workflow: String?, branch: String) async throws -> Int? {
        guard let workflow else { throw GitError.call("Which workflow? Say it with `workflow`: its file (`ci.yml`) or its name. `list` with `what: workflows` lists them.") }
        let result = try await cli.call(["workflow", "run", workflow, "-R", ref.full, "--ref", branch])
        guard result.ok else {
            let said = result.said.lowercased()
            if said.contains("could not find any workflows") {
                throw GitError.call("\(ref.full) has no workflow named \(workflow). `list` with `what: workflows` lists the ones it has.")
            }
            if said.contains("workflow_dispatch") {
                throw GitError.call("The workflow \(workflow) cannot be started by hand: its file has no `workflow_dispatch` trigger. Add one and push, or push a commit to start it.")
            }
            throw cli.failure(result, doing: "Starting the workflow \(workflow)")
        }
        // `gh workflow run` does not say which run it started: the caller finds it.
        return nil
    }

    func secrets(_ ref: RepoRef) async throws -> [String] {
        let result = try await cli.call(["secret", "list", "-R", ref.full, "--json", "name"])
        guard result.ok else { throw cli.failure(result, doing: "Listing the secret names of \(ref.full)") }
        return Read(text: result.out).list.compactMap { $0["name"].string }
    }

    func edit(_ ref: RepoRef, description: String?, homepage: String?, addTopics: [String], removeTopics: [String], topics: [String]?) async throws -> [String] {
        var arguments = ["repo", "edit", ref.full]
        if let description { arguments += ["--description", description] }
        if let homepage { arguments += ["--homepage", homepage] }
        for topic in addTopics { arguments += ["--add-topic", topic] }
        for topic in removeTopics { arguments += ["--remove-topic", topic] }
        let result = try await cli.call(arguments)
        guard result.ok else { throw cli.failure(result, doing: "Changing the settings of \(ref.full)") }
        return []
    }

    func setVisibility(_ ref: RepoRef, to visibility: GitVisibility) async throws {
        let result = try await cli.call(["repo", "edit", ref.full, "--visibility", visibility.rawValue, "--accept-visibility-change-consequences"])
        guard result.ok else { throw cli.failure(result, doing: "Making \(ref.full) \(visibility.rawValue)") }
    }

    func rename(_ ref: RepoRef, to name: String) async throws {
        let result = try await cli.call(["repo", "rename", name, "-R", ref.full, "--yes"])
        guard result.ok else {
            if result.said.lowercased().contains("already exists") { throw GitError.call("\(ref.owner)/\(name) is taken. Give another name in `to`.") }
            throw cli.failure(result, doing: "Renaming \(ref.full) to \(name)")
        }
    }

    func delete(_ ref: RepoRef) async throws {
        let result = try await cli.call(["repo", "delete", ref.full, "--yes"])
        guard result.ok else {
            if result.said.contains("delete_repo") {
                throw GitError.reach("`gh` is not allowed to delete repositories: its login lacks the `delete_repo` scope. The person runs `gh auth refresh -h github.com -s delete_repo` in a terminal, then the call is made again.")
            }
            throw cli.failure(result, doing: "Deleting \(ref.full)")
        }
    }

    func commit(_ ref: RepoRef, at commit: String) async throws -> CommitFacts? {
        let result = try await cli.call(["api", "repos/\(ref.full)/commits/\(commit)"])
        guard result.ok else {
            if HostCLI.notFound(result) || result.said.contains("HTTP 422") { return nil }
            throw cli.failure(result, doing: "Reading the commit \(commit)")
        }
        let read = Read(text: result.out)
        guard let sha = read["sha"].string else { return nil }
        let message = read["commit"]["message"].string ?? ""
        return CommitFacts(sha: sha, subject: message.split(separator: "\n").first.map(String.init) ?? "", author: read["commit"]["author"]["name"].words,
                           date: read["commit"]["author"]["date"].words, files: read["files"].exists ? read["files"].list.compactMap { $0["filename"].string } : nil)
    }

    func file(_ ref: RepoRef, path: String, at commit: String?) async throws -> FileFacts? {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let encoded = clean.split(separator: "/").map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        let query = commit.map { "?ref=" + ($0.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0) } ?? ""
        let result = try await cli.call(["api", "repos/\(ref.full)/contents/\(encoded)\(query)"])
        guard result.ok else {
            if HostCLI.notFound(result) { return nil }
            throw cli.failure(result, doing: "Reading \(clean.isEmpty ? "the files" : clean) of \(ref.full)")
        }
        let read = Read(text: result.out)
        if read.isList {
            return FileFacts(path: clean.isEmpty ? "/" : clean, ref: commit, kind: "folder",
                             entries: read.list.compactMap { item in item["name"].string.map { $0 + (item["type"].string == "dir" ? "/" : "") } })
        }
        guard let content = read["content"].string, let data = Data(base64Encoded: content, options: .ignoreUnknownCharacters) else { return nil }
        return Self.fitted(String(decoding: data, as: UTF8.self), path: clean, ref: commit, size: read["size"].int)
    }

    func scheme() async throws -> RemoteScheme {
        let result = try await cli.call(["config", "get", "git_protocol", "-h", "github.com"])
        return result.ok && result.text == "ssh" ? .ssh : .https
    }
}
