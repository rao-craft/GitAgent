import Foundation

/// What a call asks for. The first seven look and change nothing; the rest act, two of them on this Mac (`setup`
/// installs the host's CLI, `login` signs it in), and three of those (and a forced push) only on the person's own words.
///
/// PIN: `history` LOOKS, AND `pr` ACTS (2026-12-06). `history` reads a pull request's whole record from GitHub, in any
/// state, into a folder outside the project's that the caller names; `pr` opens or updates one. They share no name and
/// no field but `number`.
///
/// PIN: THE RUN READS THESE TABLES (2026-12-06). `GitRun` hands each action only the fields `reads` lists
/// (`GitRequest.reading`), so the list is what the run reads and no copy of it. The agent declares `reads`,
/// `requires`, `gives`, `mayGive` and `makes` to its host from here, and every outcome of the core's suite is held to
/// them (`HeldRun`), as the host holds every answer.
public enum GitAction: String, Codable, Sendable, CaseIterable {
    case status, owners, list, show, runs, secrets, history
    case create, push, tag, release, pr, workflow, settings, mirror
    case setup, login
    case visibility, rename, delete

    /// Whether the action changes something on a host or in the folder's git.
    public var acts: Bool {
        switch self {
        case .status, .owners, .list, .show, .runs, .secrets, .history: return false
        default: return true
        }
    }

    /// The fields of a call it reads; every other field it is given is left out before it runs.
    public var reads: [GitField] {
        // `host`, `owner` and `name` name a repository that is not the folder's (`GitRun.target`), or a new one's.
        let repository: [GitField] = [.host, .owner, .name]
        switch self {
        case .status: return []
        case .owners, .setup, .login: return [.host]
        case .list: return repository + [.branch, .what, .limit]
        case .show: return repository + [.branch, .tag, .number, .commit, .path]
        case .runs: return repository + [.branch, .workflow, .run, .commit, .watch, .limit]
        case .secrets, .delete: return repository
        // A pull request by its link, or by `number` of the repository `owner` and `name` (or the folder's remote) name;
        // the folder outside the project's its records are written into.
        case .history: return repository + [.number, .url, .into]
        case .create: return repository + [.description, .public, .visibility, .homepage]
        case .push: return [.branch, .force]
        case .tag: return [.tag, .title]
        case .release: return [.tag, .title, .body, .notes, .files]
        case .pr: return [.branch, .base, .title, .body, .notes, .number]
        case .workflow: return repository + [.branch, .workflow, .watch]
        case .settings: return repository + [.description, .topics, .homepage]
        case .mirror: return repository + [.description, .public, .visibility, .to]
        case .visibility: return repository + [.public, .visibility]
        case .rename: return repository + [.to]
        }
    }

    /// The fields a call for it must give: without one, the run refuses it, naming the field.
    public var requires: [GitField] {
        switch self {
        case .tag, .release: return [.tag]
        case .rename: return [.to]
        default: return []
        }
    }

    /// The parts every answer of it carries, as the run sets them: the repository it was about (`host`,
    /// `repository`), what it did (`did`), and what it read back to say so. A refusal is no answer.
    public var gives: [GitAnswerKey] {
        switch self {
        case .status, .list: return []
        case .owners: return [.owners]
        case .show, .runs, .workflow: return [.host, .repository]
        case .secrets: return [.host, .repository, .secrets]
        case .history: return [.host, .repository, .history]
        case .create, .settings, .visibility: return [.host, .repository, .remote, .did]
        case .push, .mirror, .rename, .delete: return [.host, .repository, .did]
        case .tag: return [.host, .repository, .convention, .did]
        case .release: return [.host, .repository, .release, .did]
        case .pr: return [.host, .repository, .pull, .did]
        case .setup: return [.host, .cli, .did]
        case .login: return [.host, .signin]
        }
    }

    /// The parts an answer of it carries only for some folders or calls.
    public var mayGive: [GitAnswerKey] {
        switch self {
        // A folder that is not a repository beside a sign-in read back; a remote on neither host, or one the host
        // lacks; no pushed commit to read checks of; a sign-in kept from an earlier `login`.
        case .status: return [.host, .repository, .folder, .remote, .checks, .signin]
        // Asked of one host, that host.
        case .owners: return [.host]
        // What `what` asks for: an owner's repositories, or one repository's pulls, releases, workflows or tags.
        case .list: return [.host, .repository, .repositories, .pulls, .releases, .tags, .convention, .workflows]
        // What the fields point at: a pull request, a release, a commit and its checks, a file, or the repository.
        case .show: return [.remote, .checks, .pull, .release, .file, .commit]
        // One run or a list of them, a commit's checks, and a failed run's log.
        case .runs: return [.checks, .runs, .run, .log]
        // A sign-in started or said again, or a token asked for, when no reader could see the pull request.
        case .history: return [.signin]
        // A tag that was not out yet, made first.
        case .release: return [.convention]
        // A run that had not shown up yet; a failed run's log.
        case .workflow: return [.run, .log, .did]
        // A sign-in started, or a token asked for, has done nothing yet.
        case .login: return [.did]
        case .secrets, .create, .push, .tag, .pr, .settings, .mirror, .setup, .visibility, .rename, .delete: return []
        }
    }

    /// The kinds of thing a call for it makes, as its run names them in what it wants and what it did; none for one
    /// that only looks.
    public var makes: [String] {
        switch self {
        case .status, .owners, .list, .show, .runs, .secrets, .history: return []
        // A create pushes the branch, and a pull request from the branch the folder is on pushes it first.
        case .create: return ["repository", "push"]
        case .push: return ["push"]
        case .tag: return ["tag"]
        // A release of a tag that is not out tags the head first.
        case .release: return ["tag", "release", "asset"]
        case .pr: return ["push", "pr"]
        case .workflow: return ["run"]
        case .settings, .visibility: return ["settings"]
        // A mirror makes the repository on the other host when it is not there.
        case .mirror: return ["repository", "mirror"]
        case .setup: return ["cli"]
        case .login: return ["login"]
        case .rename, .delete: return ["repository"]
        }
    }
}
