import XCTest
@testable import GitCore

/// The one door every process goes through: the tool found on the PATH it was given, told not to ask, ended when it
/// does not answer; and the recorded answers that stand in for it.
final class ProcessTests: XCTestCase {
    let system = ["PATH": "/usr/bin:/bin"]

    func testAToolIsFoundOnThePathItWasGiven() throws {
        XCTAssertEqual(ToolFinder.find("env", path: "/nowhere:/usr/bin:/bin"), "/usr/bin/env")
        XCTAssertNil(ToolFinder.find("env", path: "/nowhere"))
        XCTAssertNil(ToolFinder.find("env", path: nil), "no path is built in")
        XCTAssertNil(ToolFinder.find("/usr/bin/env", path: "/usr/bin"), "a tool is a name, never a path of its own")
        // The first folder that has it wins, as in a shell: a stand-in ahead on the PATH is the one run.
        let first = try scratch("bin")
        defer { try? FileManager.default.removeItem(at: first) }
        let stand = first.appendingPathComponent("gh")
        try "#!/bin/sh\necho stand-in\n".write(to: stand, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stand.path)
        XCTAssertEqual(ToolFinder.find("gh", path: first.path + ":/usr/bin"), stand.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: stand.path)
        XCTAssertNil(ToolFinder.find("gh", path: first.path), "a file that cannot be run is not a tool")
    }

    func testAToolRunsWhereItIsToldAndItsOutputIsGathered() async throws {
        let folder = try scratch("pwd")
        defer { try? FileManager.default.removeItem(at: folder) }
        let result = await ProcessRunner(environment: system).run(Command("pwd", [], in: folder.path, seconds: 10))
        XCTAssertTrue(result.ok)
        XCTAssertEqual(URL(fileURLWithPath: result.text).resolvingSymlinksInPath().path, folder.path)
        let failed = await ProcessRunner(environment: system).run(Command("ls", ["/no/such/folder"], seconds: 10))
        XCTAssertFalse(failed.ok)
        XCTAssertEqual(failed.ending, .exited)
        XCTAssertTrue(failed.said.contains("No such file"))
    }

    func testAToolThatIsNotOnThePathIsMissing() async {
        let result = await ProcessRunner(environment: system).run(Command("no-such-tool-anywhere", []))
        XCTAssertEqual(result.ending, .missing)
        XCTAssertFalse(result.ok)
        let none = await ProcessRunner(environment: [:]).run(Command("env", []))
        XCTAssertEqual(none.ending, .missing, "with no PATH nothing is found: none is assumed")
    }

    func testAToolThatDoesNotAnswerIsEnded() async {
        let began = Date()
        let result = await ProcessRunner(environment: system).run(Command("sleep", ["30"], seconds: 0.3))
        XCTAssertEqual(result.ending, .timedOut)
        XCTAssertFalse(result.ok)
        XCTAssertLessThan(Date().timeIntervalSince(began), 10)
    }

    func testEveryChildIsToldNotToAskAndItsEnvironmentIsPassedAsItCame() async {
        let result = await ProcessRunner(environment: ["PATH": "/usr/bin:/bin", "TIDE_SETTING": "kept"]).run(Command("env", [], seconds: 10))
        let lines = Set(result.out.split(separator: "\n").map(String.init))
        for expected in ["GH_PROMPT_DISABLED=1", "GH_NO_UPDATE_NOTIFIER=1", "NO_PROMPT=1", "GIT_TERMINAL_PROMPT=0", "GIT_PAGER=cat", "NO_COLOR=1", "TIDE_SETTING=kept"] {
            XCTAssertTrue(lines.contains(expected), expected)
        }
        XCTAssertFalse(result.out.contains("TOKEN"), "nothing is added that carries a login")
    }

    func testAChildThatWouldReadFromAPersonGetsNothing() async {
        let result = await ProcessRunner(environment: system).run(Command("cat", [], seconds: 10))
        XCTAssertEqual(result.ending, .exited, "standard input is closed, so it never waits")
        XCTAssertEqual(result.out, "")
    }

    func testAGivenInputIsTheChildsStandardInputAndNeverItsLine() async {
        let given = Command("cat", [], seconds: 10, input: CommandInput("made-up-value"))
        let result = await ProcessRunner(environment: system).run(given)
        XCTAssertEqual(result.out, "made-up-value\n", "read on standard input, then closed")
        XCTAssertEqual(given.line, "cat")
        XCTAssertFalse("\(given)".contains("made-up-value"))
        XCTAssertFalse(String(reflecting: given).contains("made-up-value"))
        XCTAssertEqual("\(CommandInput("made-up-value"))", "standard input, withheld")
        let early = await ProcessRunner(environment: system).run(Command("true", [], seconds: 10, input: CommandInput(String(repeating: "x", count: 200_000))))
        XCTAssertTrue(early.ok, "a child that reads none of it ends this process no harm")
    }

