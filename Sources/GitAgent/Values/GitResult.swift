import Foundation
import GitCore
import GraniteAgents

/// What a call answers: the facts it read, each under its own key and only when it was read; `did`, what it did and
/// how each was read back; and the answer standard's `made`, `expected`, `problems` and `interactions`. No file:
/// nothing is written in the project.
public struct GitResult: AgentAnswer, Equatable {
    /// No file is written where the host works: what the agent does is on a host, and what it keeps is its own.
    public var paths: [String] = []
    /// What was done: an action's name, `route` (the route a plan needs) or `verify` (what was pushed, read back).
    public var action: String
    public var host: GitHost?
    /// `owner/name`.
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
    public var log: String?
    public var secrets: [String]?
    public var file: FileFacts?
    public var commit: CommitFacts?
    /// The host's CLI as `setup` read it back.
    public var cli: CLIFacts?
    /// Where the CLI stands with its login, as `login` and `status` read it. Never a token.
    public var signin: SigninFacts?
    /// A pull request's GitHub records and pushed commits, as `history` read them into a folder of the caller's: a
    /// manifest of files outside the host's folder, never among `paths`.
    public var history: HistoryFacts?
    /// What the call asks a client to do: open a sign-in page and enter its code (`signin`), or let the person enter
    /// a token by name (`secret`). Empty when it asks nothing.
    public var interactions: [AgentInteraction]
    /// What an acting call did, each with the read that showed it. Nil on a call that only looked.
    public var did: [Did]?
    /// One sentence each: what was done or found first, then what to know.
    public var notes: [String]
    public var made: [AgentMade]
    public var expected: [AgentExpected]
    public var problems: [AgentProblem]

    /// Its keys, named so the tests hold the core's parts (`GitAnswerKey`) to them; the synthesized coding reads and
    /// writes them as before, in this order.
    public enum CodingKeys: String, CodingKey, CaseIterable {
        case paths, action, host, repository, folder, remote, checks, route, owners, repositories, pulls, pull, releases, release, tags
        case convention, workflows, runs, run, log, secrets, file, commit, cli, signin, history, interactions, did, notes, made, expected, problems
    }

    public init(_ outcome: GitOutcome) {
        action = outcome.action
        host = outcome.host
        repository = outcome.repository
        folder = outcome.folder
        remote = outcome.remote
        checks = outcome.checks
        route = outcome.route
        owners = outcome.owners
        repositories = outcome.repositories
        pulls = outcome.pulls
        pull = outcome.pull
        releases = outcome.releases
        release = outcome.release
        tags = outcome.tags
        convention = outcome.convention
        workflows = outcome.workflows
        runs = outcome.runs
        run = outcome.run
        log = outcome.log
        secrets = outcome.secrets
        file = outcome.file
        commit = outcome.commit
        cli = outcome.cli
        signin = outcome.signin
        history = outcome.history
        interactions = outcome.signin.map(Self.interactions) ?? []
        did = outcome.did.isEmpty ? nil : outcome.did
        notes = outcome.notes
        made = outcome.did.map(Self.made)
        // A thing that was asked to be gone and is gone is not something still owed.
        expected = outcome.expected
            .filter { wanted in !outcome.did.contains { $0.kind == wanted.kind && $0.name == wanted.name && $0.state == .deleted } }
            .map { AgentExpected(kind: $0.kind, name: $0.name) }
        problems = outcome.problems.map { AgentProblem(kind: $0.kind, text: $0.text) }
    }

    /// What a sign-in asks a client to do: the page and code while it waits, the token by name while it is asked for.
    static func interactions(_ signin: SigninFacts) -> [AgentInteraction] {
        let host = signin.host
        switch signin.state {
        case .waiting:
            guard let url = signin.url else { return [] }
            return [.signin(url: url, code: signin.code, title: "Sign \(host.tool) in to \(host.title)")]
        case .asked:
            return [.secret(GitAgent.secret(host), title: "A \(host.title) token for \(host.tool)")]
        case .signedIn, .ended:
            return []
        }
    }

    /// One thing done on a host, as the answer standard's `made` can say it today.
    ///
    /// PIN: THE STANDARD'S STATES ARE ABOUT FILES. `written` and `rewritten` each name a file among `paths`, and what
    /// this agent makes is on a host, or on this Mac outside the project (a CLI, its login), with no file among `paths`.
    /// So a thing created or updated is said in the one state that needs no file, `unchanged` (true of the host's
    /// folder: no file in it changed), a thing deleted as `removed`, and
    /// what really happened is `did`'s to say (`created`, `updated`, `unchanged`, `deleted`, with how it was read
    /// back). This is the one place that mapping lives: when the standard has a state for a thing made outside the
    /// machine, it changes here.
    static func made(_ did: Did) -> AgentMade {
        AgentMade(kind: did.kind, name: did.name, path: nil, state: did.state == .deleted ? .removed : .unchanged)
    }
}
