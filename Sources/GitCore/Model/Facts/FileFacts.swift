import Foundation

/// A file or a folder of a repository, read from the host at a branch, tag or commit.
public struct FileFacts: Codable, Sendable, Equatable {
    public var path: String
    public var ref: String?
    /// `file` or `folder`.
    public var kind: String
    /// A file's text, up to `FileFacts.limit` characters.
    public var text: String?
    /// A folder's entries; a folder's own end in `/`.
    public var entries: [String]?
    public var size: Int?
    /// True when the text was cut at the limit.
    public var cut: Bool?

    public static let limit = 12_000

    public init(path: String, ref: String? = nil, kind: String, text: String? = nil, entries: [String]? = nil, size: Int? = nil, cut: Bool? = nil) {
        self.path = path; self.ref = ref; self.kind = kind; self.text = text; self.entries = entries; self.size = size; self.cut = cut
    }
}
