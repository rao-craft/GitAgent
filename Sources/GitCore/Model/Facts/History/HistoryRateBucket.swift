import Foundation

/// One of GitHub's rate limits as the last response of its kind said it: how many an hour, how many are left, when it
/// resets (ISO 8601), and for GraphQL what the last query cost.
public struct HistoryRateBucket: Codable, Sendable, Equatable {
    public var limit: Int
    public var remaining: Int
    public var reset: String
    public var cost: Int?

    public init(limit: Int, remaining: Int, reset: String, cost: Int? = nil) { self.limit = limit; self.remaining = remaining; self.reset = reset; self.cost = cost }
}
