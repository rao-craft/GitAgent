import Foundation

/// The route a plan needs: where the repository is or would go, why there, and what the plan must keep to.
public struct RouteFacts: Codable, Sendable, Equatable {
    public var host: GitHost
    public var owner: String
    public var name: String
    /// Why this owner: the call said so, the folder's own remote, a route kept from an earlier push, the folders beside it.
    public var why: String
    /// Whether the repository is already on the host.
    public var exists: Bool
    /// For one that is not: whether `owner/name` is free.
    public var nameFree: Bool?
    /// Its visibility now, or the one a new repository would be given.
    public var visibility: GitVisibility?
    /// The branch the folder is on, which is the branch a push goes to.
    public var branch: String?
    public var defaultBranch: String?
    /// How the repository tags, releases and branches, one sentence each.
    public var conventions: [String]
    /// The repository's own release script, when it has one: releases go through it.
    public var releaseScript: String?
    /// What only the person can ask for, in their own words.
    public var needsWord: [String]

    public init(host: GitHost, owner: String, name: String, why: String, exists: Bool, nameFree: Bool? = nil,
                visibility: GitVisibility? = nil, branch: String? = nil, defaultBranch: String? = nil, conventions: [String] = [],
                releaseScript: String? = nil, needsWord: [String] = []) {
        self.host = host; self.owner = owner; self.name = name; self.why = why; self.exists = exists; self.nameFree = nameFree
        self.visibility = visibility; self.branch = branch; self.defaultBranch = defaultBranch; self.conventions = conventions
        self.releaseScript = releaseScript; self.needsWord = needsWord
    }
}
