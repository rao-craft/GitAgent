import Foundation

/// The sign-ins the agent started and has not read back yet: for each host, the process waiting on the person, the
/// page and code it printed, and when it began, beside the log the CLI writes. In a folder of the folder the host gives
/// the agent (`signin/github.json`, `signin/github.log`), on this Mac only; nothing is written in the project.
///
/// PIN: A DEVICE CODE LIVES 15 MINUTES (GitHub's device flow answers `expires_in: 900`, read 2026-12-06). A record
/// older than that is a sign-in that ended, whatever its process id now names: that id is never signalled.
public struct Signins: Sendable {
    public struct Record: Codable, Sendable, Equatable {
        public var host: GitHost
        /// The CLI's sign-in process, running on its own.
        public var pid: Int32
        /// The page it asked the person to open.
        public var url: String
        /// The one-time code to enter there.
        public var code: String?
        /// When it was started, ISO 8601.
        public var started: String

        public init(host: GitHost, pid: Int32, url: String, code: String?, started: String) {
            self.host = host; self.pid = pid; self.url = url; self.code = code; self.started = started
        }

        /// Whether its code can still be entered at `now`.
        public func live(at now: Date = Date()) -> Bool {
            guard let began = ISO8601DateFormatter().date(from: started) else { return false }
            return now.timeIntervalSince(began) < Signins.lifetime
        }
    }

    /// How long a sign-in's code can be entered.
    public static let lifetime: Double = 900

    /// The folder the records and logs are in.
    public let folder: URL

    /// The sign-ins kept in a host's folder for the agent; nil when the host offers none.
    public init?(support: String?) {
        guard let support, !support.isEmpty else { return nil }
        folder = URL(fileURLWithPath: support, isDirectory: true).appendingPathComponent("signin", isDirectory: true)
    }

    /// Sign-ins in `folder` itself: for a call whose host offers no folder, whose sign-in nothing later reads back.
    public init(folder: URL) { self.folder = folder }

    /// The file the host's CLI writes what its sign-in prints into.
    public func log(_ host: GitHost) -> URL { folder.appendingPathComponent("\(host.rawValue).log") }

    func file(_ host: GitHost) -> URL { folder.appendingPathComponent("\(host.rawValue).json") }

    /// The sign-in kept for a host; nil when none is.
    public func read(_ host: GitHost) -> Record? {
        guard let data = try? Data(contentsOf: file(host)) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    /// Every sign-in kept, by host.
    public func all() -> [Record] { GitHost.allCases.compactMap(read) }

    /// Keeps a host's sign-in, in place of the one it had.
    public func keep(_ record: Record) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(record).write(to: file(record.host), options: .atomic)
    }

    /// Forgets a host's sign-in, its log with it.
    public func forget(_ host: GitHost) {
        try? FileManager.default.removeItem(at: file(host))
        try? FileManager.default.removeItem(at: log(host))
    }

    /// Makes the folder a sign-in's log is written into.
    func prepare() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
}
