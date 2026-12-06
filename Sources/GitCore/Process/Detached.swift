import Foundation

/// How a detached start went: the process running on its own (its id), the tool not on the PATH, or a start that
/// failed, with why.
public enum Detached: Sendable, Equatable {
    case running(Int32)
    case missing
    case failed(String)
}
