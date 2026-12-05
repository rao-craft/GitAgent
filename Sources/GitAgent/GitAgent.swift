//  WHAT: The repository a project lives in on GitHub or GitLab, as a Granite agent package. A call says what it wants
//        (`action`) and what with; left without one, it does what the phase of the turn needs. Everything goes through
//        the host's own CLI (`gh`, `glab`) and the folder's own git, and everything it does is read back before it is
//        said to be done.
//  IN:   Input: the action and its fields. Beside it, from the host: the folder it works in, the person's ask, the
//        phase of its work the call was made in, and a folder of the agent's own for the routes it keeps.
//  OUT:  GitResult: the facts read, each under its own key; `did`, what was done and the read that showed it; the
//        answer standard's `made`, `expected` and `problems`; notes. No file.
//  PIN:  AVAILABLE IN EVERY PHASE, AND IT READS WHICH. While a turn gathers (sourcing) and while it works (craft) a
//        call with no action says where the folder stands; while a plan is written (strategizing) it says the route
//        the plan needs; while the work is checked (test) it reads back what was pushed and watches its checks to
//        their end. It lists sourcing and strategizing, so a call made there changes nothing: an action that would is
//        refused as the call's to correct, naming the plan step it belongs in. Called with no phase, it does as asked.
//  PIN:  THE CLI'S OWN LOGIN. The agent finds `gh` and `glab` on the PATH it was started with and runs them as they
//        are signed in. It never reads, prints, takes or passes a token, and it has no field for one.
//  PIN:  ONLY ON THE PERSON'S OWN WORDS. Who can see a repository, its name, its deletion and a forced push are read
//        from the ask the host hands over (`context.host.ask`), never from the call a model wrote.
//  PIN:  NOTHING WRITTEN IN THE PROJECT. What it makes is on a host. What it keeps (the routes: which owner a folder's
//        repository went under) is one file in the folder the host gives it (`keeps`), on this Mac only.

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
        /// The host's: the folder it works in. Not shown to a model.
        public var directory: String?

        public init(action: GitAction? = nil, host: GitHost? = nil, owner: String? = nil, name: String? = nil, description: String? = nil,
                    public isPublic: Bool? = nil, visibility: GitVisibility? = nil, to: String? = nil, branch: String? = nil,
                    base: String? = nil, force: Bool? = nil, tag: String? = nil, title: String? = nil, body: String? = nil,
                    notes: String? = nil, files: [String]? = nil, number: Int? = nil, workflow: String? = nil, run: Int? = nil,
                    commit: String? = nil, path: String? = nil, watch: Bool? = nil, what: GitListing? = nil, limit: Int? = nil,
                    topics: [String]? = nil, homepage: String? = nil, directory: String? = nil) {
            self.action = action; self.host = host; self.owner = owner; self.name = name; self.description = description
            self.public = isPublic; self.visibility = visibility; self.to = to; self.branch = branch; self.base = base
            self.force = force; self.tag = tag; self.title = title; self.body = body; self.notes = notes; self.files = files
            self.number = number; self.workflow = workflow; self.run = run; self.commit = commit; self.path = path
            self.watch = watch; self.what = what; self.limit = limit; self.topics = topics; self.homepage = homepage
            self.directory = directory
        }
    }

    public typealias Event = GitFrame
    public typealias Output = GitResult
    public typealias Compute = Void

    public static let word = "git"
    public static let summary = "the repository this project lives in on GitHub or GitLab, in any phase: where the folder stands, the route a plan needs, and the work itself (create, push, tag, release, pull request, workflow, settings, mirror) through the host's own CLI, each thing read back before it is said to be done."
    public static let fields = [
        "action": "what is asked. To look: `status`, `owners`, `list`, `show`, `runs`, `secrets`. To act: `create`, `push`, `tag`, `release`, `pr`, `workflow`, `settings`, `mirror`. Only on the person's own words: `visibility`, `rename`, `delete`. Left out, the phase chooses: where the folder stands, the route a plan needs, or what was pushed read back",
        "host": "`github` or `gitlab`; left out, the folder's remote says, and a folder with none goes to GitHub",
        "owner": "the person or organization the repository is under; give it when the answer asked which, or to look at a repository that is not the folder's",
        "name": "the repository's name, or `owner/name`; for `create`, a name other than the folder's own",
        "description": "the repository's one-line description, for `create` and `settings`",
        "public": "true makes a new repository public; left out, `create` makes it private",
        "visibility": "for `visibility`: `public`, `private` or `internal`; done only when the person's own words say it",
        "to": "for `rename`, the new name; for `mirror`, the `owner/name` on the other host",
        "branch": "a branch: for `pr`, the branch it comes from; for `workflow`, `runs` and `show` with `path`, the branch read; `push` always sends the branch the folder is on",
        "base": "for `pr`, the branch it goes into; left out, the default branch",
        "force": "true forces a `push`, always with a lease, and only when the person's own words say force",
        "tag": "the tag, as this repository writes its tags (`v1.2.0`): for `tag` and `release`, and for `show` to read a release",
        "title": "a pull request's or a release's title; for `tag`, the tag's message",
        "body": "a pull request's body or a release's notes, as text",
        "notes": "a file in the project that holds the pull request's body or the release's notes, instead of `body`",
        "files": "files a `release` carries, relative to the project's folder",
        "number": "a pull request's number: to `show` it, or for `pr` to update it",
        "workflow": "a workflow, by its file (`ci.yml`) or its name: for `workflow`, and to narrow `runs`",
        "run": "a run's id, for `runs`: that run, its jobs, and the end of its log when it failed",
        "commit": "a commit: for `runs`, its runs and checks; for `show`, the commit itself",
        "path": "for `show`, a file or a folder of the repository, read from the host",
        "watch": "true follows a run to its end before answering (`runs`, `workflow`), within a time limit; while the work is checked it is on without being asked",
        "what": "for `list`: `repositories` (an owner's), `pulls`, `releases`, `tags` or `workflows` (the repository's); left out, repositories",
        "limit": "how many items a list answers: 20 when left out, at most 100",
        "topics": "for `settings`: the repository's topics, all of them; ones it has and the list lacks are removed",
        "homepage": "the repository's homepage address, for `create` and `settings` (GitHub only)",
    ]
    public static let guide = """
        Tag git for the repository this project lives in on GitHub (through `gh`) or GitLab (through `glab`): where it \
        stands, where it would go, and putting it there. It is available in every phase, and a call is answered for \
        the phase it is made in. Leave `action` out and the phase chooses: while a turn gathers and while it works, \
        where the folder stands (`folder`: its branch, head commit, remote, files not committed, how far ahead or \
        behind; `remote`: the repository as the host says it, with its visibility; `checks`: the head commit's \
        checks); while a plan is written, the `route` the plan needs (which owner and `why`, whether the name is \
        free, the repository's `conventions` for tags, releases and branches, and `needsWord`, what only the person \
        can ask for); while the work is checked, what was pushed read back (the remote's head against the local \
        head, the head commit's runs watched to their end, and a failed run's `log`). \
        An action that changes something is refused while a turn gathers or plans: put it in the plan as a step, and \
        call it when the step is carried out. \
        To look: `status`; `owners` (who is signed in, and the owners a repository can go under); `list` (`what`: \
        repositories, pulls, releases, tags, workflows); `show` (a repository, or with `number` a pull request, `tag` \
        a release, `commit` a commit and its checks, `path` a file or folder); `runs` (workflow runs, a commit's with \
        `commit`, one with `run`, `watch: true` to follow it to its end; a failed run comes with the end of its \
        `log`); `secrets` (names only, never a value). \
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
        Read a refusal for its fix: a CLI that is not installed (`brew install gh`, `brew install glab`); no login \
        (`gh auth login`, `glab auth login`, which the person runs); a push refused at the ssh key (the Mac is \
        locked: the person unlocks it, and you never switch credentials or change the remote's address); a name \
        that is taken; an owner to choose. \
        It uses the CLI's own login and never reads, prints or passes a token: never ask the person for one. Do not \
        run `gh`, `glab` or `git push` by hand for what an action does: the action reads back what it did, and a \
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
    ]
    /// Every phase of a host's work. In sourcing and strategizing it only reads, as listing them promises.
    public static let phases: [AgentPhase] = [.sourcing, .strategizing, .craft, .test]
    public static let requires: [AgentRequirement] = [.internet]
    public static let keeps: String? = "the routes it has used: which owner each project's repository went under, on this Mac only"
    /// One call at a time: two calls in one folder would race for its git.
    public static let lanes: Int? = 1

    public static func output(from events: [GitFrame]) -> GitResult? { events.compactMap(\.result).last }

    public init() {}

    public func run(_ input: Input, context: Context) -> AsyncThrowingStream<GitFrame, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    // The real tools, found on the PATH this process was started with; `GIT_RECORDED` reads recorded
                    // answers instead, for tests and for a Mac with no CLI.
                    let runner: any CommandRunning = (RecordedRunner.fromEnvironment() as (any CommandRunning)?) ?? ProcessRunner()
                    let git = GitRun(runner: runner, routes: Routes(support: context.host.support), note: context.host.note)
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

    /// The whole call: the request as the core reads it, the run, the answer fitted to the standard.
    public static func perform(_ input: Input, ask: String?, phase: AgentPhase? = nil, directory: String?, git: GitRun) async throws -> GitResult {
        let request = GitRequest(ask: ask, directory: directory, moment: phase.flatMap { GitMoment(rawValue: $0.rawValue) }, action: input.action,
                                 host: input.host, owner: input.owner, name: input.name, description: input.description, isPublic: input.public,
                                 visibility: input.visibility, to: input.to, branch: input.branch, base: input.base, force: input.force,
                                 tag: input.tag, title: input.title, body: input.body, notes: input.notes, files: input.files ?? [],
                                 number: input.number, workflow: input.workflow, run: input.run, commit: input.commit, path: input.path,
                                 watch: input.watch, what: input.what, limit: input.limit, topics: input.topics, homepage: input.homepage)
        return GitResult(try await git.run(request))
    }
}
