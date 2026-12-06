import Foundation
import XCTest
@testable import GitCore

/// GitHub's side of a made-up repository, `harbor/tidebook`, holding pull request #7, built with real git in a temp
/// folder so `history`'s fetches and merge kinds run against real objects. Every commit is made by `dev-one` (or
/// `dev-two`) with no email, at dates stepping one minute from 2026-03-01T10:00:00Z, so every sha is the same on every
/// Mac. The origin serves any commit it holds by its sha (`uploadpack.allowAnySHA1InWant`), as GitHub does a commit a
/// force push replaced.
///
/// The story:
/// - main: m1 "Start tidebook", then m2 "Name the stations";
/// - iteration 1, off m1: a1 "Map the tide file", a2 "Parse each entry"; `refs/pull/7/head` was a2;
/// - iteration 2, force-pushed onto m2: b1 "Read the tide file in batches", b2 "Parse each entry";
///   `refs/heads/batch-reads` and `refs/pull/7/head` are b2, and a1 and a2 are reachable from no ref;
/// - how #7 could have landed, each kept under `refs/fixture/`: s1, a squash of b1 and b2 onto m2; mc, a merge commit
///   of b2 into m2; r1 and r2, b1 and b2 replayed onto m2; u1, a commit on m2 that is none of these.
/// - no `refs/pull/7/merge`.
///
/// Each test copies the origin (`copy`) and moves its refs as its story needs.
final class HistoryOrigin: @unchecked Sendable {
    let root: URL
    let origin: URL
    let shas: [String: String]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var built: HistoryOrigin?

    /// The origin, built once for the suite.
    static func shared() throws -> HistoryOrigin {
        lock.lock()
        defer { lock.unlock() }
        if let built { return built }
        let made = try make()
        built = made
        return made
    }

    private init(root: URL, shas: [String: String]) {
        self.root = root
        origin = root.appendingPathComponent("origin.git", isDirectory: true)
        self.shas = shas
    }

    subscript(_ name: String) -> String { shas[name] ?? "" }

    /// A copy of the origin for one test, under `folder`.
    func copy(into folder: URL) throws -> URL {
        let copy = folder.appendingPathComponent("origin.git", isDirectory: true)
        try FileManager.default.copyItem(at: origin, to: copy)
        return copy
    }

    /// The environment a runner's git reads `https://github.com/harbor/tidebook.git` as `origin` under: one rewrite,
    /// given as git's command-line config, which `history`'s isolated config leaves in place.
    static func environment(origin: URL) -> [String: String] {
        ["PATH": "\(gitFolder):/usr/bin:/bin", "HOME": origin.deletingLastPathComponent().path,
         "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "url.file://\(origin.path).insteadOf",
         "GIT_CONFIG_VALUE_0": "https://github.com/harbor/tidebook.git"]
    }

    /// Runs git on `origin` (a test's copy), and answers what it printed, trimmed.
    @discardableResult
    static func git(_ arguments: [String], in directory: URL) throws -> String {
        try run(arguments, in: directory, environment: [:])
    }

