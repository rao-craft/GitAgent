//  WHAT: The repository a project lives in on GitHub or GitLab, as a Granite agent package. A call says what it wants
//        (`action`) and what with; left without one, it does what the phase of the turn needs. Each action is declared
//        to the host (`actions`, read off the run's own tables in `GitActions`): whether it acts, the fields it reads
//        and requires, what it makes, the keys its answer gives, and the phases it is the default in. Everything goes
//        through the host's own CLI (`gh`, `glab`) and the folder's own git, and everything it does is read back before
//        it is said to be done.
//  IN:   Input: the action and its fields. Beside it, from the host: the folder it works in, the person's ask, the
//        phase of its work the call was made in, a folder of the agent's own for the routes and the sign-ins it keeps,
//        and the tokens the host holds for it (`GH_TOKEN`, `GITLAB_TOKEN`), by name.
//  OUT:  GitResult: the facts read, each under its own key; `did`, what was done and the read that showed it; the
//        answer standard's `made`, `expected`, `problems` and `interactions` (a page to sign in at, or a token asked
//        for by name); notes. No file in the host's folder: `history` writes a pull request's records into a folder
//        outside it that the caller names, and answers where each is.
//  PIN:  AVAILABLE IN EVERY PHASE, AND IT READS WHICH. While a turn gathers (sourcing) and while it works (craft) a
//        call with no action says where the folder stands; while a plan is written (strategizing) it says the route
//        the plan needs; while the work is checked (test) it reads back what was pushed and watches its checks to
//        their end. It lists sourcing and strategizing, so a call made there changes nothing: an action that would is
//        refused as the call's to correct, naming the plan step it belongs in. Called with no phase, it does as asked.
//  PIN:  THE CLI'S OWN LOGIN. The agent finds `gh` and `glab` on the PATH it was started with and runs them as they
//        are signed in. `login` signs one in: through the CLI's own sign-in page, or with a token the host holds for
//        the agent, which reaches the CLI's standard input and nothing else; `history` reads with a held GH_TOKEN in
//        the environment of the one `gh` or `git` child that reads with it. It has no field for a token, and no
//        answer, note or file holds one.
//  PIN:  ONLY ON THE PERSON'S OWN WORDS. Who can see a repository, its name, its deletion and a forced push are read
//        from the ask the host hands over (`context.host.ask`), never from the call a model wrote.
//  PIN:  NOTHING WRITTEN IN THE PROJECT. What it makes is on a host, or on this Mac outside the project (a CLI, its
//        login). What it keeps (the routes: which owner a folder's repository went under; a sign-in while it waits; a
//        pull request `history` read with no `into`) is in the folder the host gives it (`keeps`), on this Mac only.
//  PIN:  ANOTHER AGENT READS GITHUB THROUGH THIS ONE (2026-12-06). A host keeps a person's GH_TOKEN under this agent's
//        id and hands it only to this agent's calls, and gh needs a login even for a public read, so an agent that
//        needs GitHub's records (prreview) asks `history` through its host and is handed no token. `history` reads with
//        gh's login, the held token or no one, and when none can see the repository answers the same sign-in `login`
//        gives, which the host shows the person as this agent's.

import Foundation
import GitCore
import GraniteAgents

