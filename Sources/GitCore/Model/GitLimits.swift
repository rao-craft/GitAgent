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
    /// Installing a CLI with Homebrew, which may first bring itself up to date.
    public var install: Double
    /// How long a sign-in started detached is given to print the page to open and its code.
    public var signin: Double
    /// One `git fetch` of a pull request's commits into `history`'s store, which may carry a repository's whole history
    /// the first time.
    public var fetch: Double

    public init(call: Double = 60, push: Double = 300, watch: Double = 600, poll: Double = 5, appear: Double = 20,
                install: Double = 600, signin: Double = 20, fetch: Double = 600) {
        self.call = call; self.push = push; self.watch = watch; self.poll = poll; self.appear = appear
        self.install = install; self.signin = signin; self.fetch = fetch
    }

    public static let standard = GitLimits()
}
