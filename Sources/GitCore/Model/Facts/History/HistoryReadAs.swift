import Foundation

/// Who read a pull request's records for `history`: `gh`'s own login, a GH_TOKEN the host holds (through `gh`, in that
/// child's environment alone), or no one (GitHub's REST API over HTTPS with no token, and an anonymous fetch).
public enum HistoryReadAs: String, Codable, Sendable, CaseIterable {
    case gh, token, anonymous
}