public struct GitAgent: GraniteAgentPackage {
    public struct Input: Codable, Sendable {
        /// What is asked. Left out, the phase chooses.
        public var action: GitAction?
        /// GitHub or GitLab, when the folder's remote does not already say.
        public var host: GitHost?
        /// The owner: a person or an organization (GitLab: a group).
        public var owner: String?
        /// The repository's name; a new one's when it is not the folder's.
        public var name: String?
        public var description: String?
        /// True makes a new repository public. Left out, it is private.
        public var `public`: Bool?
        /// Who can see the repository, for `visibility`.
        public var visibility: GitVisibility?
        /// A rename's new name; a mirror's `owner/name` on the other host.
        public var to: String?
        public var branch: String?
        /// The branch a pull request goes into.
        public var base: String?
        /// True forces a push, with a lease, on the person's word.
        public var force: Bool?
        public var tag: String?
        public var title: String?
        public var body: String?
        /// A file holding a pull request's body or a release's notes.
        public var notes: String?
        /// Files a release carries.
        public var files: [String]?
        /// A pull request's number.
        public var number: Int?
        public var workflow: String?
        /// A run's id.
        public var run: Int?
        public var commit: String?
        /// A file or folder of the repository, for `show`.
        public var path: String?
        /// True follows a run to its end.
        public var watch: Bool?
        /// What `list` lists.
        public var what: GitListing?
        public var limit: Int?
        public var topics: [String]?
        public var homepage: String?
        /// A pull request's link on github.com, any tail or fragment kept, or `owner/name#7`, for `history`.
        public var url: String?
        /// For `history`: an absolute folder outside the project's that its records are written into.
        public var into: String?
        /// The host's: the folder it works in. Not shown to a model.
        public var directory: String?

        public init(action: GitAction? = nil, host: GitHost? = nil, owner: String? = nil, name: String? = nil, description: String? = nil,
                    public isPublic: Bool? = nil, visibility: GitVisibility? = nil, to: String? = nil, branch: String? = nil,
                    base: String? = nil, force: Bool? = nil, tag: String? = nil, title: String? = nil, body: String? = nil,
                    notes: String? = nil, files: [String]? = nil, number: Int? = nil, workflow: String? = nil, run: Int? = nil,
                    commit: String? = nil, path: String? = nil, watch: Bool? = nil, what: GitListing? = nil, limit: Int? = nil,
                    topics: [String]? = nil, homepage: String? = nil, url: String? = nil, into: String? = nil, directory: String? = nil) {
            self.action = action; self.host = host; self.owner = owner; self.name = name; self.description = description
            self.public = isPublic; self.visibility = visibility; self.to = to; self.branch = branch; self.base = base
            self.force = force; self.tag = tag; self.title = title; self.body = body; self.notes = notes; self.files = files
            self.number = number; self.workflow = workflow; self.run = run; self.commit = commit; self.path = path
            self.watch = watch; self.what = what; self.limit = limit; self.topics = topics; self.homepage = homepage
            self.url = url; self.into = into; self.directory = directory
        }
    }

    public typealias Event = GitFrame
    public typealias Output = GitResult
    public typealias Compute = Void

