import Foundation

/// The phase of a host's work a call was made in, by the names Granite gives its phases. The core keeps its own, so
/// it needs no Granite: the agent maps one to the other by name.
public enum GitMoment: String, Sendable, CaseIterable {
    /// What an answer or a plan will stand on is gathered: where the folder stands.
    case sourcing
    /// A plan is written: the route it needs.
    case strategizing
    /// The work is done.
    case craft
    /// The work is checked: what was pushed is read back, and its checks are watched to their end.
    case test

    /// Whether a call made now may change anything.
    public var changes: Bool { self == .craft || self == .test }

    /// What a call made now that names no action does: where the folder stands while a turn gathers and while it
    /// works, the route while a plan is written, what was pushed read back while the work is checked.
    public var bare: GitDefault {
        switch self {
        case .sourcing, .craft: return .status
        case .strategizing: return .route
        case .test: return .verify
        }
    }
}
