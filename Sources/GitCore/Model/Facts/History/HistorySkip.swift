import Foundation

/// Why a reader was not tried: `gh` is not on the PATH, `gh` has no login, the host holds no GH_TOKEN, or `curl` is not
/// on the PATH.
public enum HistorySkip: String, Codable, Sendable, CaseIterable {
    case noCLI = "no-cli"
    case signedOut = "signed-out"
    case noToken = "no-token"
    case noCurl = "no-curl"
}
