import Foundation

/// What `history` answers (`git-history/1`): which pull request, how it was read, and with something read, the pull
/// request as GitHub records it, the store its commits were fetched into, the records written beside it, what could not
/// be fetched or read and why, and where GitHub's rate limits stood. A sign-in answer (`access.read` false) carries
/// only the pull request, the link, `into` and `access`.
///
/// PIN: A MANIFEST, NEVER A COPY. The records themselves are files under `into`; this says where each is, how many items
/// it holds and whether every page was read, so a caller reads the files it needs and knows what is whole.
public struct HistoryFacts: Codable, Sendable, Equatable {
    public static let formatName = "git-history/1"

    public var format: String
    public var number: Int
    /// `https://github.com/<owner>/<name>/pull/<number>`, as GitHub writes the repository once read.
    public var url: String
    public var link: HistoryLink?
    /// The folder the call wrote into, absolute, as the call named it.
    public var into: String
    public var access: HistoryAccess
    public var pull: HistoryPull?
    public var store: HistoryStore?
    public var records: [HistoryRecord]?
    public var fetched: [HistoryFetch]?
    public var unfetched: [HistoryUnfetched]?
    public var unread: [HistoryUnread]?
    public var rate: HistoryRate?

    public init(number: Int, url: String, link: HistoryLink? = nil, into: String, access: HistoryAccess, pull: HistoryPull? = nil,
                store: HistoryStore? = nil, records: [HistoryRecord]? = nil, fetched: [HistoryFetch]? = nil, unfetched: [HistoryUnfetched]? = nil,
                unread: [HistoryUnread]? = nil, rate: HistoryRate? = nil) {
        format = Self.formatName
        self.number = number; self.url = url; self.link = link; self.into = into; self.access = access; self.pull = pull
        self.store = store; self.records = records; self.fetched = fetched; self.unfetched = unfetched; self.unread = unread; self.rate = rate
    }
}
