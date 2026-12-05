import Foundation

/// A repository's own way of releasing, when it has one: a release script, a `release` target or script, a GoReleaser
/// file. A repository that has one is released through it, never tagged by hand around it.
public enum ReleaseScript {
    /// The script or the command that releases, relative to the folder; nil when the folder has none.
    public static func find(in folder: String) -> String? {
        let root = URL(fileURLWithPath: folder, isDirectory: true)
        let files = FileManager.default
        for directory in ["", "scripts", "Scripts", "script", "bin", "tools"] {
            for name in ["release.sh", "release", "release.py", "release.swift", "release.rb", "release.js"] {
                let relative = directory.isEmpty ? name : directory + "/" + name
                var isDirectory: ObjCBool = false
                if files.fileExists(atPath: root.appendingPathComponent(relative).path, isDirectory: &isDirectory), !isDirectory.boolValue {
                    // A file system that ignores case finds `scripts/` for `Scripts/`: the name on disk is the one said.
                    return actual(relative, under: root)
                }
            }
        }
        for name in [".goreleaser.yml", ".goreleaser.yaml"] where files.fileExists(atPath: root.appendingPathComponent(name).path) {
            return "goreleaser (\(name))"
        }
        if let make = try? String(contentsOf: root.appendingPathComponent("Makefile"), encoding: .utf8),
           make.split(separator: "\n").contains(where: { $0.hasPrefix("release:") }) {
            return "make release"
        }
        if let data = try? Data(contentsOf: root.appendingPathComponent("package.json")),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let scripts = object["scripts"] as? [String: Any], scripts["release"] != nil {
            return "npm run release"
        }
        return nil
    }

    /// A relative path spelled as the disk spells it.
    static func actual(_ relative: String, under root: URL) -> String {
        var current = root
        var spelled: [String] = []
        for part in relative.split(separator: "/").map(String.init) {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: current.path)) ?? []
            let name = names.first { $0 == part } ?? names.first { $0.lowercased() == part.lowercased() } ?? part
            spelled.append(name)
            current = current.appendingPathComponent(name)
        }
        return spelled.joined(separator: "/")
    }
}
