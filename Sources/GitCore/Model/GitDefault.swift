import Foundation

/// What a call that names no action does, by the moment it is made in (`GitMoment.bare`): where the folder stands
/// (`status`, which a call may also name), the route a plan needs, or what was pushed read back with its checks
/// watched to their end. Each only looks.
public enum GitDefault: String, Sendable, CaseIterable {
    case status, route, verify

    /// The action of the same name, for one a call may also name; nil for one only a moment asks for.
    public var action: GitAction? { GitAction(rawValue: rawValue) }

    /// The fields of a call it reads; every other field is left out before it runs (`GitRequest.reading`).
    public var reads: [GitField] {
        switch self {
        case .status: return GitAction.status.reads
        // The owner, host and name a new repository would take, and the visibility it would be given.
        case .route: return [.host, .owner, .name, .public, .visibility]
        case .verify: return []
        }
    }

    /// The parts every answer of it carries: the folder, and for a route its tag convention.
    public var gives: [GitAnswerKey] {
        switch self {
        case .status: return GitAction.status.gives
        case .route: return [.folder, .convention]
        case .verify: return [.folder]
        }
    }

    /// The parts an answer of it carries for some folders: a remote on a host, and once what was pushed is what is
    /// here, its runs and checks, and a failed run's log.
    public var mayGive: [GitAnswerKey] {
        switch self {
        case .status: return GitAction.status.mayGive
        case .route: return [.host, .repository, .remote, .route]
        case .verify: return [.host, .repository, .remote, .checks, .runs, .run, .log]
        }
    }
}