    public static let word = "git"
    public static let summary = "the repository this project lives in on GitHub or GitLab, in any phase: where the folder stands, the route a plan needs, and the work itself (create, push, tag, release, pull request, workflow, settings, mirror) through the host's own CLI, each thing read back before it is said to be done; it installs that CLI and signs it in too."
    public static let fields = [
        "action": "what is asked; left out, the phase's default. On this Mac: `setup` (installs `gh` or `glab`) and `login` (signs it in). Only on the person's own words: `visibility`, `rename`, `delete`",
        "host": "`github` or `gitlab`, and for `setup` and `login` which CLI; left out, the folder's remote says, and a folder with none goes to GitHub",
        "owner": "the person or organization the repository is under; give it when the answer asked which, or to look at a repository that is not the folder's",
        "name": "the repository's name, or `owner/name`; for `create`, a name other than the folder's own",
        "description": "the repository's one-line description, for `create` and `settings`",
        "public": "true makes a new repository public; left out, `create` makes it private",
        "visibility": "for `visibility`: `public`, `private` or `internal`; done only when the person's own words say it",
        "to": "for `rename`, the new name; for `mirror`, the `owner/name` on the other host",
        "branch": "a branch: for `pr`, the branch it comes from; for `workflow`, `runs` and `show` with `path`, the branch read; `push` always sends the branch the folder is on",
        "base": "for `pr`, the branch it goes into; left out, the default branch",
        "force": "true forces a `push`, always with a lease, and only when the person's own words say force",
        "tag": "the tag, as this repository writes its tags (`v1.2.0`): for `tag` and `release`, and for `show` to read a release; `list` with `what: tags` says how they are written and the next",
        "title": "a pull request's or a release's title; for `tag`, the tag's message",
        "body": "a pull request's body or a release's notes, as text",
        "notes": "a file in the project that holds the pull request's body or the release's notes, instead of `body`",
        "files": "files a `release` carries, relative to the project's folder",
        "number": "a pull request's number: to `show` it, to read its `history`, or for `pr` to update it",
        "workflow": "a workflow, by its file (`ci.yml`) or its name: for `workflow`, and to narrow `runs`",
        "run": "a run's id, for `runs`: that run, its jobs, and the end of its log when it failed",
        "commit": "a commit: for `runs`, its runs and checks; for `show`, the commit itself",
        "path": "for `show`, a file or a folder of the repository, read from the host",
        "watch": "true follows a run to its end before answering (`runs`, `workflow`), within a time limit; while the work is checked it is on without being asked",
        "what": "for `list`: `repositories` (an owner's), `pulls`, `releases`, `tags` or `workflows` (the repository's); left out, repositories",
        "limit": "how many items a list answers: 20 when left out, at most 100",
        "topics": "for `settings`: the repository's topics, all of them; ones it has and the list lacks are removed",
        "homepage": "the repository's homepage address, for `create` and `settings` (GitHub only)",
        "url": "for `history`: a pull request's link on github.com, with any tail or `#…` it carries, or `owner/name#7`",
        "into": "for `history`: an absolute folder outside the project's, where the pull request's commits and GitHub's records are written; left out, git's own folder",
    ]
    public static let guide = """
        Tag git for the repository this project lives in on GitHub (through `gh`) or GitLab (through `glab`): where it \
        stands, where it would go, and putting it there. It is available in every phase, and a call is answered for \
        the phase it is made in; leave `action` out for the phase's default. `status` is where the folder stands \
        (`folder`: its branch, head commit, remote, files not committed, how far ahead or behind; `remote`: the \
        repository as the host says it, with its visibility; `checks`: the head commit's checks); `route`, the route a \
        plan needs (which owner and `why`, whether the name is free, the repository's `conventions` for tags, releases \
        and branches, and `needsWord`, what only the person can ask for); `verify`, what was pushed read back (the \
        remote's head against the local head, the head commit's runs watched to their end, and a failed run's `log`). \
        An action that changes something is refused while a turn gathers or plans: put it in the plan as a step, and \
        call it when the step is carried out. \
        To look: `status`; `owners` (who is signed in, and the owners a repository can go under); `list` (`what`: \
        repositories, pulls, releases, tags, workflows); `show` (a repository, or with `number` a pull request, `tag` \
        a release, `commit` a commit and its checks, `path` a file or folder); `runs` (workflow runs, a commit's with \
        `commit`, one with `run`, `watch: true` to follow it to its end; a failed run comes with the end of its \
        `log`); `secrets` (names only, never a value); `history` (a pull request's GitHub records and pushed commits, \
        into a folder of the caller's own). \
        `history` reads a pull request named by its `url` in any state (open, closed, merged, its branch or fork \
        deleted, force-pushed), from any repository on github.com, or by `number` of the folder's remote. It fetches \
        `refs/pull/N/head` and every commit the record names into a bare repository under `into`, writes GitHub's \
        records beside it, and answers a manifest (`history`): each record's file, count and whether it is whole, \
        what GitHub no longer serves, and how it read: gh's login, the GH_TOKEN the host holds, or anonymously for a \
        public repository. One no reader can see is answered with the sign-in `login` gives (`signin`: a page and a \
        code, or GH_TOKEN named for the person to enter into the host), never guessed at: tell the person, then call \
        the same `history` again. It changes nothing on GitHub or in the project, so it needs no plan step. \
        To act: `create` makes the folder's repository and pushes it, private unless `public: true`; `push` sends the \
        branch the folder is on, and never makes a branch or a pull request you did not ask for; `tag` tags the head \
        commit the way the repository's own tags are written; `release` publishes a release for a `tag` with its \
        `files`; `pr` opens a pull request from the branch or updates the open one, and never merges; `workflow` \
        starts a workflow; `settings` sets `description`, `homepage` and `topics`; `mirror` copies the repository to \
        the other host. \
        Four things happen only on the person's own words, read from what they asked and never from the call: \
        `visibility` (they say public, private or internal), `rename` (they say rename), `delete` (they say delete \
        and name the repository), and a push with `force: true` (they say force; it is always `--force-with-lease`). \
        Without those words the call is refused: ask the person, never work around it. \
        The owner of a new repository is read in order from the call's `owner`, the folder's own remote, the routes \
        kept from earlier pushes, and the owners of the repositories beside the folder; when two are left the call is \
        refused with both, and you say which with `owner`. \
        Nothing is said to be done until it is read back: a push is compared with `git ls-remote`, and a repository, a \
        release, a pull request and a setting are read again from the host. `did` lists each thing done with its \
        `state` (created, updated, unchanged, deleted) and `checked`, the read that showed it; `made` lists the same \
        things by kind, and its `state` is about files on this Mac, of which git writes none. \
        A repository with a release script of its own is released by running that script: `release` says so and \
        tags nothing. \
        On this Mac: `setup` installs the host's CLI (`brew install gh`, `brew install glab`) and reads it back by \
        its version; `login` signs it in and reads the login back. On GitHub `login` starts the CLI's own sign-in \
        and answers at once with a page and a one-time code (`signin`): tell the person to open the page and enter \
        the code, then call `login` or `status` again to read the login back. With a GH_TOKEN or GITLAB_TOKEN the \
        host holds, `login` signs the CLI in with it; on GitLab without one, it names the token for the person to \
        enter into the host. After a GitHub login it made, on https, it makes `gh` git's credential helper so a push \
        uses that login. Both act, so a turn that gathers or plans puts them in the plan as steps. \
        Read a refusal for its fix: a CLI that is not installed (call `setup`, or `brew install gh` in a terminal); \
        no login (call `login`, or `gh auth login` in a terminal); a push refused at the ssh key (the Mac is \
        locked: the person unlocks it, and you never switch credentials or change the remote's address); a name \
        that is taken; an owner to choose. \
        A token never passes through you: never ask the person to paste one into the conversation and never put one \
        in a call; the person enters it into the host, which hands it to `login` and `history`. Do not run `gh`, `glab`, \
        `git push` or `gh auth login` by hand for what an action does: the action reads back what it did, and a \
        command typed by hand does not.
        """
    /// What it makes is on a host, never in the host's folder: each kind lands nowhere under it (`into` is empty).
    public static let makes = [
        AgentMake(kind: "repository", what: "a repository on GitHub or GitLab for the project: created private unless asked public, renamed or deleted on the person's word", into: [],
                  never: "public by default; never renamed or deleted without the person's own words"),
        AgentMake(kind: "push", what: "the branch the folder is on, pushed to its remote and read back", into: [],
                  never: "a new branch or a pull request nobody asked for; never forced without the person's word, and then only with a lease"),
        AgentMake(kind: "tag", what: "a tag on the head commit, written the way the repository's tags are, pushed", into: [],
                  never: "moves a tag that is out, unless the repository itself moves that name"),
        AgentMake(kind: "release", what: "a release for a tag, with its notes", into: [],
                  never: "by hand in a repository that has its own release script"),
        AgentMake(kind: "asset", what: "a file a release carries, uploaded and read back by name and size", into: []),
        AgentMake(kind: "pr", what: "a pull request (GitLab: a merge request) opened from a branch, or the open one updated", into: [],
                  never: "merges one"),
        AgentMake(kind: "run", what: "a workflow run (GitLab: a pipeline) started by hand", into: []),
        AgentMake(kind: "settings", what: "a repository's description, homepage, topics, and on the person's word its visibility", into: []),
        AgentMake(kind: "mirror", what: "the repository's branches and tags copied to the other host", into: []),
        AgentMake(kind: "cli", what: "the host's CLI (`gh`, `glab`) installed on this Mac with Homebrew, read back by its version", into: [],
                  never: "installed another way than the line a refusal names"),
        AgentMake(kind: "login", what: "the host's CLI signed in: through its own sign-in page the person finishes, or a token the host holds; read back by the CLI's own status, and on GitHub over https made git's credential helper", into: [],
                  never: "a token in an argument, an answer, a note or a file"),
    ]
    /// Every phase of a host's work. In sourcing and strategizing it only reads, as listing them promises.
    public static let phases: [AgentPhase] = [.sourcing, .strategizing, .craft, .test]
    public static let requires: [AgentRequirement] = [.internet]
    public static let keeps: String? = "the routes it has used (which owner each project's repository went under), a sign-in it started while the person finishes it, and the pull requests `history` read when the call named no folder of its own, on this Mac only"
    /// The tokens `login` signs a CLI in with when the host holds one; asked for by name, never in a call.
    public static let secrets: [AgentSecret] = GitHost.allCases.map(secret)
    /// One call at a time: two calls in one folder would race for its git.
    public static let lanes: Int? = 1
    /// What each action does, read off the run's own tables (`GitActions`): the actions a call names, then `route` and
    /// `verify`, which only a phase asks for.
    public static let actions = GitActions.all
    /// The CLI each host is reached through, the one table an action knows.
    public static let references = [GitActions.clis]

