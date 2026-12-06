import Foundation

/// What a CLI's sign-in says, read for the few things the agent needs: the page to open, the one-time code to enter
/// there, and who it signed in as. Nothing else of what it prints is kept or repeated.
public enum SigninLog {
    /// The one-time code a sign-in prints ("First copy your one-time code: WDJB-MJHT"); nil before it has.
    public static func code(in text: String) -> String? {
        first(#"(?i)one-time code:?\s*([A-Za-z0-9]+(?:-[A-Za-z0-9]+)*)"#, in: text)
    }

    /// The page a sign-in asks the person to open: the address on the line that says to open it, else the first
    /// address it printed; nil before it has.
    public static func url(in text: String) -> String? {
        let lines = text.split(separator: "\n").map(String.init)
        let said = lines.first { line in ["url", "browser", "device"].contains { line.lowercased().contains($0) } && address(in: line) != nil }
        return (said ?? lines.first { address(in: $0) != nil }).flatMap(address)
    }

    /// Who a CLI's status or sign-in says it is signed in as ("Logged in to github.com account mara", "Logged in to
    /// gitlab.com as mara", "Logged in as mara").
    public static func user(in text: String) -> String? {
        first(#"Logged in (?:to \S+ )?(?:account|as) ([A-Za-z0-9][A-Za-z0-9._-]*)"#, in: text)
    }

    static func address(in line: String) -> String? {
        guard let found = first(#"(https?://[^\s"'<>]+)"#, in: line) else { return nil }
        return String(found.reversed().drop { ".,;:)]".contains($0) }.reversed())
    }

    static func first(_ pattern: String, in text: String) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
