import Foundation

/// The reader a `history` read goes through: `gh`'s own login, a GH_TOKEN the host holds (through `gh`, in the child's
/// environment alone), or no one (`curl`, with no token). It carries the token only as a command's withheld
/// environment, never as a string a note could say.
struct HistoryReader: Sendable {
    var reads: HistoryReadAs
    var user: String?
    /// `GH_TOKEN` for the one child that reads with it; nil for `gh`'s own login and for no one.
    var environment: CommandEnvironment?

    static let anonymous = HistoryReader(reads: .anonymous)

    /// The reader as a sentence says it: "as dev-one through gh", "with the GH_TOKEN the host holds", "anonymously".
    var said: String {
        switch reads {
        case .gh: return "as \(user ?? "gh's login") through gh"
        case .token: return "with the GH_TOKEN the host holds\(user.map { " (\($0))" } ?? "")"
        case .anonymous: return "anonymously"
        }
    }

    /// Who GitHub refused, as a SAML refusal says it: "dev-one through gh".
    var whom: String {
        switch reads {
        case .gh: return "\(user ?? "gh's login") through gh"
        case .token: return "\(user ?? "an account") through the GH_TOKEN the host holds"
        case .anonymous: return "an anonymous reader"
        }
    }
}
