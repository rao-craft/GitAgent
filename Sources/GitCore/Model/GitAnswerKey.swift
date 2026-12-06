import Foundation

/// A part of what a call answers, by the key the agent's answer gives it: a fact it read, or what it did
/// (`GitOutcome.keys`). An action declares which it always gives and which it may (`GitAction.gives`).
public enum GitAnswerKey: String, Sendable, CaseIterable {
    case host, repository, folder, remote, checks, route, owners, repositories, pulls, pull, releases, release, tags, convention
    case workflows, runs, run, log, secrets, file, commit, cli, signin, history, did
}
