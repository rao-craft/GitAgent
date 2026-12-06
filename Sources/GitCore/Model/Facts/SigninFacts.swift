import Foundation

/// Where a host's CLI stands with its login, as `login` and `status` read it: signed in and as whom, a sign-in page the
/// person has yet to finish (its address and one-time code), or a token asked for by name. Never a token.
public struct SigninFacts: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable, CaseIterable {
        /// The CLI is signed in, as `user`.
        case signedIn
        /// A sign-in the agent started waits on the person: they open `url` and enter `code` there.
        case waiting
        /// A sign-in the agent started ended without a login: its code ran out, or the person did not finish.
        case ended
        /// The CLI signs in with a token the host does not hold yet: the person enters `secret` into the host.
        case asked
    }

    public var host: GitHost
    public var state: State
    /// Who the CLI is signed in as.
    public var user: String?
    /// The page to open (`waiting`), or where a token is made (`asked`).
    public var url: String?
    /// The one-time code to enter at `url`. Short-lived, and not a credential.
    public var code: String?
    /// The name of the token asked for (`GH_TOKEN`, `GITLAB_TOKEN`).
    public var secret: String?
    /// When the sign-in was started, ISO 8601.
    public var started: String?

    public init(host: GitHost, state: State, user: String? = nil, url: String? = nil, code: String? = nil, secret: String? = nil,
                started: String? = nil) {
        self.host = host; self.state = state; self.user = user; self.url = url; self.code = code; self.secret = secret
        self.started = started
    }
}
