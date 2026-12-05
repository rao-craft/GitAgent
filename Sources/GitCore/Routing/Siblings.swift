import Foundation

/// The repositories beside a folder: each folder next to it that is a git repository whose `origin` is on GitHub or
/// GitLab. Read from each one's own `.git/config`, so nothing runs and nothing is asked of a host.
public enum Siblings {
    /// At most this many folders are read: a folder among thousands says nothing more with the rest.
    static let limit = 300

    public static func read(beside folder: String) -> [RepoRef] {
        let own = URL(fileURLWithPath: folder, isDirectory: true).standardizedFileURL
        let parent = own.deletingLastPathComponent()
        guard let entries = try? FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return [] }
        var found: [RepoRef] = []
        for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).prefix(limit) where entry.standardizedFileURL.path != own.path {
            guard let text = try? String(contentsOf: entry.appendingPathComponent(".git/config"), encoding: .utf8),
                  let address = origin(in: text), let ref = RepoRef(remote: address) else { continue }
            found.append(ref)
        }
        return found
    }

    /// The `url` of `[remote "origin"]` in a git config's text.
    static func origin(in config: String) -> String? {
        var inside = false
        for raw in config.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                inside = line.replacingOccurrences(of: " ", with: "") == "[remote\"origin\"]"
                continue
            }
            guard inside, line.hasPrefix("url") else { continue }
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == "url" {
                return parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}
