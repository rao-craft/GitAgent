import Foundation

/// How a repository tags, read from the tags it has: whether versions carry a `v`, whether tags are annotated, which
/// names move with every release (`latest`, or a version that has build tags beside it), and whether a name that is
/// taken gets a number after it (`v0.4.0-2`).
public struct TagConvention: Codable, Sendable, Equatable {
    /// `v` when versions are written `v1.2.3`; empty when they are bare; nil when there are no version tags.
    public var prefix: String?
    /// Whether tags are annotated (`git tag -a`): true when most are, and when there are none yet.
    public var annotated: Bool
    /// Tags that move: a floating name (`latest`), or a version that has numbered builds beside it.
    public var floating: [String]
    /// Whether the repository numbers a taken name (`v0.4.0-2`).
    public var numbered: Bool
    /// The highest version tag, when there is one.
    public var latest: String?
    /// The names a next version would take, by this repository's own pattern.
    public var next: [String]
    /// The pattern in a sentence, for a plan.
    public var said: String

    static let floatingNames: Set<String> = ["latest", "stable", "nightly", "edge", "current"]

    public static func read(_ tags: [TagFacts]) -> TagConvention {
        let names = tags.map(\.name)
        let versions = names.compactMap { name -> (name: String, numbers: [Int])? in
            guard let numbers = version(of: name) else { return nil }
            return (name, numbers)
        }
        let prefixed = versions.filter { $0.name.hasPrefix("v") }.count
        let prefix: String? = versions.isEmpty ? nil : (prefixed * 2 >= versions.count ? "v" : "")
        let known = tags.compactMap(\.annotated)
        let annotated = known.isEmpty || known.filter { $0 }.count * 2 >= known.count
        // A name with `name-<n>` beside it is the name that moves; the numbered ones are its builds.
        let builds = names.compactMap { build(of: $0) }
        let bases = Set(builds.map(\.base))
        var floating = names.filter { floatingNames.contains($0.lowercased()) || bases.contains($0) }
        floating.sort()
        let numbered = !builds.isEmpty
        let highest = versions.max { lexicographic($0.numbers, $1.numbers) }
        var next: [String] = []
        if let highest, highest.numbers.count >= 3 {
            let p = prefix ?? ""
            let n = highest.numbers
            next = ["\(p)\(n[0]).\(n[1]).\(n[2] + 1)", "\(p)\(n[0]).\(n[1] + 1).0", "\(p)\(n[0] + 1).0.0"]
        }
        if numbered, let base = floating.first(where: { bases.contains($0) }) {
            let last = builds.filter { $0.base == base }.map(\.number).max() ?? 1
            next.insert("\(base)-\(last + 1)", at: 0)
        }
        var said: [String] = []
        if names.isEmpty {
            said.append("no tags yet")
        } else {
            if let prefix, let highest { said.append("versions are tagged \(prefix.isEmpty ? "bare" : "with a v") (the highest is \(highest.name))") }
            said.append(annotated ? "tags are annotated" : "tags are lightweight")
            if !floating.isEmpty { said.append("\(floating.joined(separator: ", ")) \(floating.count == 1 ? "moves" : "move") with each release") }
            if numbered { said.append("a build gets a number after the version (\(builds.map { "\($0.base)-\($0.number)" }.suffix(1).joined()))") }
        }
        return TagConvention(prefix: prefix, annotated: annotated, floating: floating, numbered: numbered, latest: highest?.name, next: next,
                             said: said.joined(separator: "; "))
    }

    /// `[1, 2, 3]` of `v1.2.3` or `1.2.3`; nil for anything else (a build tag is not a version of its own).
    static func version(of name: String) -> [Int]? {
        let bare = name.hasPrefix("v") ? String(name.dropFirst()) : name
        let parts = bare.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts.count <= 4 else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard let number = Int(part), number >= 0 else { return nil }
            numbers.append(number)
        }
        return numbers
    }

    /// `(v0.4.0, 2)` of `v0.4.0-2`; nil for a name with no number after a dash.
    static func build(of name: String) -> (base: String, number: Int)? {
        guard let dash = name.lastIndex(of: "-"), let number = Int(name[name.index(after: dash)...]), number >= 0 else { return nil }
        let base = String(name[..<dash])
        return base.isEmpty ? nil : (base, number)
    }

    static func lexicographic(_ a: [Int], _ b: [Int]) -> Bool {
        for index in 0..<max(a.count, b.count) {
            let left = index < a.count ? a[index] : 0, right = index < b.count ? b[index] : 0
            if left != right { return left < right }
        }
        return false
    }
}