    /// git itself, not `/usr/bin`'s shim, which looks it up again on every run: the fixture runs hundreds.
    static let gitPath: String = {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["-f", "git"]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "/usr/bin/git" }
        let found = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        process.waitUntilExit()
        return process.terminationStatus == 0 && FileManager.default.isExecutableFile(atPath: found) ? found : "/usr/bin/git"
    }()

    static var gitFolder: String { URL(fileURLWithPath: gitPath).deletingLastPathComponent().path }

    // MARK: Building

    private static func make() throws -> HistoryOrigin {
        let root = try scratch("git-history-origin")
        let origin = root.appendingPathComponent("origin.git", isDirectory: true)
        let work = root.appendingPathComponent("work", isDirectory: true)
        var clock = 0
        var shas: [String: String] = [:]

        func git(_ arguments: [String], in directory: URL = work, as person: String = "dev-one") throws -> String {
            clock += 1
            let date = String(format: "2026-03-01T%02d:%02d:00Z", 10 + clock / 60, clock % 60)
            return try run(arguments, in: directory, environment: [
                "GIT_AUTHOR_NAME": person, "GIT_AUTHOR_EMAIL": "", "GIT_COMMITTER_NAME": person, "GIT_COMMITTER_EMAIL": "",
                "GIT_AUTHOR_DATE": date, "GIT_COMMITTER_DATE": date,
            ])
        }
        func write(_ path: String, _ lines: [String]) throws {
            let url = work.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        }
        func commit(_ name: String, _ message: String, as person: String = "dev-one") throws {
            try git(["add", "-A"])
            try git(["commit", "-q", "-m", message], as: person)
            shas[name] = try git(["rev-parse", "HEAD"])
        }
        let reader = (1...12).map { "let reading\($0) = tide(\($0))" }

        try run(["init", "-q", "--bare", origin.path], in: root, environment: [:])
        try run(["config", "uploadpack.allowAnySHA1InWant", "true"], in: origin, environment: [:])
        try run(["init", "-q", "-b", "main", work.path], in: root, environment: [:])

        // main.
        try write("src/reader.swift", reader)
        try write("README.md", ["# tidebook", "", "Reads tide tables."])
        try commit("m1", "Start tidebook")

        // Iteration 1, off m1.
        try git(["checkout", "-q", "-b", "batch-reads"])
        var mapped = reader
        mapped.replaceSubrange(2...4, with: ["let file = mmap(path)", "let rows = file.rows", "let count = rows.count"])
        try write("src/reader.swift", mapped)
        try commit("a1", "Map the tide file")
        let entries = ["struct Entry {", "    var station: String", "    var level: Double", "}"]
        try write("src/entries.swift", entries)
        try commit("a2", "Parse each entry")
        try git(["push", "-q", origin.path, "main", "batch-reads", "batch-reads:refs/pull/7/head"])

        // m2 lands on main.
        try git(["checkout", "-q", "main"])
        try write("src/stations.swift", ["let stations = [\"north\", \"south\"]"])
        try commit("m2", "Name the stations")

        // Iteration 2, force-pushed onto m2.
        try git(["checkout", "-q", "-B", "batch-reads", "main"])
        var batched = reader
        batched.replaceSubrange(2...4, with: ["let batch = Batch(size: 64)", "let chunks = batch.read(path)", "let total = chunks.total"])
        try write("src/reader.swift", batched)
        try commit("b1", "Read the tide file in batches")
        try write("src/entries.swift", entries)
        try commit("b2", "Parse each entry")
        try git(["push", "-q", "--force", origin.path, "main", "batch-reads", "+batch-reads:refs/pull/7/head"])

        // How it could have landed.
        try git(["checkout", "-q", "--detach", shas["m2"]!])
        try git(["merge", "-q", "--squash", "batch-reads"])
        try commit("s1", "Read tides in batches (#7)", as: "dev-two")
        try git(["checkout", "-q", "--detach", shas["m2"]!])
        try git(["merge", "-q", "--no-ff", "-m", "Merge pull request #7 from harbor/batch-reads", "batch-reads"], as: "dev-two")
        shas["mc"] = try git(["rev-parse", "HEAD"])
        try git(["checkout", "-q", "--detach", shas["m2"]!])
        try git(["cherry-pick", shas["b1"]!], as: "dev-two")
        shas["r1"] = try git(["rev-parse", "HEAD"])
        try git(["cherry-pick", shas["b2"]!], as: "dev-two")
        shas["r2"] = try git(["rev-parse", "HEAD"])
        try git(["checkout", "-q", "--detach", shas["m2"]!])
        try write("README.md", ["# tidebook", "", "Reads tide tables, in batches."])
        try commit("u1", "Say batches in the README", as: "dev-two")
        let fixtures = ["s1", "mc", "r2", "u1"].map { "\(shas[$0]!):refs/fixture/\($0)" }
        try git(["push", "-q", origin.path] + fixtures)
        return HistoryOrigin(root: root, shas: shas)
    }

    /// One git command, isolated from the person's config, to its end.
    private static func run(_ arguments: [String], in directory: URL, environment: [String: String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: gitPath)
        process.arguments = ["-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"] + arguments
        process.currentDirectoryURL = directory
        var env = ["PATH": "\(gitFolder):/usr/bin:/bin", "HOME": directory.path, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
                   "GIT_TERMINAL_PROMPT": "0"]
        for (key, value) in environment { env[key] = value }
        process.environment = env
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let printed = out.fileHandleForReading.readDataToEndOfFile()
        let said = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw GitError.device("fixture git \(arguments.joined(separator: " ")) failed: \(String(decoding: said, as: UTF8.self))")
        }
        return String(decoding: printed, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
