import Foundation

/// Variables one command alone is given, laid over the environment every child gets: the isolated config a store's git
/// reads under (`GIT_CONFIG_GLOBAL=/dev/null`), and for `history`'s reads with a token the host holds, `GH_TOKEN` in the
/// one `gh` or `git` child that reads with it.
///
/// PIN: SAID NOWHERE, AS `CommandInput` IS. A command's `line` never holds it, and printing, dumping or tracing it says
/// only that it is withheld; `names` alone says what it holds, so a test reads which variables a command was given and
/// never a value.
public struct CommandEnvironment: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let values: [String: String]

    public init(_ values: [String: String]) { self.values = values }

    /// The variables it holds, by name, sorted.
    public var names: [String] { values.keys.sorted() }

    /// The same names with no value: what a recording keeps of it.
    public var withheld: CommandEnvironment { CommandEnvironment(Dictionary(uniqueKeysWithValues: values.keys.map { ($0, "") })) }

    /// `environment` with these laid over it, last.
    public func over(_ environment: [String: String]) -> [String: String] {
        var laid = environment
        for (key, value) in values { laid[key] = value }
        return laid
    }

    public var description: String { "environment, withheld" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
