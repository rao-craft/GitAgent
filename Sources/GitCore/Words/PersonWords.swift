import Foundation

/// The person's own words, read for the permission only they can give. A model writes a call's input; it never writes
/// what the person asked (the host hands that over), so a destructive action is held to the ask, not to the call.
///
/// PIN: ONE RULE EACH, ON THE ASK. Changing who can see a repository needs the word for the new visibility; a rename
/// needs "rename"; a delete needs "delete" or "remove" and a part of the repository's name; a forced push needs
/// "force". With no ask (a script, a test) there is no word, and each is refused.
public struct PersonWords: Sendable, Equatable {
    public let ask: String?

    public init(_ ask: String?) { self.ask = ask }

    private var lowered: String { (ask ?? "").lowercased() }

    /// The ask's words, split where a word ends. A dash, a dot or an underscore inside a word stays (a repository is
    /// named `harbor-notes`); at a word's end it is the sentence's, and is dropped.
    var words: [String] {
        lowered.split { !($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == ".") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-_.")) }
            .filter { !$0.isEmpty }
    }

    /// Whether a word of the ask begins with one of `stems` ("delet" hears delete, deleted, deleting).
    public func says(_ stems: [String]) -> Bool {
        words.contains { word in stems.contains { word.hasPrefix($0) } }
    }

    public var saysForce: Bool { says(["force", "forcing"]) }
    public var saysRename: Bool { says(["renam"]) }
    public var saysDelete: Bool { says(["delet", "remov"]) }

    /// Whether the ask says the visibility a repository is to be given.
    public func says(_ visibility: GitVisibility) -> Bool { words.contains(visibility.rawValue) }

    /// The parts of a repository's name a person might say: the pieces between its dashes, dots and underscores,
    /// three letters or longer.
    static func parts(of name: String) -> [String] {
        name.lowercased().split { $0 == "-" || $0 == "_" || $0 == "." }.map(String.init).filter { $0.count >= 3 }
    }

    /// Whether the ask names the repository: its whole name, or a part of it that no other of the owner's
    /// repositories shares, so the words can mean no other.
    public func names(_ name: String, among others: [String]) -> Bool {
        let whole = name.lowercased()
        if words.contains(whole) || lowered.contains("/" + whole) { return true }
        let taken = Set(others.filter { $0.lowercased() != whole }.flatMap(Self.parts(of:)))
        return Self.parts(of: name).contains { part in words.contains(part) && !taken.contains(part) }
    }
}
