import Foundation

/// What a call answers, before the agent fits it to the answer standard: the facts it read, what it did with how each
/// was read back, what was asked, and what it could only do in part. Every part is there only when the call read it.
public struct GitOutcome: Sendable, Equatable {
    /// What was done: an action's name, `route` for the route a plan needs, `verify` for the check of what was pushed.
    public var action: String
    public var host: GitHost?
    /// `owner/name` of the repository the call was about.
    public var repository: String?
    public var folder: FolderFacts?
    public var remote: RepoFacts?
    public var checks: [CheckFacts]?
    public var route: RouteFacts?
    public var owners: [OwnerFacts]?
    public var repositories: [RepoFacts]?
    public var pulls: [PullFacts]?
    public var pull: PullFacts?
    public var releases: [ReleaseFacts]?
    public var release: ReleaseFacts?
    public var tags: [TagFacts]?
    public var convention: TagConvention?
    public var workflows: [WorkflowFacts]?
    public var runs: [RunFacts]?
    public var run: RunFacts?
    /// The end of a failed run's log.
    public var log: String?
    /// Secret names. Never a value: no call reads one.
    public var secrets: [String]?
    public var file: FileFacts?
    public var commit: CommitFacts?
    /// The host's CLI as `setup` read it back.
    public var cli: CLIFacts?
    /// Where the CLI stands with its login, as `login` and `status` read it.
    public var signin: SigninFacts?
    /// A pull request's GitHub records and pushed commits, as `history` read them into a folder of the caller's.
    public var history: HistoryFacts?
    public var did: [Did] = []
    public var expected: [Wanted] = []
    public var notes: [String] = []
    public var problems: [GitProblem] = []

    public init(action: String, host: GitHost? = nil, repository: String? = nil) {
        self.action = action; self.host = host; self.repository = repository
    }

    /// The end of a log a model can read in one answer.
    public static let logLimit = 6_000

    /// The parts it holds, in the answer's order: each fact that was read, and `did` once something was done.
    public var keys: [GitAnswerKey] {
        GitAnswerKey.allCases.filter { key in
            switch key {
            case .host: return host != nil
            case .repository: return repository != nil
            case .folder: return folder != nil
            case .remote: return remote != nil
            case .checks: return checks != nil
            case .route: return route != nil
            case .owners: return owners != nil
            case .repositories: return repositories != nil
            case .pulls: return pulls != nil
            case .pull: return pull != nil
            case .releases: return releases != nil
            case .release: return release != nil
            case .tags: return tags != nil
            case .convention: return convention != nil
            case .workflows: return workflows != nil
            case .runs: return runs != nil
            case .run: return run != nil
            case .log: return log != nil
            case .secrets: return secrets != nil
            case .file: return file != nil
            case .commit: return commit != nil
            case .cli: return cli != nil
            case .signin: return signin != nil
            case .history: return history != nil
            case .did: return !did.isEmpty
            }
        }
    }

    mutating func note(_ text: String) { notes.append(text) }
    mutating func problem(_ kind: String, _ text: String) { problems.append(GitProblem(kind: kind, text: text)) }
    mutating func want(_ kind: String, _ name: String) { expected.append(Wanted(kind: kind, name: name)) }
    mutating func done(_ kind: String, _ name: String, _ state: Did.State, checked: String) {
        did.append(Did(kind: kind, name: name, state: state, checked: checked))
    }
}
