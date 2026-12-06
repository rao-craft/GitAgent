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
    /// How the CLI is installed: what `setup` runs, and the line a `device` refusal names for a terminal.
    public var install: String { "brew install \(tool)" }
    /// How a person signs the CLI in from a terminal: the line a `reach` refusal names beside `login`.
    public var login: String { "\(tool) auth login" }
    /// How `login` signs the CLI in, as a refusal says it.
    public var loginWay: String {
        self == .github ? "it opens a sign-in page for the person, or uses a GH_TOKEN the host holds" : "with a GITLAB_TOKEN the host holds, which it asks the person for by name"
    }
    /// The token the CLI signs in with, which a host keeps for the agent and hands to `login`.
    ///
    /// PIN: THE SCOPES ARE THE CLI'S OWN MINIMUM (read 2026-12-06): `gh auth login` names `repo`, `read:org` and `gist`
    /// for a classic token, and the agent's pushes of workflow files need `workflow`; `glab auth login` names `api` and
    /// `write_repository`. Both token pages take the name and scopes in their address, filled in for the person.
    public var secret: GitSecret {
        switch self {
        case .github:
            return GitSecret(name: "GH_TOKEN",
                             why: "Signs `gh` in to GitHub: a personal access token (classic) with the `repo`, `read:org`, `gist` and `workflow` scopes.",
                             url: "https://github.com/settings/tokens/new?scopes=repo,read:org,gist,workflow&description=gh")
        case .gitlab:
            return GitSecret(name: "GITLAB_TOKEN",
                             why: "Signs `glab` in to GitLab: a personal access token with the `api` and `write_repository` scopes.",
                             url: "https://gitlab.com/-/user_settings/personal_access_tokens?name=glab&scopes=api,write_repository")
        }
    }
    public var other: GitHost { self == .github ? .gitlab : .github }
}
