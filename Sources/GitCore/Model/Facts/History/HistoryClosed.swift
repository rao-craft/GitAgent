import Foundation

/// When a pull request closed without being merged.
public struct HistoryClosed: Codable, Sendable, Equatable {
    public var at: String

    public init(at: String) { self.at = at }
}
