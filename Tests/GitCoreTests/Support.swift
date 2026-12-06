import Foundation
import XCTest
@testable import GitCore

/// Made-up commits: forty hex digits each, told apart by their first.
enum Sha {
    static let a = String(repeating: "a", count: 40)
    static let b = String(repeating: "b", count: 40)
    static let c = String(repeating: "c", count: 40)
    static let d = String(repeating: "d", count: 40)
    /// A tag object's own name, which is not the commit it names.
    static let object = String(repeating: "e", count: 40)
}

/// What `gh` and `glab` print, in the shapes the real CLIs print them (recorded from `gh` against public
/// repositories, and written from GitLab's API documentation), with made-up names.
enum Said {
    static func repo(_ full: String, visibility: String = "PRIVATE", branch: String = "main", description: String = "", topics: [String] = [],
                     homepage: String = "", empty: Bool = false) -> String {
        let listed = topics.isEmpty ? "null" : "[" + topics.map { "{\"name\":\"\($0)\"}" }.joined(separator: ",") + "]"
        return "{\"nameWithOwner\":\"\(full)\",\"visibility\":\"\(visibility)\",\"description\":\"\(description)\",\"url\":\"https://github.com/\(full)\",\"defaultBranchRef\":{\"name\":\"\(branch)\"},\"homepageUrl\":\"\(homepage)\",\"repositoryTopics\":\(listed),\"isArchived\":false,\"isFork\":false,\"isEmpty\":\(empty),\"pushedAt\":\"2026-12-01T09:00:00Z\"}\n"
    }

    static let noRepo = "GraphQL: Could not resolve to a Repository with the name 'tidewater/nothing'. (repository)\n"

