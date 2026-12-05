import Foundation

/// A repository on a host: `tidewater/tidegauge` on GitHub. A GitLab owner may be a group inside a group
/// (`tidewater/charts`).
public struct RepoRef: Hashable, Codable, Sendable {
    public var host: GitHost
    public var owner: String
    public var name: String

    public init(host: GitHost, owner: String, name: String) { self.host = host; self.owner = owner; self.name = name }

    /// `owner/name`, as both CLIs take it.
    public var full: String { owner + "/" + name }

    /// The address a remote is given.
    public func address(_ scheme: RemoteScheme) -> String {
        scheme == .ssh ? "git@\(host.site):\(full).git" : "https://\(host.site)/\(full).git"
    }

    /// The repository a remote's address names, in any spelling git takes; nil for an address on another host.
    public init?(remote address: String) {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(?:https?://(?:[^@/]+@)?|ssh://git@|git@|git://)(github\.com|gitlab\.com)[:/](.+?)(?:\.git)?/?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let site = Range(match.range(at: 1), in: text), let path = Range(match.range(at: 2), in: text) else { return nil }
        let parts = text[path].split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        self.init(host: text[site] == "github.com" ? .github : .gitlab, owner: parts.dropLast().joined(separator: "/"), name: parts[parts.count - 1])
    }

    /// `owner/name` as a call writes it, on `host`; nil when it is not two parts.
    public init?(full: String, host: GitHost) {
        let parts = full.split(separator: "/").map(String.init)
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        self.init(host: host, owner: parts.dropLast().joined(separator: "/"), name: parts[parts.count - 1])
    }
}
