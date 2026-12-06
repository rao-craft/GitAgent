import Foundation

/// Where GitHub's rate limits stood when the read ended: REST's (`core`, from the last response's `x-ratelimit-*`
/// headers) and GraphQL's (`rateLimit`, from the last query).
public struct HistoryRate: Codable, Sendable, Equatable {
    public var core: HistoryRateBucket?
    public var graphql: HistoryRateBucket?

    public init(core: HistoryRateBucket? = nil, graphql: HistoryRateBucket? = nil) { self.core = core; self.graphql = graphql }
}
