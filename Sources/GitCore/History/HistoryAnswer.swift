import Foundation

/// One HTTP response as `gh api --include` or `curl --include` printed it: the status, the headers (by lowercase name)
/// and the body.
struct HistoryAnswer: Sendable, Equatable {
    var status: Int
    var headers: [String: String]
    var body: String

    var ok: Bool { (200..<300).contains(status) }

    /// The body as JSON; nil when it is not.
    var json: Any? { try? JSONSerialization.jsonObject(with: Data(body.utf8), options: [.fragmentsAllowed]) }

    /// GitHub's own words for a refusal: the body's `message`, else its first line.
    var message: String {
        if let object = json as? [String: Any], let message = object["message"] as? String, !message.isEmpty { return message }
        if let object = json as? [String: Any], let errors = object["errors"] as? [[String: Any]],
           let first = errors.first?["message"] as? String { return first }
        let line = body.split(separator: "\n").first.map(String.init) ?? ""
        return line.isEmpty ? "no words" : String(line.prefix(200))
    }

    /// What one response printed with `--include`: every head it printed (a `100 Continue`, a proxy's `Connection
    /// established`) read past, the last one's status and headers kept. Nil when it printed no head. Read as bytes:
    /// a head's lines end in CR LF, which a Swift string holds as one character.
    static func read(_ printed: String) -> HistoryAnswer? {
        let bytes = Array(printed.utf8)
        var at = 0
        var found: HistoryAnswer?
        let http = Array("HTTP/".utf8)
        while bytes.count - at >= http.count, Array(bytes[at..<at + http.count]) == http {
            var lines: [String] = []
            var ended = false
            var cursor = at
            while cursor < bytes.count {
                let end = bytes[cursor...].firstIndex(of: 0x0A) ?? bytes.count
                var line = bytes[cursor..<end]
                if line.last == 0x0D { line = line.dropLast() }
                cursor = min(end + 1, bytes.count)
                if line.isEmpty { ended = true; break }
                lines.append(String(decoding: line, as: UTF8.self))
            }
            guard let statusLine = lines.first else { break }
            let words = statusLine.split(separator: " ")
            guard words.count >= 2, let status = Int(words[1]) else { break }
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            at = ended ? cursor : bytes.count
            found = HistoryAnswer(status: status, headers: headers, body: String(decoding: bytes[at...], as: UTF8.self))
        }
        return found
    }
}
