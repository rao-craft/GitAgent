import Foundation

/// The routes the agent keeps: which owner a folder's repository went under, written after a create or a push that
/// was read back. One file, `routes.json`, in the folder the host gives the agent (`AgentHost.support`), on this Mac
/// only; nothing is written in the project.
public struct Routes: Sendable {
    public struct Route: Codable, Sendable, Equatable {
        /// The project's folder, absolute.
        public var folder: String
        public var host: GitHost
        public var owner: String
        public var name: String
        /// When it was last kept, ISO 8601.
        public var at: String

        public init(folder: String, host: GitHost, owner: String, name: String, at: String) {
            self.folder = folder; self.host = host; self.owner = owner; self.name = name; self.at = at
        }
    }

    private struct File: Codable {
        var routes: [Route]
    }

    public let file: URL

    /// The routes kept in a host's folder; nil when the host offers none, and then nothing is kept.
    public init?(support: String?) {
        guard let support, !support.isEmpty else { return nil }
        file = URL(fileURLWithPath: support, isDirectory: true).appendingPathComponent("routes.json")
    }

    public func all() -> [Route] {
        guard let data = try? Data(contentsOf: file), let read = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return read.routes
    }

    /// Keeps a folder's route on a host, in place of the one it had there.
    public func keep(folder: String, _ ref: RepoRef, at date: Date = Date()) throws {
        let path = Self.standard(folder)
        var routes = all().filter { !($0.folder == path && $0.host == ref.host) }
        routes.append(Route(folder: path, host: ref.host, owner: ref.owner, name: ref.name, at: ISO8601DateFormatter().string(from: date)))
        try write(routes)
    }

    /// Forgets every route to a repository that is gone.
    public func forget(_ ref: RepoRef) throws {
        let routes = all()
        let kept = routes.filter { !($0.host == ref.host && $0.owner.lowercased() == ref.owner.lowercased() && $0.name.lowercased() == ref.name.lowercased()) }
        if kept.count != routes.count { try write(kept) }
    }

    /// The routes that say where `folder` goes: its own, and failing those the routes of the folders beside it.
    public func near(_ folder: String) -> (own: [Route], beside: [Route]) {
        let path = Self.standard(folder)
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
        let routes = all()
        return (routes.filter { $0.folder == path },
                routes.filter { $0.folder != path && URL(fileURLWithPath: $0.folder).deletingLastPathComponent().path == parent })
    }

    private func write(_ routes: [Route]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(File(routes: routes.sorted { ($0.folder, $0.host.rawValue) < ($1.folder, $1.host.rawValue) })).write(to: file, options: .atomic)
    }

    static func standard(_ folder: String) -> String { URL(fileURLWithPath: folder, isDirectory: true).standardizedFileURL.path }
}
