import Foundation

/// What the agent asks of a host, whichever host it is. Each host answers through its own CLI, in one shape, so an
/// action is written once.
protocol HostClient: Sendable {
    var cli: HostCLI { get }

    /// Who is signed in, and the owners they can create under.
    func account() async throws -> OwnerFacts
    /// The repository as the host says it; nil when the host does not have it or this login cannot see it.
    func repo(_ ref: RepoRef) async throws -> RepoFacts?
    func repos(owner: String, user: String?, limit: Int) async throws -> [RepoFacts]
    /// Makes the repository. True when the CLI also made `origin` in `directory`; false leaves the remote to the caller.
    func create(_ ref: RepoRef, visibility: GitVisibility, description: String?, homepage: String?, directory: String?) async throws -> Bool
    /// The checks on a commit: workflow jobs, statuses, pipelines.
    func checks(_ ref: RepoRef, commit: String) async throws -> [CheckFacts]
    func runs(_ ref: RepoRef, commit: String?, workflow: String?, branch: String?, limit: Int) async throws -> [RunFacts]
    /// One run with its jobs; nil when the host has no such run.
    func run(_ ref: RepoRef, id: Int) async throws -> RunFacts?
    /// The log of a run's failed jobs.
    func failedLog(_ ref: RepoRef, run: RunFacts) async throws -> String
    func pulls(_ ref: RepoRef, head: String?, limit: Int) async throws -> [PullFacts]
    func pull(_ ref: RepoRef, number: Int) async throws -> PullFacts?
    /// Opens a pull request and answers its number.
    func openPull(_ ref: RepoRef, head: String, base: String, title: String, body: String?, bodyFile: String?, directory: String?) async throws -> Int
    func updatePull(_ ref: RepoRef, number: Int, title: String?, body: String?, bodyFile: String?, base: String?, directory: String?) async throws
    func releases(_ ref: RepoRef, limit: Int) async throws -> [ReleaseFacts]
    func release(_ ref: RepoRef, tag: String) async throws -> ReleaseFacts?
    func createRelease(_ ref: RepoRef, tag: String, title: String?, notes: String?, notesFile: String?, files: [String], directory: String?) async throws
    func updateRelease(_ ref: RepoRef, tag: String, title: String?, notes: String?, notesFile: String?, files: [String], directory: String?) async throws
    func workflows(_ ref: RepoRef) async throws -> [WorkflowFacts]
    /// Starts a workflow on a branch. A host that answers with the run it made says its id.
    func dispatch(_ ref: RepoRef, workflow: String?, branch: String) async throws -> Int?
    /// The names of the repository's secrets. Never a value.
    func secrets(_ ref: RepoRef) async throws -> [String]
    /// Changes what is given, leaves the rest. Answers what the host has no place for, in sentences.
    func edit(_ ref: RepoRef, description: String?, homepage: String?, addTopics: [String], removeTopics: [String], topics: [String]?) async throws -> [String]
    func setVisibility(_ ref: RepoRef, to visibility: GitVisibility) async throws
    func rename(_ ref: RepoRef, to name: String) async throws
    func delete(_ ref: RepoRef) async throws
    func commit(_ ref: RepoRef, at commit: String) async throws -> CommitFacts?
    func file(_ ref: RepoRef, path: String, at commit: String?) async throws -> FileFacts?
    /// How a new remote's address is written when the folder has none to copy: the CLI's own setting.
    func scheme() async throws -> RemoteScheme
    /// The CLI's own status of its login on the host (`gh auth status`), as `login()` runs it and `checked` says it.
    var loginStatus: [String] { get }
    /// The CLI's own sign-in through a page the person opens, as it runs detached; nil for a CLI that has none that
    /// runs without a terminal.
    var signin: [String]? { get }
    /// The CLI's own login with a token, which it reads on its standard input.
    var tokenLogin: [String] { get }
    /// The CLI's own command that makes it git's credential helper for the host, so a push over https uses its login
    /// (`gh auth setup-git`); nil for a CLI this agent runs none for.
    var gitSetup: [String]? { get }
}

extension HostClient {
    var host: GitHost { cli.host }

    /// The key of git's config that lists the credential helpers for the host's https remotes.
    var helperKey: String { "credential.https://\(host.site).helper" }

    /// Who the CLI's own status says is signed in to the host: `signedIn` false, with the CLI's last words in `note`,
    /// when no one is. The status is never asked for the token.
    func login() async throws -> OwnerFacts {
        let result = try await cli.ask(loginStatus)
        if result.ok { return OwnerFacts(host: host, signedIn: true, user: SigninLog.user(in: result.said)) }
        if HostCLI.outOfReach(result) { throw GitError.reach("\(host.title) is out of reach: \(result.tail(1)). Try again when the network answers.") }
        return OwnerFacts(host: host, signedIn: false, note: result.tail(1))
    }

    /// Signs the CLI in with `token`, given on its standard input alone. Answers what the CLI said, for the caller to
    /// read: a token the host refused is the person's to replace.
    func login(token: CommandInput) async throws -> CommandResult {
        try await cli.ask(tokenLogin, input: token)
    }

    /// A file's text fitted to what one answer carries.
    static func fitted(_ text: String, path: String, ref: String?, size: Int?) -> FileFacts {
        let cut = text.count > FileFacts.limit
        return FileFacts(path: path, ref: ref, kind: "file", text: cut ? String(text.prefix(FileFacts.limit)) : text, size: size ?? text.utf8.count, cut: cut ? true : nil)
    }
}
