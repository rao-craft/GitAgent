import Foundation

/// How long each kind of call may take. No call waits without one: a CLI that does not answer in time is ended, and
/// the call is refused as the host out of reach.
public struct GitLimits: Sendable, Equatable {
    /// One call of a CLI or of git that reads or changes one thing.
    public var call: Double
    /// A push, which carries the repository's objects.
    public var push: Double
    /// Watching runs to their end.
    public var watch: Double
    /// Between two looks at a run being watched.
    public var poll: Double
    /// How long a run that was just started, or a commit that was just pushed, is given to show up.
    public var appear: Double

    public init(call: Double = 60, push: Double = 300, watch: Double = 600, poll: Double = 5, appear: Double = 20) {
        self.call = call; self.push = push; self.watch = watch; self.poll = poll; self.appear = appear
    }

    public static let standard = GitLimits()
}
