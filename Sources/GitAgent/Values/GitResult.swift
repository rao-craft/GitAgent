import Foundation
import GitCore
import GraniteAgents

/// What a call answers: the facts it read, each under its own key and only when it was read; `did`, what it did and
/// how each was read back; and the answer standard's `made`, `expected` and `problems`. No file: nothing is written
/// in the project.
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
    /// What an acting call did, each with the read that showed it. Nil on a call that only looked.
    public var did: [Did]?
    /// One sentence each: what was done or found first, then what to know.
    public var notes: [String]
    public var made: [AgentMade]
    public var expected: [AgentExpected]
    public var problems: [AgentProblem]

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
        did = outcome.did.isEmpty ? nil : outcome.did
        notes = outcome.notes
        made = outcome.did.map(Self.made)
        // A thing that was asked to be gone and is gone is not something still owed.
        expected = outcome.expected
            .filter { wanted in !outcome.did.contains { $0.kind == wanted.kind && $0.name == wanted.name && $0.state == .deleted } }
            .map { AgentExpected(kind: $0.kind, name: $0.name) }
        problems = outcome.problems.map { AgentProblem(kind: $0.kind, text: $0.text) }
    }

    /// One thing done on a host, as the answer standard's `made` can say it today.
    ///
    /// PIN: THE STANDARD'S STATES ARE ABOUT FILES. `written` and `rewritten` each name a file among `paths`, and what
    /// this agent makes is on a host, with no file on this Mac. So a thing created or updated is said in the one state
    /// that needs no file, `unchanged` (true of this Mac: nothing here changed), a thing deleted as `removed`, and
    /// what really happened is `did`'s to say (`created`, `updated`, `unchanged`, `deleted`, with how it was read
    /// back). This is the one place that mapping lives: when the standard has a state for a thing made outside the
    /// machine, it changes here.
    static func made(_ did: Did) -> AgentMade {
        AgentMade(kind: did.kind, name: did.name, path: nil, state: did.state == .deleted ? .removed : .unchanged)
    }
}
