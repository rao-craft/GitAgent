import Foundation

/// The one door every process goes through. The real one runs the tool it finds on the PATH; a test hands in recorded
/// answers, so no test needs a CLI, a login or a network.
public protocol CommandRunning: Sendable {
    func run(_ command: Command) async -> CommandResult
}