    public static func output(from events: [GitFrame]) -> GitResult? { events.compactMap(\.result).last }

    public init() {}

    public func run(_ input: Input, context: Context) -> AsyncThrowingStream<GitFrame, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    // The real tools, found on the PATH this process was started with; `GIT_RECORDED` reads recorded
                    // answers instead, for tests and for a Mac with no CLI.
                    let runner: any CommandRunning = (RecordedRunner.fromEnvironment() as (any CommandRunning)?) ?? ProcessRunner()
                    let host = context.host
                    let git = GitRun(runner: runner, routes: Routes(support: host.support), signins: Signins(support: host.support),
                                     note: host.note, token: { host.secret($0) }, support: host.support)
                    let result = try await Self.perform(input, ask: context.host.ask, phase: context.host.phase,
                                                        directory: input.directory ?? context.host.directory, git: git)
                    continuation.yield(.answered(result))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The token a host's CLI signs in with, as the answer standard declares it.
    public static func secret(_ host: GitHost) -> AgentSecret {
        AgentSecret(name: host.secret.name, why: host.secret.why, url: host.secret.url)
    }

    /// The whole call: the request as the core reads it, the run, the answer fitted to the standard.
    public static func perform(_ input: Input, ask: String?, phase: AgentPhase? = nil, directory: String?, git: GitRun) async throws -> GitResult {
        let request = GitRequest(ask: ask, directory: directory, moment: phase.flatMap { GitMoment(rawValue: $0.rawValue) }, action: input.action,
                                 host: input.host, owner: input.owner, name: input.name, description: input.description, isPublic: input.public,
                                 visibility: input.visibility, to: input.to, branch: input.branch, base: input.base, force: input.force,
                                 tag: input.tag, title: input.title, body: input.body, notes: input.notes, files: input.files ?? [],
                                 number: input.number, workflow: input.workflow, run: input.run, commit: input.commit, path: input.path,
                                 watch: input.watch, what: input.what, limit: input.limit, topics: input.topics, homepage: input.homepage,
                                 url: input.url, into: input.into)
        return GitResult(try await git.run(request))
    }
}
