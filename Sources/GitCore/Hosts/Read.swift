import Foundation

/// A JSON answer read without a type for every shape a CLI prints: `read["owner"]["login"].string`. A key that is
/// not there reads as nothing, so a field a host stops sending is a nil, never a crash.
struct Read {
    let raw: Any?

    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }

    /// The JSON a CLI printed; nothing when it is not JSON.
    init(text: String) {
        self.init(try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed]))
    }

    subscript(key: String) -> Read { Read((raw as? [String: Any])?[key]) }

    var exists: Bool { raw != nil }
    var isList: Bool { raw is [Any] }
    var list: [Read] { (raw as? [Any])?.map(Read.init) ?? [] }
    var string: String? { raw as? String }
    var bool: Bool? { (raw as? NSNumber).flatMap { CFGetTypeID($0) == CFBooleanGetTypeID() ? $0.boolValue : nil } }
    var int: Int? {
        if let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { return number.intValue }
        return (raw as? String).flatMap(Int.init)
    }
    /// A string that is there and not empty.
    var words: String? { string.flatMap { $0.isEmpty ? nil : $0 } }
}
