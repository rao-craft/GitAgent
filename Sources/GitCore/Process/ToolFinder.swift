import Foundation

/// Finds a tool by name on a PATH, as a shell would. The agent runs the CLI the person installed, wherever it is:
/// no path is built in.
public enum ToolFinder {
    public static func find(_ tool: String, path: String?) -> String? {
        guard let path, !tool.contains("/") else { return nil }
        for folder in path.split(separator: ":") where !folder.isEmpty {
            let candidate = URL(fileURLWithPath: String(folder), isDirectory: true).appendingPathComponent(tool).path
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate, isDirectory: &isDirectory), !isDirectory.boolValue,
               FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }
}
