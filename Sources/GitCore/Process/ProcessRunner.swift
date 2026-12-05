import Foundation

/// Runs the real tools: the one found on the PATH of the environment it was given, with that environment (so the CLI's
/// own login is the login), told not to ask, and ended when it does not answer in time.
///
/// PIN: NO TOKEN IS READ, PRINTED, TAKEN OR PASSED. The environment goes to the child as it came; nothing in it is
/// looked at but `PATH`. A CLI signs in with what it has kept for itself.
/// PIN: NOTHING ASKS. `GH_PROMPT_DISABLED`, `NO_PROMPT` and `GIT_TERMINAL_PROMPT=0` make a CLI that would ask fail
/// instead, and standard input is closed, so a call never waits on a person who is not there.
public struct ProcessRunner: CommandRunning {
    public let environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) { self.environment = environment }

    /// What every child is told beside its own environment: do not ask, do not page, do not colour, do not look for
    /// an update.
    public static let quiet: [String: String] = [
        "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "GH_PAGER": "cat",
        "NO_PROMPT": "1", "GIT_TERMINAL_PROMPT": "0", "GIT_PAGER": "cat", "PAGER": "cat", "NO_COLOR": "1",
    ]

    public func run(_ command: Command) async -> CommandResult {
        guard let path = ToolFinder.find(command.tool, path: environment["PATH"]) else {
            return CommandResult(status: 127, ending: .missing)
        }
        var child = environment
        for (key, value) in Self.quiet { child[key] = value }
        let running = RunningProcess()
        let environment = child
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: running.run(path: path, command: command, environment: environment))
                }
            }
        } onCancel: {
            running.stop()
        }
    }
}