    static func run(_ id: Int, status: String = "completed", conclusion: String = "success", workflow: String = "CI", sha: String = Sha.a, event: String = "push",
                    jobs: String? = nil) -> String {
        "{\"databaseId\":\(id),\"workflowName\":\"\(workflow)\",\"displayTitle\":\"Scale the reading\",\"status\":\"\(status)\",\"conclusion\":\"\(conclusion)\",\"headBranch\":\"main\",\"headSha\":\"\(sha)\",\"event\":\"\(event)\",\"createdAt\":\"2026-12-01T09:00:00Z\",\"url\":\"https://github.com/tidewater/tidegauge/actions/runs/\(id)\"\(jobs.map { ",\"jobs\":" + $0 } ?? "")}"
    }

    static func runs(_ items: String...) -> String { "[" + items.joined(separator: ",") + "]\n" }

    static let failedJobs = "[{\"completedAt\":\"2026-12-01T09:01:00Z\",\"conclusion\":\"failure\",\"databaseId\":9001,\"name\":\"build\",\"startedAt\":\"2026-12-01T09:00:00Z\",\"status\":\"completed\",\"steps\":[{\"name\":\"Set up job\",\"number\":1,\"status\":\"completed\",\"conclusion\":\"success\"},{\"name\":\"Run tests\",\"number\":3,\"status\":\"completed\",\"conclusion\":\"failure\"}],\"url\":\"https://github.com/tidewater/tidegauge/actions/runs/71/job/9001\"}]"

    static let failedLog = "build\tRun tests\t2026-12-01T09:00:41.1000000Z FAIL: test_level (tests.test_gauge.GaugeTest)\nbuild\tRun tests\t2026-12-01T09:00:41.2000000Z AssertionError: 4.2 != 0.42\nbuild\tRun tests\t2026-12-01T09:00:41.3000000Z ##[error]Process completed with exit code 1.\n"

    static func checks(_ items: (name: String, status: String, conclusion: String?)...) -> String {
        let runs = items.map { "{\"id\":1,\"name\":\"\($0.name)\",\"status\":\"\($0.status)\",\"conclusion\":\($0.conclusion.map { "\"\($0)\"" } ?? "null"),\"html_url\":\"https://github.com/tidewater/tidegauge/runs/1\"}" }
        return "{\"total_count\":\(items.count),\"check_runs\":[\(runs.joined(separator: ","))]}\n"
    }

    static let noStatuses = "{\"state\":\"pending\",\"statuses\":[],\"sha\":\"\(Sha.a)\",\"total_count\":0}\n"

    static func pull(_ number: Int, title: String = "Moorings", head: String = "moorings", base: String = "main", state: String = "OPEN", body: String? = nil) -> String {
        "{\"number\":\(number),\"title\":\"\(title)\",\"state\":\"\(state)\",\"headRefName\":\"\(head)\",\"baseRefName\":\"\(base)\",\"url\":\"https://github.com/tidewater/tidegauge/pull/\(number)\",\"isDraft\":false\(body.map { ",\"body\":\"\($0)\",\"files\":[{\"path\":\"moorings.md\",\"additions\":1,\"deletions\":0}],\"headRefOid\":\"\(Sha.a)\",\"commits\":[{\"oid\":\"\(Sha.b)\",\"messageHeadline\":\"Start the list\"},{\"oid\":\"\(Sha.a)\",\"messageHeadline\":\"List the moorings\"}]" } ?? "")}"
    }

    static func release(_ tag: String, name: String? = nil, assets: [(String, Int)] = []) -> String {
        let listed = assets.map { "{\"name\":\"\($0.0)\",\"size\":\($0.1),\"state\":\"uploaded\"}" }.joined(separator: ",")
        return "{\"tagName\":\"\(tag)\",\"name\":\"\(name ?? tag)\",\"body\":\"- Lists the moorings.\",\"isDraft\":false,\"isPrerelease\":false,\"publishedAt\":\"2026-12-01T09:00:00Z\",\"url\":\"https://github.com/tidewater/tidegauge/releases/tag/\(tag)\",\"assets\":[\(listed)]}\n"
    }

    static let signedOut = "To get started with GitHub CLI, please run:  gh auth login\nAlternatively, populate the GH_TOKEN environment variable with a GitHub API authentication token.\n"
    static let lockedKey = "git@github.com: Permission denied (publickey).\nfatal: Could not read from remote repository.\n\nPlease make sure you have the correct access rights\nand the repository exists.\n"
    static let rejected = "To github.com:tidewater/tidegauge.git\n ! [rejected]        main -> main (non-fast-forward)\nerror: failed to push some refs to 'github.com:tidewater/tidegauge.git'\nhint: Updates were rejected because the tip of your current branch is behind\n"

    /// What `gh auth status --active --hostname github.com` prints for a login (recorded from `gh` 2.103.3's shape;
    /// the token masked, as it always is without `--show-token`).
    static func authStatus(_ user: String = "mara") -> String {
        "github.com\n  ✓ Logged in to github.com account \(user) (keyring)\n  - Active account: true\n  - Git operations protocol: https\n  - Token: gho_************************************\n  - Token scopes: 'gist', 'read:org', 'repo', 'workflow'\n"
    }

    static let authSignedOut = "You are not logged into any GitHub hosts. To log in, run: gh auth login\n"

    /// What `gh auth login --web` prints with no terminal before it waits for the person.
    static let webSignin = "! First copy your one-time code: WDJB-MJHT\nOpen this URL to continue in your web browser: https://github.com/login/device\n"

    /// What `glab auth status --hostname gitlab.com` prints, signed in and not (on standard error, as `glab` does).
    static let glabStatus = "gitlab.com\n  ✓ Logged in to gitlab.com as mara (keyring)\n  ✓ Git operations for gitlab.com configured to use https protocol.\n  ✓ API calls for gitlab.com are made over https protocol.\n  ✓ REST API Endpoint: https://gitlab.com/api/v4/\n  ✓ GraphQL Endpoint: https://gitlab.com/api/graphql/\n  ✓ Token found: **************************\n"
    static let glabSignedOut = "gitlab.com\n  x gitlab.com: API call failed: GET https://gitlab.com/api/v4/user: 401 {message: 401 Unauthorized}\n  ! No token found (checked config file, keyring, and environment variables).\n\nERROR: could not authenticate to one or more of the configured GitLab instances.\n"

    /// A GitLab project, as `GET /projects/:id` answers.
    static func project(_ full: String, visibility: String = "private", branch: String = "main") -> String {
        "{\"id\":4001,\"description\":\"The pier's booking sheet\",\"name\":\"\(full.split(separator: "/").last ?? "")\",\"path_with_namespace\":\"\(full)\",\"default_branch\":\"\(branch)\",\"topics\":[],\"web_url\":\"https://gitlab.com/\(full)\",\"visibility\":\"\(visibility)\",\"archived\":false,\"empty_repo\":false,\"last_activity_at\":\"2026-12-01T09:00:00Z\"}\n"
    }

    static func pipeline(_ id: Int, status: String, sha: String = Sha.a) -> String {
        "{\"id\":\(id),\"iid\":2,\"sha\":\"\(sha)\",\"ref\":\"main\",\"status\":\"\(status)\",\"source\":\"push\",\"created_at\":\"2026-12-01T09:00:00Z\",\"web_url\":\"https://gitlab.com/tidewater/pier/-/pipelines/\(id)\"}"
    }
}

extension RecordedRunner {
    /// A folder as its own git answers for it.
    @discardableResult
    func folder(_ directory: String = "/work/tidegauge", branch: String? = "main", head: String? = Sha.a, subject: String = "Scale the reading",
                origin: String? = "git@github.com:tidewater/tidegauge.git", uncommitted: Int = 0, upstream: Bool = true) -> RecordedRunner {
        now("git rev-parse --is-inside-work-tree", in: directory, out: "true\n")
        now("git symbolic-ref --short -q HEAD", in: directory, status: branch == nil ? 1 : 0, out: branch.map { $0 + "\n" } ?? "")
        now("git rev-parse -q --verify HEAD", in: directory, status: head == nil ? 1 : 0, out: head.map { $0 + "\n" } ?? "")
        now("git log -1 --format=%s", in: directory, out: subject + "\n")
        now("git config --get remote.origin.url", in: directory, status: origin == nil ? 1 : 0, out: origin.map { $0 + "\n" } ?? "")
        now("git status --porcelain", in: directory, out: String(repeating: " M tidegauge/gauge.py\n", count: uncommitted))
        if let branch { now("git config --get branch.\(branch).remote", in: directory, status: upstream ? 0 : 1, out: upstream ? "origin\n" : "") }
        return self
    }

