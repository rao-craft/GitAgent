import Foundation

/// A host a repository lives on, and the CLI that speaks to it. Everything the agent does on a host goes through that
/// CLI, with the login the CLI already has.
public enum GitHost: String, Codable, Sendable, CaseIterable, Hashable {
    case github, gitlab

    /// The CLI's name, as it is looked for on the PATH.
    public var tool: String { self == .github ? "gh" : "glab" }
    /// The host's address, as a remote's URL names it.
    public var site: String { self == .github ? "github.com" : "gitlab.com" }
    /// The host as a sentence says it.
    public var title: String { self == .github ? "GitHub" : "GitLab" }
    /// How a person gets the CLI: the fix a `device` refusal names.
    public var install: String { "brew install \(tool)" }
    /// How a person signs the CLI in: the fix a `reach` refusal names.
    public var login: String { "\(tool) auth login" }
    public var other: GitHost { self == .github ? .gitlab : .github }
}
