import Foundation

/// Where one `history` read writes GitHub's records: `<into>/<owner>/<name>/pull/<N>/records/`, replaced whole by each
/// read. A read writes into `.reading-<8 hex>` beside it; once every record is written, the old `records` is renamed
/// away, the new one renamed into place, and the old one removed. A read refused part way removes its `.reading-…`
/// and leaves the previous records as they were, so a reader always sees one read's records, whole.
///
/// PIN: CANONICAL BYTES. Each file is JSON with sorted keys and slashes not escaped, so the same GitHub answers give
/// the same bytes.
struct HistoryRecords {
    /// `<into>/<owner>/<name>/pull/<N>`.
    let folder: URL
    /// The folder this read writes into until it is moved into place.
    let reading: URL

    var final: URL { folder.appendingPathComponent("records", isDirectory: true) }

    /// Makes this read's folder; a folder that cannot be made is the machine's to fix.
    static func begin(into: String, owner: String, name: String, number: Int) throws -> HistoryRecords {
        let folder = URL(fileURLWithPath: into, isDirectory: true).appendingPathComponent(owner, isDirectory: true)
            .appendingPathComponent(name, isDirectory: true).appendingPathComponent("pull", isDirectory: true)
            .appendingPathComponent(String(number), isDirectory: true)
        let reading = folder.appendingPathComponent(".reading-" + hex(), isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: reading, withIntermediateDirectories: true)
        } catch {
            throw GitError.device("The folder for \(owner)/\(name)#\(number)'s records, \(reading.path), could not be made: \(error.localizedDescription).")
        }
        return HistoryRecords(folder: folder, reading: reading)
    }

    /// Writes one record and answers the path it will have once in place.
    @discardableResult
    func write(_ name: HistoryRecordName, _ value: Any) throws -> String {
        let data = try Self.canonical(value)
        do {
            try data.write(to: reading.appendingPathComponent(name.file), options: .atomic)
        } catch {
            throw GitError.device("\(name.file) could not be written into \(reading.path): \(error.localizedDescription).")
        }
        return final.appendingPathComponent(name.file).path
    }

    /// Moves this read's records into place, the previous read's removed.
    func commit() throws {
        let manager = FileManager.default
        let old = folder.appendingPathComponent(".old-" + Self.hex(), isDirectory: true)
        do {
            if manager.fileExists(atPath: final.path) { try manager.moveItem(at: final, to: old) }
            try manager.moveItem(at: reading, to: final)
        } catch {
            throw GitError.device("The records could not be moved into place at \(final.path): \(error.localizedDescription).")
        }
        try? manager.removeItem(at: old)
    }

    /// Removes this read's folder, leaving the previous read's records.
    func discard() { try? FileManager.default.removeItem(at: reading) }

    /// `value` as canonical JSON.
    static func canonical(_ value: Any) throws -> Data {
        do {
            return try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed])
        } catch {
            throw GitError.reach("A record GitHub answered could not be written as JSON: \(error.localizedDescription).")
        }
    }

    static func hex() -> String { String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(8)) }
}