    /// What the remote answers for a branch: its head, or nothing when it has no such branch.
    @discardableResult
    func remoteHead(_ commit: String?, branch: String = "main", in directory: String = "/work/tidegauge") -> RecordedRunner {
        on("git ls-remote origin refs/heads/\(branch)", in: directory, out: commit.map { "\($0)\trefs/heads/\(branch)\n" } ?? "")
    }

    /// The repository as `gh repo view` answers it; nil for one GitHub does not have.
    @discardableResult
    func github(_ full: String, _ answer: String?) -> RecordedRunner {
        if let answer { return on("gh repo view \(full) --json", out: answer) }
        return on("gh repo view \(full) --json", status: 1, err: Said.noRepo)
    }

    /// The folder's tags, and the same tags as the remote lists them (an annotated tag answers twice: its own
    /// object, then the commit it names).
    @discardableResult
    func tags(_ items: [(name: String, commit: String, annotated: Bool)], in directory: String = "/work/tidegauge", onRemote: Bool = true) -> RecordedRunner {
        now("git for-each-ref refs/tags", in: directory, out: items.map { $0.annotated ? "\($0.name)\ttag\t\(Sha.object)\t\($0.commit)\n" : "\($0.name)\tcommit\t\($0.commit)\t\n" }.joined())
        return now("git ls-remote origin refs/tags/*", in: directory, out: onRemote ? items.map { Self.listed($0.name, $0.commit, annotated: $0.annotated) }.joined() : "")
    }

    /// What the remote answers for one tag: nothing when it has none.
    @discardableResult
    func remoteTag(_ name: String, _ commit: String?, annotated: Bool = true, in directory: String = "/work/tidegauge") -> RecordedRunner {
        on("git ls-remote origin refs/tags/\(name)", in: directory, out: commit.map { Self.listed(name, $0, annotated: annotated) } ?? "")
    }

    static func listed(_ name: String, _ commit: String, annotated: Bool) -> String {
        annotated ? "\(Sha.object)\trefs/tags/\(name)\n\(commit)\trefs/tags/\(name)^{}\n" : "\(commit)\trefs/tags/\(name)\n"
    }

    /// Who `gh` is signed in as.
    @discardableResult
    func signedIn(_ user: String = "mara", orgs: [String] = ["tidewater", "quill-press"]) -> RecordedRunner {
        on("gh api user --jq .login", out: user + "\n")
        return on("gh api user/orgs --paginate --jq .[].login", out: orgs.map { $0 + "\n" }.joined())
    }
}

/// A run over recorded answers, with nothing waited on, its every outcome held to what its action declares.
func gitRun(_ runner: RecordedRunner, routes: Routes? = nil, watch: Double = 600, appear: Double = 0) -> HeldRun {
    HeldRun(GitRun(runner: runner, routes: routes, limits: GitLimits(call: 5, push: 5, watch: watch, poll: 0, appear: appear)))
}

/// The refusal a call ends in; fails when it does not end in one.
func refusal(_ work: @autoclosure () async throws -> GitOutcome, file: StaticString = #filePath, line: UInt = #line) async -> GitError {
    do {
        let outcome = try await work()
        XCTFail("answered instead of refusing: \(outcome.notes)", file: file, line: line)
    } catch let error as GitError {
        return error
    } catch {
        XCTFail("threw something that is not a refusal: \(error)", file: file, line: line)
    }
    return GitError(.input, "none")
}

/// The index of the first command that is `line` or begins with it; fails when none was asked.
func index(of line: String, in runner: RecordedRunner, file: StaticString = #filePath, at: UInt = #line) -> Int {
    guard let found = runner.lines.firstIndex(where: { $0 == line || $0.hasPrefix(line + " ") }) else {
        XCTFail("never ran: \(line)\n" + runner.lines.joined(separator: "\n"), file: file, line: at)
        return -1
    }
    return found
}

/// A folder made for one test, removed with it.
func scratch(_ name: String = "git-agent") throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString.prefix(8))", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url.resolvingSymlinksInPath()
}

/// A folder beside others that is a git repository as far as its config goes, for the sibling rule.
func sibling(_ name: String, origin: String, under parent: URL) throws {
    let git = parent.appendingPathComponent(name).appendingPathComponent(".git", isDirectory: true)
    try FileManager.default.createDirectory(at: git, withIntermediateDirectories: true)
    try "[core]\n\trepositoryformatversion = 0\n[remote \"origin\"]\n\turl = \(origin)\n\tfetch = +refs/heads/*:refs/remotes/origin/*\n[branch \"main\"]\n\tremote = origin\n".write(to: git.appendingPathComponent("config"), atomically: true, encoding: .utf8)
}
