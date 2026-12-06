import Foundation

/// One call, as the core reads it: what is asked, of which repository, with what, and the moment it was asked in.
public struct GitRequest: Sendable, Equatable {
    /// The person's own words, from the host: the only place a destructive action's permission is read from.
    public var ask: String?
    /// The folder the host works in.
    public var directory: String?
    /// The phase the call was made in; nil from a host that has none.
    public var moment: GitMoment?
    /// What is asked; nil does what the moment needs.
    public var action: GitAction?
    public var host: GitHost?
    public var owner: String?
    public var name: String?
    public var description: String?
    public var isPublic: Bool?
    public var visibility: GitVisibility?
    /// A rename's new name; a mirror's `owner/name` on the other host.
    public var to: String?
    public var branch: String?
    public var base: String?
    public var force: Bool?
    public var tag: String?
    public var title: String?
    public var body: String?
    /// A file holding a pull request's body or a release's notes.
    public var notes: String?
    /// Files a release carries.
    public var files: [String]
    public var number: Int?
    public var workflow: String?
    public var run: Int?
    public var commit: String?
    /// A file or folder of the repository, for `show`.
    public var path: String?
    public var watch: Bool?
    public var what: GitListing?
    public var limit: Int?
    public var topics: [String]?
    public var homepage: String?
    /// A pull request's link on github.com (any tail, query or fragment), or `owner/name#7`, for `history`.
    public var url: String?
    /// The absolute folder outside the project's that `history` writes into.
    public var into: String?

    public init(ask: String? = nil, directory: String? = nil, moment: GitMoment? = nil, action: GitAction? = nil, host: GitHost? = nil,
                owner: String? = nil, name: String? = nil, description: String? = nil, isPublic: Bool? = nil,
                visibility: GitVisibility? = nil, to: String? = nil, branch: String? = nil, base: String? = nil, force: Bool? = nil,
                tag: String? = nil, title: String? = nil, body: String? = nil, notes: String? = nil, files: [String] = [],
                number: Int? = nil, workflow: String? = nil, run: Int? = nil, commit: String? = nil, path: String? = nil,
                watch: Bool? = nil, what: GitListing? = nil, limit: Int? = nil, topics: [String]? = nil, homepage: String? = nil,
                url: String? = nil, into: String? = nil) {
        self.ask = ask; self.directory = directory; self.moment = moment; self.action = action; self.host = host
        self.owner = owner; self.name = name; self.description = description; self.isPublic = isPublic
        self.visibility = visibility; self.to = to; self.branch = branch; self.base = base; self.force = force
        self.tag = tag; self.title = title; self.body = body; self.notes = notes; self.files = files
        self.number = number; self.workflow = workflow; self.run = run; self.commit = commit; self.path = path
        self.watch = watch; self.what = what; self.limit = limit; self.topics = topics; self.homepage = homepage
        self.url = url; self.into = into
    }

    /// How many items a list answers: 20 when left out, never more than 100.
    public var count: Int { min(max(limit ?? 20, 1), 100) }

    /// The call as an action reads it: the person's words, the folder, the moment and the action, and of its fields
    /// only `fields`; every other field is left out, as if the call had not given it.
    public func reading(_ fields: [GitField]) -> GitRequest {
        var read = GitRequest(ask: ask, directory: directory, moment: moment, action: action)
        for field in fields {
            switch field {
            case .host: read.host = host
            case .owner: read.owner = owner
            case .name: read.name = name
            case .description: read.description = description
            case .public: read.isPublic = isPublic
            case .visibility: read.visibility = visibility
            case .to: read.to = to
            case .branch: read.branch = branch
            case .base: read.base = base
            case .force: read.force = force
            case .tag: read.tag = tag
            case .title: read.title = title
            case .body: read.body = body
            case .notes: read.notes = notes
            case .files: read.files = files
            case .number: read.number = number
            case .workflow: read.workflow = workflow
            case .run: read.run = run
            case .commit: read.commit = commit
            case .path: read.path = path
            case .watch: read.watch = watch
            case .what: read.what = what
            case .limit: read.limit = limit
            case .topics: read.topics = topics
            case .homepage: read.homepage = homepage
            case .url: read.url = url
            case .into: read.into = into
            }
        }
        return read
    }
}
