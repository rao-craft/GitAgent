import Foundation

/// Recorded answers in place of the tools, for tests and for a Mac with no CLI: each command line (or its first words)
/// has the answers it gives, in order, and every command asked is kept, so a test reads what was run.
///
/// A recording's key matches a command that is the key or begins with it and a space; the longest key wins. A key
/// with several answers gives them in order and repeats the last. A command with no recording answers exit 127 and
/// says so, which no test passes by accident. A detached start (`onStart`) writes what it prints into its log at once
/// and runs until a test ends it (`end`) or the agent stops it. A command's environment is kept by its names alone,
/// never a value. Every tool is found at `/recorded/bin/<tool>` unless `paths` says otherwise.
public final class RecordedRunner: CommandRunning, @unchecked Sendable {
    /// One recording as a file holds it (`GIT_RECORDED`).
    public struct Recording: Codable, Sendable {
        public var command: String
        public var directory: String?
        public var status: Int32?
        public var out: String?
        public var err: String?
        public var ending: CommandResult.Ending?
    }

    /// The environment variable that names a file of recordings: a JSON list of `Recording`.
    public static let variable = "GIT_RECORDED"

    private struct Rule {
        var key: String
        var directory: String?
        var answers: [CommandResult]
    }

    /// What a detached start prints, the id it runs as, and whether it has already ended by the time it is read.
    private struct Start {
        var key: String
        var out: String
        var pid: Int32
        var ends: Bool
    }

    private let lock = NSLock()
    private var rules: [Rule] = []
    private var starts: [Start] = []
    private var asked: [Command] = []
    private var living: Set<Int32> = []
    private var ended: [Int32] = []
    private var tools: [String: String?] = [:]

    public init() {}

    /// Where a tool is found (`locate`); nil makes it one that is not there.
    public func path(_ tool: String, _ path: String?) {
        lock.lock()
        tools[tool] = .some(path)
        lock.unlock()
    }

    public func locate(_ tool: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let found = tools[tool] { return found }
        return "/recorded/bin/" + tool
    }

    /// The recordings a file holds; nil when the environment names none.
    public static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> RecordedRunner? {
        guard let path = environment[variable], !path.isEmpty,
              let data = FileManager.default.contents(atPath: path),
              let recordings = try? JSONDecoder().decode([Recording].self, from: data) else { return nil }
        let runner = RecordedRunner()
        for item in recordings {
            runner.on(item.command, in: item.directory, status: item.status ?? 0, out: item.out ?? "", err: item.err ?? "",
                      ending: item.ending ?? .exited)
        }
        return runner
    }

    /// Adds an answer for a command line, after any it already has.
    @discardableResult
    public func on(_ line: String, in directory: String? = nil, status: Int32 = 0, out: String = "", err: String = "",
                   ending: CommandResult.Ending = .exited) -> RecordedRunner {
        let answer = CommandResult(status: status, out: out, err: err, ending: ending)
        lock.lock()
        defer { lock.unlock() }
        if let index = rules.firstIndex(where: { $0.key == line && $0.directory == directory }) {
            rules[index].answers.append(answer)
        } else {
            rules.append(Rule(key: line, directory: directory, answers: [answer]))
        }
        return self
    }

    /// Replaces every answer a command line has with one.
    @discardableResult
    public func now(_ line: String, in directory: String? = nil, status: Int32 = 0, out: String = "", err: String = "") -> RecordedRunner {
        lock.lock()
        rules.removeAll { $0.key == line && $0.directory == directory }
        lock.unlock()
        return on(line, in: directory, status: status, out: out, err: err)
    }

    /// Adds what a detached start of a command line prints into its log, and the id it runs as; with `ends`, a start
    /// that has already ended when it is first looked at (a CLI that failed at once).
    @discardableResult
    public func onStart(_ line: String, out: String, pid: Int32 = 4242, ends: Bool = false) -> RecordedRunner {
        lock.lock()
        defer { lock.unlock() }
        starts.removeAll { $0.key == line }
        starts.append(Start(key: line, out: out, pid: pid, ends: ends))
        return self
    }

    /// Marks a process as running, as one a run before this one started would be.
    public func running(_ pid: Int32) {
        lock.lock()
        living.insert(pid)
        lock.unlock()
    }

    /// Ends a detached start, as its CLI would when the person finished (or the code ran out), adding `out` to its log.
    public func end(_ pid: Int32, log: String? = nil, out: String = "") {
        lock.lock()
        living.remove(pid)
        lock.unlock()
        if let log, !out.isEmpty, let handle = FileHandle(forWritingAtPath: log) {
            handle.seekToEndOfFile()
            handle.write(Data(out.utf8))
            try? handle.close()
        }
    }

    public func run(_ command: Command) async -> CommandResult { answer(command) }

    public func start(_ command: Command, log: String) async -> Detached { begin(command, log: log) }

    private func begin(_ command: Command, log: String) -> Detached {
        lock.lock()
        defer { lock.unlock() }
        asked.append(Self.kept(command))
        let line = command.line
        guard let found = starts.filter({ line == $0.key || line.hasPrefix($0.key + " ") }).max(by: { $0.key.count < $1.key.count }) else {
            return .failed("no recording for: \(line)")
        }
        guard FileManager.default.createFile(atPath: log, contents: Data(found.out.utf8)) else { return .failed("the log \(log) could not be written") }
        if !found.ends { living.insert(found.pid) }
        return .running(found.pid)
    }

    public func alive(_ pid: Int32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return living.contains(pid)
    }

    public func stop(_ pid: Int32) {
        lock.lock()
        defer { lock.unlock() }
        if living.remove(pid) != nil { ended.append(pid) }
    }

    /// The detached starts the agent stopped, in order.
    public var stopped: [Int32] {
        lock.lock()
        defer { lock.unlock() }
        return ended
    }

    /// A command as it is kept: its environment by names alone.
    static func kept(_ command: Command) -> Command {
        var kept = command
        kept.environment = command.environment?.withheld
        return kept
    }

    private func answer(_ command: Command) -> CommandResult {
        lock.lock()
        defer { lock.unlock() }
        asked.append(Self.kept(command))
        let line = command.line
        var best: Int?
        for (index, rule) in rules.enumerated() {
            guard rule.directory == nil || rule.directory == command.directory else { continue }
            guard line == rule.key || line.hasPrefix(rule.key + " ") else { continue }
            if let current = best {
                let held = rules[current]
                let longer = rule.key.count > held.key.count
                let closer = rule.key.count == held.key.count && rule.directory != nil && held.directory == nil
                if longer || closer { best = index }
            } else {
                best = index
            }
        }
        guard let best else { return CommandResult(status: 127, err: "no recording for: \(line)") }
        if rules[best].answers.count > 1 { return rules[best].answers.removeFirst() }
        return rules[best].answers[0]
    }

    /// Every command asked, in order.
    public var calls: [Command] {
        lock.lock()
        defer { lock.unlock() }
        return asked
    }

    /// Every command asked, as a person would type it.
    public var lines: [String] { calls.map(\.line) }

    /// Whether a command that is `line`, or begins with it, was asked.
    public func ran(_ line: String) -> Bool { lines.contains { $0 == line || $0.hasPrefix(line + " ") } }
}