    func testADetachedStartOutlivesItsCallWritesItsLogAndHoldsNothingOfOurs() async throws {
        let folder = try scratch("detached")
        defer { try? FileManager.default.removeItem(at: folder) }
        let tool = folder.appendingPathComponent("signin-stand")
        try "#!/bin/sh\necho \"one-time code: AB12-CD34\"\nls /dev/fd\necho \"in $(pwd)\"\nexec sleep 30\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let log = folder.appendingPathComponent("stand.log").path
        // A descriptor of ours that is not closed on exec, as a runner's pipe to its host might be: never handed down.
        let ours = open("/dev/null", O_RDONLY)
        defer { close(ours) }
        let runner = ProcessRunner(environment: ["PATH": folder.path + ":/usr/bin:/bin"])
        guard case .running(let pid) = await runner.start(Command("signin-stand", [], in: folder.path), log: log) else { return XCTFail("did not start") }
        var text = ""
        for _ in 0..<100 where !text.contains("in /") {
            try await Task.sleep(nanoseconds: 50_000_000)
            text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
        }
        XCTAssertTrue(text.contains("one-time code: AB12-CD34"), "what it prints goes to its log")
        XCTAssertTrue(text.contains("in /") && text.contains(folder.lastPathComponent + "\n"), "it runs where it was told")
        // `ls /dev/fd` in a shell given nothing but its three lists five: those three and two `ls` opens itself.
        let descriptors = text.split(separator: "\n").filter { Int($0) != nil }
        XCTAssertLessThanOrEqual(descriptors.count, 5, "only standard input and its log are handed down: \(descriptors)")
        XCTAssertTrue(runner.alive(pid), "it runs on after the start has answered")
        runner.stop(pid)
        for _ in 0..<100 where runner.alive(pid) { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertFalse(runner.alive(pid), "stopped, and waited for so it leaves no zombie")
        let missing = await runner.start(Command("no-such-tool-anywhere", []), log: log)
        XCTAssertEqual(missing, .missing)
    }

    func testRecordedAnswersComeInOrderAndTheLongestKeyWins() async {
        let runner = RecordedRunner()
            .on("gh repo view", out: "any")
            .on("gh repo view tidewater/tidegauge", out: "first").on("gh repo view tidewater/tidegauge", out: "second")
            .on("git status", in: "/work/a", out: "here")
            .on("git status", out: "anywhere")
        var result = await runner.run(Command("gh", ["repo", "view", "tidewater/tidegauge", "--json", "name"]))
        XCTAssertEqual(result.out, "first")
        result = await runner.run(Command("gh", ["repo", "view", "tidewater/tidegauge"]))
        XCTAssertEqual(result.out, "second")
        result = await runner.run(Command("gh", ["repo", "view", "tidewater/tidegauge"]))
        XCTAssertEqual(result.out, "second", "the last answer repeats")
        result = await runner.run(Command("gh", ["repo", "view", "tidewater/tidegauges"]))
        XCTAssertEqual(result.out, "any", "a key matches whole words")
        result = await runner.run(Command("git", ["status"], in: "/work/a"))
        XCTAssertEqual(result.out, "here")
        result = await runner.run(Command("git", ["status"], in: "/work/b"))
        XCTAssertEqual(result.out, "anywhere")
        result = await runner.run(Command("glab", ["auth", "status"]))
        XCTAssertEqual(result.status, 127, "nothing recorded is nothing answered")
        XCTAssertTrue(result.err.contains("no recording for: glab auth status"))
        XCTAssertEqual(runner.lines.count, 7)
        XCTAssertTrue(runner.ran("glab auth"))
    }

    func testRecordingsAreReadFromTheFileTheEnvironmentNames() async throws {
        let folder = try scratch("recorded")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recorded.json")
        try #"[{"command":"gh api user --jq .login","out":"mara\n"},{"command":"gh api user/orgs","status":1,"err":"HTTP 502"},{"command":"glab","ending":"missing"}]"#
            .write(to: file, atomically: true, encoding: .utf8)
        XCTAssertNil(RecordedRunner.fromEnvironment([:]))
        XCTAssertNil(RecordedRunner.fromEnvironment([RecordedRunner.variable: folder.appendingPathComponent("none.json").path]))
        let runner = try XCTUnwrap(RecordedRunner.fromEnvironment([RecordedRunner.variable: file.path]))
        var result = await runner.run(Command("gh", ["api", "user", "--jq", ".login"]))
        XCTAssertEqual(result.text, "mara")
        result = await runner.run(Command("gh", ["api", "user/orgs", "--paginate"]))
        XCTAssertEqual(result.status, 1)
        result = await runner.run(Command("glab", ["api", "user"]))
        XCTAssertEqual(result.ending, .missing)
    }

    func testWhatACommandSaidIsReadErrorsFirst() {
        let result = CommandResult(status: 1, out: "one\ntwo\n", err: "first\n")
        XCTAssertTrue(result.said.hasPrefix("first"))
        XCTAssertEqual(result.tail(3), "first / one / two")
        XCTAssertEqual(result.tail(2), "one / two")
        XCTAssertEqual(result.text, "one\ntwo")
        XCTAssertFalse(CommandResult(status: 0, ending: .timedOut).ok)
        XCTAssertEqual(Command("git", ["push", "origin", "main"]).line, "git push origin main")
    }
}
