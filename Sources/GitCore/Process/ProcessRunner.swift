import Foundation

/// Runs the real tools: the one found on the PATH of the environment it was given, with that environment (so the CLI's
/// own login is the login), told not to ask, and ended when it does not answer in time.
///
/// PIN: A TOKEN GOES ONLY TO THE STANDARD INPUT OF THE COMMAND THAT NEEDS IT, or, for `history`'s reads with one the
/// host holds, to the environment of the one `gh` or `git` child that reads with it (`GH_TOKEN`): never an argument,
/// a file, or this runner's own environment. The environment goes to the child as it came, with a command's own
/// variables (`Command.environment`) laid over it last; nothing in it is looked at but `PATH`. An argument is readable
/// by any process of any user, so a token is never one.
/// PIN: NOTHING ASKS. `GH_PROMPT_DISABLED`, `NO_PROMPT` and `GIT_TERMINAL_PROMPT=0` make a CLI that would ask fail
/// instead, and standard input is closed (or holds the one token given), so a call never waits on a person who is not
/// there.
/// PIN: A DETACHED START HOLDS NOTHING OF THE CALL'S. It runs in a session of its own, with only standard input
/// (`/dev/null`) and its log open: a runner's pipe to its host is never handed down, so the host reads the answer's
/// end while the sign-in still waits (2026-12-06).
public struct ProcessRunner: CommandRunning {
    public let environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) { self.environment = environment }

    /// What every child is told beside its own environment: do not ask, do not page, do not colour, do not look for
    /// an update.
    public static let quiet: [String: String] = [
        "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "GH_PAGER": "cat",
        "NO_PROMPT": "1", "GIT_TERMINAL_PROMPT": "0", "GIT_PAGER": "cat", "PAGER": "cat", "NO_COLOR": "1",
    ]

    /// The environment a child is given: the one this runner was given, told not to ask.
    var child: [String: String] {
        var child = environment
        for (key, value) in Self.quiet { child[key] = value }
        return child
    }

    public func run(_ command: Command) async -> CommandResult {
        guard let path = ToolFinder.find(command.tool, path: environment["PATH"]) else {
            return CommandResult(status: 127, ending: .missing)
        }
        let running = RunningProcess()
        let environment = command.environment?.over(child) ?? child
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

    public func start(_ command: Command, log: String) async -> Detached {
        guard let path = ToolFinder.find(command.tool, path: environment["PATH"]) else { return .missing }
        return Self.spawn(path: path, command: command, log: log, environment: command.environment?.over(child) ?? child)
    }

    public func locate(_ tool: String) -> String? { ToolFinder.find(tool, path: environment["PATH"]) }

    public func alive(_ pid: Int32) -> Bool { pid > 0 && kill(pid, 0) == 0 }

    public func stop(_ pid: Int32) {
        guard pid > 0 else { return }
        kill(pid, SIGTERM)
    }

    /// Starts `path` in a session of its own, its standard input `/dev/null`, everything it prints written to `log`,
    /// and no other descriptor of this process handed down. A thread waits for its end, so a runner that lives on does
    /// not keep it as a zombie.
    static func spawn(path: String, command: Command, log: String, environment: [String: String]) -> Detached {
        var actions = posix_spawn_file_actions_t(nil as OpaquePointer?)
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, log, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)
        if let directory = command.directory { posix_spawn_file_actions_addchdir(&actions, directory) }

        var attributes = posix_spawnattr_t(nil as OpaquePointer?)
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        var mask = sigset_t()
        sigemptyset(&mask)
        posix_spawnattr_setsigmask(&attributes, &mask)
        var defaults = sigset_t()
        sigemptyset(&defaults)
        for signal in [SIGPIPE, SIGHUP, SIGINT, SIGTERM] { sigaddset(&defaults, signal) }
        posix_spawnattr_setsigdefault(&attributes, &defaults)

        let argv: [UnsafeMutablePointer<CChar>?] = ([path] + command.arguments).map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { for pointer in argv + envp { free(pointer) } }
        var pid: pid_t = 0
        let status = posix_spawn(&pid, path, &actions, &attributes, argv, envp)
        guard status == 0 else { return .failed(String(cString: strerror(status))) }
        let child = pid
        Thread {
            var ended: Int32 = 0
            waitpid(child, &ended, 0)
        }.start()
        return .running(pid)
    }
}
