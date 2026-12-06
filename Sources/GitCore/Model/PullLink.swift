import Foundation

/// A pull request named by its link: `https://github.com/<owner>/<name>/pull/<number>` with any tail of path segments
/// (`/files`, `/commits/<sha>`, `/checks`), a trailing slash, a query and a fragment; `http` or `https` in any case, or
/// no scheme; `github.com` or `www.github.com` in any case; or the short form `<owner>/<name>#<number>`. Surrounding
/// whitespace and one pair of angle brackets (as a chat pastes a link) are trimmed first. Owner and name keep the case
/// they were given; a trailing `.git` is dropped from the name.
///
/// PIN: ONE GRAMMAR, ONE TABLE (2026-12-06). A caller that parses links itself (prreview) reads the same forms; one
/// table of forms (`Tests/Fixtures/links.json`) holds both parsers to the same answers. A link to another host is the
/// call's to correct (GitHub only, for now), and so is a link to GitHub's API; anything else that is not a pull
/// request's link cannot be read (`input`).
public struct PullLink: Sendable, Equatable {
    public var owner: String
    public var name: String
    public var number: Int
    /// The path past the number, without its trailing slash: `files`, `commits/<sha>`, `files/<a>..<b>`.
    public var tail: String?
    /// What follows `#`: `discussion_r101`, `issuecomment-202`, `pullrequestreview-303`, `diff-<hex>R14`.
    public var fragment: String?
    /// The text as the call gave it, query and all.
    public var given: String

    public init(owner: String, name: String, number: Int, tail: String? = nil, fragment: String? = nil, given: String) {
        self.owner = owner; self.name = name; self.number = number; self.tail = tail; self.fragment = fragment; self.given = given
    }

    /// The pull request's page, in the case it was given.
    public var url: String { "https://github.com/\(owner)/\(name)/pull/\(number)" }

    /// `owner/name#number`.
    public var said: String { "\(owner)/\(name)#\(number)" }

    static let ownerPattern = "[A-Za-z0-9][A-Za-z0-9-]{0,38}"
    static let namePattern = "[A-Za-z0-9._-]{1,100}"
    static let numberPattern = "[1-9][0-9]{0,9}"

    /// Whether `text` is an owner's name as GitHub takes one.
    public static func isOwner(_ text: String) -> Bool { whole(ownerPattern, text) }

    /// Whether `text` is a repository's name as GitHub takes one (never `.` or `..`).
    public static func isName(_ text: String) -> Bool { whole(namePattern, text) && text != "." && text != ".." }

    /// The pull request a link names; a refusal that says why it names none.
    public static func read(_ text: String) throws -> PullLink {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("<"), trimmed.hasSuffix(">"), trimmed.count >= 2 {
            trimmed = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let unreadable = GitError.input("`url` reads \(text): give a pull request's link (`https://github.com/owner/name/pull/7`) or `owner/name#7`.")

        // The short form.
        if let parts = match("^(\(ownerPattern))/(\(namePattern))#(\(numberPattern))$", trimmed) {
            let name = dropGit(parts[1])
            guard isName(name), let number = Int(parts[2]) else { throw unreadable }
            return PullLink(owner: parts[0], name: name, number: number, given: text)
        }

        // A URL: a scheme or none, then a host.
        var rest = Substring(trimmed)
        var schemed = false
        if let separator = trimmed.range(of: "://") {
            let scheme = trimmed[..<separator.lowerBound].lowercased()
            guard scheme == "http" || scheme == "https" else { throw unreadable }
            rest = trimmed[separator.upperBound...]
            schemed = true
        }
        let hostEnd = rest.firstIndex { "/?#".contains($0) } ?? rest.endIndex
        let host = rest[..<hostEnd].lowercased()
        // With no scheme, only a first part with a dot is a host: an owner never has one.
        guard schemed || host.contains(".") else { throw unreadable }
        var after = rest[hostEnd...]
        var fragment: String?
        if let hash = after.firstIndex(of: "#") {
            let said = String(after[after.index(after: hash)...])
            fragment = said.isEmpty ? nil : said
            after = after[..<hash]
        }
        if let question = after.firstIndex(of: "?") { after = after[..<question] }
        let segments = after.split(separator: "/").map(String.init)

        if host == "api.github.com" {
            let page = segments.count >= 5 && segments[0] == "repos" && segments[3] == "pulls"
                ? "https://github.com/\(segments[1])/\(segments[2])/pull/\(segments[4])" : "https://github.com/<owner>/<name>/pull/<number>"
            throw GitError.call("`url` names GitHub's API (\(text)): give the pull request's page, `\(page)`.")
        }
        guard host == "github.com" || host == "www.github.com" else {
            throw GitError.call("`url` names \(host.isEmpty ? text : host): `history` reads pull requests on github.com only, for now.")
        }
        guard segments.count >= 4, segments[2] == "pull", isOwner(segments[0]) else { throw unreadable }
        let name = dropGit(segments[1])
        guard isName(name), whole(numberPattern, segments[3]), let number = Int(segments[3]) else { throw unreadable }
        let tail = segments.dropFirst(4).joined(separator: "/")
        return PullLink(owner: segments[0], name: name, number: number, tail: tail.isEmpty ? nil : tail, fragment: fragment, given: text)
    }

    static func dropGit(_ name: String) -> String { name.hasSuffix(".git") ? String(name.dropLast(4)) : name }

    static func whole(_ pattern: String, _ text: String) -> Bool { match("^(?:\(pattern))$", text) != nil }

    /// The groups of the first match of `pattern` in `text`; nil when it does not match.
    static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let found = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<max(found.numberOfRanges, 1)).map { index in
            Range(found.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}
