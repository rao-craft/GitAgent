import Foundation

/// The one door every process goes through. The real one runs the tool it finds on the PATH; a test hands in recorded
/// answers, so no test needs a CLI, a login or a network.
public protocol CommandRunning: Sendable {
    /// Runs a command to its end, or to its time limit.
    func run(_ command: Command) async -> CommandResult
    /// Starts a command that outlives the call that started it (a CLI's sign-in, waiting on a page the person opens),
    /// with everything it prints written to the file `log`. It does not wait for the command to end.
    func start(_ command: Command, log: String) async -> Detached
    /// Whether a process started with `start` is still running.
    func alive(_ pid: Int32) -> Bool
    /// Ends a process started with `start`.
    func stop(_ pid: Int32)
    /// The absolute path a tool is run from, as `run` finds it; nil when it is not there. git is handed `gh`'s own path
    /// as its credential helper for one fetch.
    func locate(_ tool: String) -> String?
}
