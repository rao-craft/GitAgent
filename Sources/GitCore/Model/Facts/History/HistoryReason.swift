import Foundation

/// Why no reader could read the pull request, in a sign-in answer: nothing to read with (`signed-out`); every reader
/// answered 404, which GitHub answers alike for a private repository this login cannot see and for one that is not
/// there (`private-or-missing`); or GitHub refused the token read with, a held GH_TOKEN or `gh`'s own (`token-refused`,
/// 401).
public enum HistoryReason: String, Codable, Sendable, CaseIterable {
    case signedOut = "signed-out"
    case privateOrMissing = "private-or-missing"
    case tokenRefused = "token-refused"
}
