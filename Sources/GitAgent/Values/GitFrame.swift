import Foundation

/// What a run says as it goes. Its progress reaches the host as notes (`host.note`); the frame carries the answer.
public enum GitFrame: Sendable {
    case answered(GitResult)

    public var result: GitResult? {
        if case .answered(let result) = self { return result }
        return nil
    }
}
