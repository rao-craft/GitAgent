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
}

extension HostClient {
    var host: GitHost { cli.host }

    /// A file's text fitted to what one answer carries.
    static func fitted(_ text: String, path: String, ref: String?, size: Int?) -> FileFacts {
        let cut = text.count > FileFacts.limit
        return FileFacts(path: path, ref: ref, kind: "file", text: cut ? String(text.prefix(FileFacts.limit)) : text, size: size ?? text.utf8.count, cut: cut ? true : nil)
    }
}
