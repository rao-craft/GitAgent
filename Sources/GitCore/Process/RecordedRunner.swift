import Foundation

/// Recorded answers in place of the tools, for tests and for a Mac with no CLI: each command line (or its first words)
/// has the answers it gives, in order, and every command asked is kept, so a test reads what was run.
///
/// A recording's key matches a command that is the key or begins with it and a space; the longest key wins. A key
/// with several answers gives them in order and repeats the last. A command with no recording answers exit 127 and
/// says so, which no test passes by accident.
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

    private let lock = NSLock()
    private var rules: [Rule] = []
    private var asked: [Command] = []

    public init() {}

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

    public func run(_ command: Command) async -> CommandResult { answer(command) }

    private func answer(_ command: Command) -> CommandResult {
        lock.lock()
        defer { lock.unlock() }
        asked.append(command)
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
