import Foundation

/// How a command ended and what it printed.
public struct CommandResult: Sendable, Equatable {
    public enum Ending: String, Codable, Sendable {
        /// It ran and exited with `status`.
        case exited
        /// The tool is not on the PATH.
        case missing
        /// It did not answer in time and was ended.
        case timedOut
    }

    public var status: Int32
    public var out: String
    public var err: String
    public var ending: Ending

    public init(status: Int32 = 0, out: String = "", err: String = "", ending: Ending = .exited) {
        self.status = status; self.out = out; self.err = err; self.ending = ending
    }

    public var ok: Bool { ending == .exited && status == 0 }
    /// What it printed, without the newline at its end.
    public var text: String { out.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Everything it said, errors first: what a failure is read from.
    public var said: String { (err + "\n" + out).trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The last lines of what it said, for a sentence that quotes it.
    public func tail(_ lines: Int = 4) -> String {
        said.split(separator: "\n").suffix(lines).joined(separator: " / ")
    }
}
