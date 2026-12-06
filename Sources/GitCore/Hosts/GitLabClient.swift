import Foundation

/// GitLab, through `glab`. Reads go through `glab api` (GitLab's REST API, whose JSON is documented field by field);
/// what changes something goes through the command made for it (`glab repo create`, `glab mr create`,
/// `glab release create`, `glab ci run`).
///
/// PIN: BUILT FROM THE DOCUMENTATION, NEVER RUN AGAINST GITLAB. `glab` is not installed on the Mac this was written
/// on: every command and flag here is one `glab`'s documentation gives, and the tests run it against recorded answers
/// and a stand-in written from the same documentation. TESTING.md says so.
struct GitLabClient: HostClient {
    let cli: HostCLI

    /// A project's path as the API takes it in an address: `tidewater%2Fpier`.
    static func encoded(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    func project(_ ref: RepoRef) -> String { "projects/" + Self.encoded(ref.full) }

    var loginStatus: [String] { ["auth", "status", "--hostname", host.site] }
    /// `glab auth login` runs no sign-in page without a terminal: it takes a token (`--stdin`), so `login` asks the
    /// person for one by name.
    var signin: [String]? { nil }
    var tokenLogin: [String] { ["auth", "login", "--hostname", host.site, "--stdin"] }
    /// None is run: the documentation read gives `glab` no command that makes it git's credential helper.
    var gitSetup: [String]? { nil }

    /// GitLab's pipeline and job states, as the two words every host's runs are said in.
    static func state(_ status: String?) -> (status: String, conclusion: String?) {
        switch status ?? "" {
        case "success": return ("completed", "success")
        case "failed": return ("completed", "failure")
        case "canceled", "cancelled": return ("completed", "cancelled")
        case "skipped": return ("completed", "skipped")
        // A pipeline that waits on a person's click is at rest: nothing more will happen on its own.
        case "manual": return ("completed", "manual")
        case "running": return ("in_progress", nil)
        default: return ("queued", nil)
        }
    }

    func account() async throws -> OwnerFacts {
        let user = try await cli.call(["api", "user"])
        guard user.ok, let name = Read(text: user.out)["username"].string else { throw cli.failure(user, doing: "Reading who `glab` is signed in as") }
        // The groups a project can be created in: Developer (30) and up.
        let groups = try await cli.call(["api", "groups?min_access_level=30&per_page=100"])
        guard groups.ok else { throw cli.failure(groups, doing: "Reading the groups of \(name)") }
        return OwnerFacts(host: .gitlab, signedIn: true, user: name, orgs: Read(text: groups.out).list.compactMap { $0["full_path"].string })
    }

    func repo(_ ref: RepoRef) async throws -> RepoFacts? {
        let result = try await cli.call(["api", project(ref)])
        guard result.ok else {
            if HostCLI.notFound(result) { return nil }
            throw cli.failure(result, doing: "Reading \(ref.full)")
        }
        return Self.repo(Read(text: result.out))
    }

    static func repo(_ read: Read) -> RepoFacts? {
        guard let full = read["path_with_namespace"].string else { return nil }
        return RepoFacts(repository: full, host: .gitlab, visibility: GitVisibility(reading: read["visibility"].string),
                         description: read["description"].words, url: read["web_url"].words, defaultBranch: read["default_branch"].words,
                         topics: read["topics"].exists ? read["topics"].list.compactMap(\.string) : nil, archived: read["archived"].bool,
                         fork: read["forked_from_project"].exists ? true : nil, empty: read["empty_repo"].bool, pushedAt: read["last_activity_at"].words)
    }

    func repos(owner: String, user: String?, limit: Int) async throws -> [RepoFacts] {
        let mine = user.map { $0.lowercased() == owner.lowercased() } ?? false
        let route = (mine ? "users/" : "groups/") + Self.encoded(owner) + "/projects?per_page=\(limit)&order_by=last_activity_at"
        let result = try await cli.call(["api", route])
        guard result.ok else { throw cli.failure(result, doing: "Listing the projects of \(owner)") }
        return Read(text: result.out).list.compactMap(Self.repo)
    }

    func create(_ ref: RepoRef, visibility: GitVisibility, description: String?, homepage: String?, directory: String?) async throws -> Bool {
        // `--skipGitInit`: the folder is already a repository. The remote is the agent's to add, so its address is the
        // one the CLI's own setting says.
        var arguments = ["repo", "create", ref.full, "--" + visibility.rawValue, "--skipGitInit"]
        if let description, !description.isEmpty { arguments += ["--description", description] }
        let result = try await cli.call(arguments)
        guard result.ok else {
            if result.said.lowercased().contains("has already been taken") {
                throw GitError.call("\(ref.full) is taken: GitLab already has a project of that name. Give another `name`.")
            }
            throw cli.failure(result, doing: "Creating \(ref.full)")
        }
        return false
    }

    func checks(_ ref: RepoRef, commit: String) async throws -> [CheckFacts] {
        let result = try await cli.call(["api", project(ref) + "/pipelines?sha=\(commit)"])
        guard result.ok else {
            if HostCLI.notFound(result) { return [] }
            throw cli.failure(result, doing: "Reading the pipelines of \(commit.prefix(7))")
        }
        return Read(text: result.out).list.compactMap { item in
            guard let id = item["id"].int else { return nil }
            let state = Self.state(item["status"].string)
            return CheckFacts(name: "pipeline #\(id)", status: state.status, conclusion: state.conclusion, url: item["web_url"].words)
        }
    }

    func runs(_ ref: RepoRef, commit: String?, workflow: String?, branch: String?, limit: Int) async throws -> [RunFacts] {
        var query = "per_page=\(limit)"
        if let commit { query += "&sha=\(commit)" }
        if let branch { query += "&ref=\(Self.encoded(branch))" }
        let result = try await cli.call(["api", project(ref) + "/pipelines?" + query])
        guard result.ok else { throw cli.failure(result, doing: "Listing the pipelines of \(ref.full)") }
        return Read(text: result.out).list.compactMap { Self.run($0) }
    }

    static func run(_ read: Read, jobs: [RunFacts.Job]? = nil) -> RunFacts? {
        guard let id = read["id"].int else { return nil }
        let state = Self.state(read["status"].string)
        return RunFacts(id: id, workflow: "pipeline", status: state.status, conclusion: state.conclusion, branch: read["ref"].words,
                        commit: read["sha"].words, event: read["source"].words, createdAt: read["created_at"].words, url: read["web_url"].words, jobs: jobs)
    }

    func run(_ ref: RepoRef, id: Int) async throws -> RunFacts? {
        let result = try await cli.call(["api", project(ref) + "/pipelines/\(id)"])
        guard result.ok else {
            if HostCLI.notFound(result) { return nil }
            throw cli.failure(result, doing: "Reading pipeline \(id)")
        }
        let listed = try await cli.call(["api", project(ref) + "/pipelines/\(id)/jobs?per_page=100"])
        guard listed.ok else { throw cli.failure(listed, doing: "Reading the jobs of pipeline \(id)") }
        let jobs = Read(text: listed.out).list.map { job -> RunFacts.Job in
            let state = Self.state(job["status"].string)
            return RunFacts.Job(id: job["id"].int, name: job["name"].string ?? "job", status: state.status, conclusion: state.conclusion)
        }
        return Self.run(Read(text: result.out), jobs: jobs)
    }

    func failedLog(_ ref: RepoRef, run: RunFacts) async throws -> String {
        var log = ""
        for job in (run.jobs ?? []).filter({ $0.conclusion == "failure" }) {
            guard let id = job.id else { continue }
            let result = try await cli.call(["ci", "trace", String(id), "-R", ref.full])
            guard result.ok else { throw cli.failure(result, doing: "Reading the log of the job \(job.name)") }
            log += result.out.split(separator: "\n", omittingEmptySubsequences: false).map { "\(job.name)\t\($0)" }.joined(separator: "\n") + "\n"
        }
        return log
    }

    func pulls(_ ref: RepoRef, head: String?, limit: Int) async throws -> [PullFacts] {
        var query = "state=opened&per_page=\(limit)"
        if let head { query += "&source_branch=\(Self.encoded(head))" }
        let result = try await cli.call(["api", project(ref) + "/merge_requests?" + query])
        guard result.ok else { throw cli.failure(result, doing: "Listing the merge requests of \(ref.full)") }
        return Read(text: result.out).list.compactMap(Self.pull)
    }

    func pull(_ ref: RepoRef, number: Int) async throws -> PullFacts? {
        let result = try await cli.call(["api", project(ref) + "/merge_requests/\(number)"])
        guard result.ok else {
            if HostCLI.notFound(result) { return nil }
            throw cli.failure(result, doing: "Reading merge request !\(number)")
        }
        return Self.pull(Read(text: result.out))
    }

    static func pull(_ read: Read) -> PullFacts? {
        guard let number = read["iid"].int else { return nil }
        let state = read["state"].string ?? "opened"
        return PullFacts(number: number, title: read["title"].string ?? "", state: state == "opened" ? "open" : state,
                         head: read["source_branch"].string ?? "", base: read["target_branch"].string ?? "", url: read["web_url"].words,
                         draft: read["draft"].bool, body: read["description"].string, commit: read["sha"].words)
    }

    func openPull(_ ref: RepoRef, head: String, base: String, title: String, body: String?, bodyFile: String?, directory: String?) async throws -> Int {
        // `glab mr create` takes its description as text: a file's text is read here and handed over.
        let description = try bodyFile.map { try Self.text(of: $0, under: directory) } ?? body ?? ""
        let result = try await cli.call(["mr", "create", "-R", ref.full, "--source-branch", head, "--target-branch", base, "--title", title,
                                         "--description", description, "--yes"], in: directory)
        // It prints the merge request's address, which ends in its number.
        guard result.ok, let number = Self.number(in: result.out, after: "/merge_requests/") else {
            throw cli.failure(result, doing: "Opening a merge request from \(head) into \(base)")
        }
        return number
    }

    func updatePull(_ ref: RepoRef, number: Int, title: String?, body: String?, bodyFile: String?, base: String?, directory: String?) async throws {
        var arguments = ["mr", "update", String(number), "-R", ref.full]
        if let title { arguments += ["--title", title] }
        if let description = try bodyFile.map({ try Self.text(of: $0, under: directory) }) ?? body { arguments += ["--description", description] }
        if let base { arguments += ["--target-branch", base] }
        let result = try await cli.call(arguments, in: directory)
        guard result.ok else { throw cli.failure(result, doing: "Updating merge request !\(number)") }
    }

    func releases(_ ref: RepoRef, limit: Int) async throws -> [ReleaseFacts] {
        let result = try await cli.call(["api", project(ref) + "/releases?per_page=\(limit)"])
        guard result.ok else { throw cli.failure(result, doing: "Listing the releases of \(ref.full)") }
        return Read(text: result.out).list.compactMap(Self.release)
    }

    func release(_ ref: RepoRef, tag: String) async throws -> ReleaseFacts? {
        let result = try await cli.call(["api", project(ref) + "/releases/" + Self.encoded(tag)])
        guard result.ok else {
            if HostCLI.notFound(result) { return nil }
            throw cli.failure(result, doing: "Reading the release \(tag)")
        }
        return Self.release(Read(text: result.out))
    }

    static func release(_ read: Read) -> ReleaseFacts? {
        guard let tag = read["tag_name"].string else { return nil }
        return ReleaseFacts(tag: tag, name: read["name"].words, publishedAt: read["released_at"].words, url: read["_links"]["self"].words,
                            body: read["description"].string,
                            assets: read["assets"]["links"].list.compactMap { item in item["name"].string.map { ReleaseFacts.Asset(name: $0) } })
    }

    func createRelease(_ ref: RepoRef, tag: String, title: String?, notes: String?, notesFile: String?, files: [String], directory: String?) async throws {
        var arguments = ["release", "create", tag] + files + ["-R", ref.full, "--name", title ?? tag]
        arguments += notesFile.map { ["--notes-file", $0] } ?? ["--notes", notes ?? ""]
        let result = try await cli.call(arguments, in: directory, seconds: cli.limits.push)
        guard result.ok else { throw cli.failure(result, doing: "Creating the release \(tag)") }
    }

    func updateRelease(_ ref: RepoRef, tag: String, title: String?, notes: String?, notesFile: String?, files: [String], directory: String?) async throws {
        // `glab release create` on a tag that has a release updates it with what is given.
        var arguments = ["release", "create", tag] + files + ["-R", ref.full]
        if let title { arguments += ["--name", title] }
        if let notesFile { arguments += ["--notes-file", notesFile] } else if let notes { arguments += ["--notes", notes] }
        let result = try await cli.call(arguments, in: directory, seconds: cli.limits.push)
        guard result.ok else { throw cli.failure(result, doing: "Updating the release \(tag)") }
    }

    func workflows(_ ref: RepoRef) async throws -> [WorkflowFacts] {
        // A GitLab project has one pipeline, written in one file.
        guard let found = try await file(ref, path: ".gitlab-ci.yml", at: nil) else { return [] }
        return [WorkflowFacts(name: "pipeline", path: found.path, state: "active")]
    }

    func dispatch(_ ref: RepoRef, workflow: String?, branch: String) async throws -> Int? {
        let result = try await cli.call(["ci", "run", "-b", branch, "-R", ref.full])
        guard result.ok else { throw cli.failure(result, doing: "Starting a pipeline on \(branch)") }
        // "Created pipeline (id: 123), status: created, …"
        return Self.number(in: result.out, after: "(id: ")
    }

    func secrets(_ ref: RepoRef) async throws -> [String] {
        // The names alone, asked for by name: GitLab's REST list answers each variable with its value, so the list is
        // read through GraphQL, where only `key` is asked for and no value leaves the server.
        let query = "query { project(fullPath: \"\(ref.full)\") { ciVariables { nodes { key } } } }"
        let result = try await cli.call(["api", "graphql", "-f", "query=" + query])
        guard result.ok else { throw cli.failure(result, doing: "Listing the variable names of \(ref.full)") }
        return Read(text: result.out)["data"]["project"]["ciVariables"]["nodes"].list.compactMap { $0["key"].string }
    }

    func edit(_ ref: RepoRef, description: String?, homepage: String?, addTopics: [String], removeTopics: [String], topics: [String]?) async throws -> [String] {
        var fields: [String] = []
        if let description { fields += ["-f", "description=" + description] }
        if let topics { fields += ["-f", "topics=" + topics.joined(separator: ",")] }
        if !fields.isEmpty {
            let result = try await cli.call(["api", "-X", "PUT", project(ref)] + fields)
            guard result.ok else { throw cli.failure(result, doing: "Changing the settings of \(ref.full)") }
        }
        return homepage == nil ? [] : ["GitLab keeps no homepage for a project: `homepage` was not set."]
    }

    func setVisibility(_ ref: RepoRef, to visibility: GitVisibility) async throws {
        let result = try await cli.call(["api", "-X", "PUT", project(ref), "-f", "visibility=" + visibility.rawValue])
        guard result.ok else { throw cli.failure(result, doing: "Making \(ref.full) \(visibility.rawValue)") }
    }

    func rename(_ ref: RepoRef, to name: String) async throws {
        let result = try await cli.call(["api", "-X", "PUT", project(ref), "-f", "name=" + name, "-f", "path=" + name])
        guard result.ok else {
            if result.said.lowercased().contains("has already been taken") { throw GitError.call("\(ref.owner)/\(name) is taken. Give another name in `to`.") }
            throw cli.failure(result, doing: "Renaming \(ref.full) to \(name)")
        }
    }

    func delete(_ ref: RepoRef) async throws {
        let result = try await cli.call(["repo", "delete", ref.full, "--yes"])
        guard result.ok else { throw cli.failure(result, doing: "Deleting \(ref.full)") }
    }

    func commit(_ ref: RepoRef, at commit: String) async throws -> CommitFacts? {
        let result = try await cli.call(["api", project(ref) + "/repository/commits/" + Self.encoded(commit)])
        guard result.ok else {
            if HostCLI.notFound(result) { return nil }
            throw cli.failure(result, doing: "Reading the commit \(commit)")
        }
        let read = Read(text: result.out)
        guard let sha = read["id"].string else { return nil }
        return CommitFacts(sha: sha, subject: read["title"].string ?? "", author: read["author_name"].words, date: read["committed_date"].words)
    }

    func file(_ ref: RepoRef, path: String, at commit: String?) async throws -> FileFacts? {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        // A file is read at a ref; with none given, the project's default branch is asked for first.
        var at = commit
        if at == nil { at = try await repo(ref)?.defaultBranch }
        guard let at else { return nil }
        if !clean.isEmpty {
            let result = try await cli.call(["api", project(ref) + "/repository/files/" + Self.encoded(clean) + "?ref=" + Self.encoded(at)])
            if result.ok {
                let read = Read(text: result.out)
                guard let content = read["content"].string, let data = Data(base64Encoded: content, options: .ignoreUnknownCharacters) else { return nil }
                return Self.fitted(String(decoding: data, as: UTF8.self), path: clean, ref: at, size: read["size"].int)
            }
            guard HostCLI.notFound(result) else { throw cli.failure(result, doing: "Reading \(clean) of \(ref.full)") }
        }
        // Not a file: a folder's listing.
        let listing = try await cli.call(["api", project(ref) + "/repository/tree?per_page=100&ref=" + Self.encoded(at) + (clean.isEmpty ? "" : "&path=" + Self.encoded(clean))])
        guard listing.ok else {
            if HostCLI.notFound(listing) { return nil }
            throw cli.failure(listing, doing: "Reading \(clean.isEmpty ? "the files" : clean) of \(ref.full)")
        }
        let entries = Read(text: listing.out).list.compactMap { item in item["name"].string.map { $0 + (item["type"].string == "tree" ? "/" : "") } }
        return entries.isEmpty && !clean.isEmpty ? nil : FileFacts(path: clean.isEmpty ? "/" : clean, ref: at, kind: "folder", entries: entries)
    }

    func scheme() async throws -> RemoteScheme {
        let result = try await cli.call(["config", "get", "git_protocol"])
        return result.ok && result.text == "ssh" ? .ssh : .https
    }

    /// The whole number that follows `marker` in a CLI's words.
    static func number(in text: String, after marker: String) -> Int? {
        guard let range = text.range(of: marker, options: .backwards) else { return nil }
        return Int(text[range.upperBound...].prefix { $0.isNumber })
    }

    static func text(of file: String, under directory: String?) throws -> String {
        let url = file.hasPrefix("/") ? URL(fileURLWithPath: file) : URL(fileURLWithPath: directory ?? FileManager.default.currentDirectoryPath, isDirectory: true).appendingPathComponent(file)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw GitError.input("`notes` names \(file), which is not a file that can be read.") }
        return text
    }
}
