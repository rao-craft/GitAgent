import Foundation

/// Which owner a folder's repository goes under, by a fixed order of facts: the call's `owner`; the folder's own
/// remote; the routes kept from earlier pushes; the owners of the repositories beside the folder; and with none of
/// those, the login's only owner.
///
/// PIN: ONE CANDIDATE DECIDES, TWO ASK. Each rule that leaves exactly one owner decides, and says why. A rule that
/// leaves two or more is not broken by a guess: the call is refused, listing them, and the model (or the person) says
/// which with `owner`. A rule that leaves none hands on to the next.
public enum OwnerRouting {
    public struct Candidate: Hashable, Sendable {
        public var host: GitHost
        public var owner: String
        public init(host: GitHost, owner: String) { self.host = host; self.owner = owner }
        var said: String { "\(owner) (\(host.title))" }
    }

    public struct Decision: Sendable, Equatable {
        public var host: GitHost
        public var owner: String
        public var why: String
    }

    /// What the rules read. `accountOwners` is asked for only when nothing nearer decides.
    public struct Facts: Sendable {
        public var owner: String?
        public var host: GitHost?
        public var origin: RepoRef?
        public var own: [Routes.Route]
        public var beside: [Routes.Route]
        public var siblings: [RepoRef]

        public init(owner: String? = nil, host: GitHost? = nil, origin: RepoRef? = nil, own: [Routes.Route] = [],
                    beside: [Routes.Route] = [], siblings: [RepoRef] = []) {
            self.owner = owner; self.host = host; self.origin = origin; self.own = own; self.beside = beside; self.siblings = siblings
        }
    }

    /// The owner the facts on this Mac decide; nil when none of them says, and the login's owners are next.
    public static func local(_ facts: Facts) throws -> Decision? {
        let everywhere = facts.own.map { Candidate(host: $0.host, owner: $0.owner) } + facts.beside.map { Candidate(host: $0.host, owner: $0.owner) }
            + facts.siblings.map { Candidate(host: $0.host, owner: $0.owner) }
        if let owner = facts.owner, !owner.isEmpty {
            // The call said the owner; the host is the call's, or the one host that owner is seen on here.
            let seen = Set(everywhere.filter { $0.owner.lowercased() == owner.lowercased() }.map(\.host))
            let host = facts.host ?? facts.origin?.host ?? (seen.count == 1 ? seen.first! : .github)
            return Decision(host: host, owner: owner, why: "the call named the owner")
        }
        if let origin = facts.origin, facts.host == nil || facts.host == origin.host {
            return Decision(host: origin.host, owner: origin.owner, why: "the folder's own remote is \(origin.full) on \(origin.host.title)")
        }
        func on(_ candidates: [Candidate]) -> [Candidate] {
            var seen: Set<String> = []
            return candidates.filter { facts.host == nil || $0.host == facts.host }
                .filter { seen.insert($0.host.rawValue + "/" + $0.owner.lowercased()).inserted }
        }
        for (candidates, source) in [(on(facts.own.map { Candidate(host: $0.host, owner: $0.owner) }), "the route kept for this folder"),
                                     (on(facts.beside.map { Candidate(host: $0.host, owner: $0.owner) }), "the routes kept for the folders beside this one")] {
            if candidates.count == 1 { return Decision(host: candidates[0].host, owner: candidates[0].owner, why: source + " goes to \(candidates[0].said)") }
            if candidates.count > 1 { throw which(candidates, from: source) }
        }
        let beside = on(facts.siblings.map { Candidate(host: $0.host, owner: $0.owner) })
        if beside.count == 1 {
            let count = facts.siblings.filter { $0.host == beside[0].host && $0.owner.lowercased() == beside[0].owner.lowercased() }.count
            let repositories = count == 1 ? "the repository beside this folder is" : "the \(count) repositories beside this folder are all"
            return Decision(host: beside[0].host, owner: beside[0].owner, why: "\(repositories) under \(beside[0].said)")
        }
        if beside.count > 1 {
            let counted = beside.map { candidate -> String in
                let count = facts.siblings.filter { $0.host == candidate.host && $0.owner.lowercased() == candidate.owner.lowercased() }.count
                return "\(candidate.said), \(count) beside this folder"
            }
            throw GitError.call("Which owner? The repositories beside this folder are under more than one: \(counted.joined(separator: "; ")). Say which with `owner`.")
        }
        return nil
    }

    /// The owner when nothing on this Mac says: the login's only owner, or a refusal listing its owners.
    public static func account(_ account: OwnerFacts) throws -> Decision {
        guard let user = account.user else { throw GitError.reach(account.note ?? "\(account.host.tool) has no login: run `\(account.host.login)`.") }
        if account.orgs.isEmpty {
            return Decision(host: account.host, owner: user, why: "\(user) is the only owner this \(account.host.title) login has")
        }
        throw GitError.call("Which owner? Nothing here says where this folder goes (no remote, no kept route, no repository beside it), and the \(account.host.title) login has \(account.all.count): \(account.all.joined(separator: ", ")). Say which with `owner`.")
    }

    static func which(_ candidates: [Candidate], from source: String) -> GitError {
        GitError.call("Which owner? \(source.prefix(1).uppercased() + source.dropFirst()) name more than one: \(candidates.map(\.said).joined(separator: ", ")). Say which with `owner`.")
    }
}
