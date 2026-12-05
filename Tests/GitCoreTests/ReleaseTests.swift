import XCTest
@testable import GitCore

/// `release`: a release for a tag with its files, each read back by name and size; never by hand in a repository
/// that has a release script of its own.
final class ReleaseTests: XCTestCase {
    var project: URL!
    var folder: String { project.path }
    var artifact: String { project.appendingPathComponent("dist/tidegauge-0.3.0.tar.gz").path }
    let bytes = 2_048

    override func setUpWithError() throws {
        project = try scratch("tidegauge")
        try FileManager.default.createDirectory(at: project.appendingPathComponent("dist"), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: URL(fileURLWithPath: artifact))
        try "- Lists the moorings.\n".write(to: project.appendingPathComponent("NOTES.md"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: project) }

    func recorded() -> RecordedRunner {
        RecordedRunner().folder(folder).tags([("v0.2.0", Sha.b, true)], in: folder)
    }

    let view = "gh release view v0.3.0 -R tidewater/tidegauge --json"

    func testAReleaseCarriesItsFileAndBothAreReadBack() async throws {
        let runner = recorded().remoteTag("v0.3.0", Sha.a, in: folder)
            .on(view, status: 1, err: "release not found\n")
            .on(view, out: Said.release("v0.3.0", name: "Moorings", assets: [("tidegauge-0.3.0.tar.gz", bytes)]))
            .on("gh release create v0.3.0", out: "https://github.com/tidewater/tidegauge/releases/tag/v0.3.0\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .release, tag: "v0.3.0", title: "Moorings", body: "- Lists the moorings.",
                                                             files: ["dist/tidegauge-0.3.0.tar.gz"]))
        XCTAssertEqual(runner.calls.first { $0.arguments.prefix(2) == ["release", "create"] }?.arguments,
                       ["release", "create", "v0.3.0", artifact, "-R", "tidewater/tidegauge", "--title", "Moorings", "--verify-tag", "--notes", "- Lists the moorings."],
                       "the release is made from the tag that is there, never from one `gh` would make")
        XCTAssertFalse(runner.ran("git tag"), "the tag was already on the remote")
        XCTAssertEqual(outcome.did.map(\.kind), ["release", "asset"])
        XCTAssertEqual(outcome.did.map(\.state), [.created, .created])
        XCTAssertTrue(outcome.did[1].checked.contains("\(bytes) bytes, the file's size"))
        XCTAssertEqual(outcome.expected, [Wanted(kind: "release", name: "v0.3.0"), Wanted(kind: "asset", name: "tidegauge-0.3.0.tar.gz")])
        XCTAssertEqual(outcome.release?.assets?.first?.size, bytes)
        XCTAssertTrue(outcome.notes[0].contains("Released v0.3.0 on tidewater/tidegauge with tidegauge-0.3.0.tar.gz"))
        XCTAssertTrue(outcome.problems.isEmpty)
    }

    func testATagThatIsNotOutIsMadeAndPushedBeforeTheRelease() async throws {
        let runner = recorded().remoteTag("v0.3.0", nil, in: folder).remoteTag("v0.3.0", Sha.a, in: folder)
            .on("git tag").on("git push")
            .on(view, status: 1, err: "release not found\n").on(view, out: Said.release("v0.3.0"))
            .on("gh release create v0.3.0")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .release, tag: "v0.3.0"))
        XCTAssertLessThan(index(of: "git tag -a v0.3.0", in: runner), index(of: "git push origin refs/tags/v0.3.0", in: runner))
        XCTAssertLessThan(index(of: "git push origin refs/tags/v0.3.0", in: runner), index(of: "gh release create", in: runner))
        XCTAssertEqual(outcome.did.map(\.kind), ["tag", "release"])
    }

    func testAReleaseThatIsThereIsUpdated() async throws {
        let runner = recorded().remoteTag("v0.3.0", Sha.a, in: folder)
            .on(view, out: Said.release("v0.3.0", assets: [("tidegauge-0.3.0.tar.gz", 12)]))
            .on(view, out: Said.release("v0.3.0", name: "Moorings", assets: [("tidegauge-0.3.0.tar.gz", bytes)]))
            .on("gh release edit v0.3.0").on("gh release upload v0.3.0")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .release, tag: "v0.3.0", title: "Moorings", files: ["dist/tidegauge-0.3.0.tar.gz"]))
        XCTAssertTrue(runner.lines.contains("gh release edit v0.3.0 -R tidewater/tidegauge --title Moorings"))
        XCTAssertTrue(runner.lines.contains("gh release upload v0.3.0 \(artifact) -R tidewater/tidegauge --clobber"))
        XCTAssertFalse(runner.ran("gh release create"))
        XCTAssertEqual(outcome.did.map(\.state), [.updated, .updated])
    }

    func testNotesFromAFileAreHandedOverAsAFile() async throws {
        let runner = recorded().remoteTag("v0.3.0", Sha.a, in: folder)
            .on(view, status: 1, err: "release not found\n").on(view, out: Said.release("v0.3.0"))
            .on("gh release create v0.3.0")
        _ = try await gitRun(runner).run(GitRequest(directory: folder, action: .release, tag: "v0.3.0", notes: "NOTES.md"))
        let arguments = try XCTUnwrap(runner.calls.first { $0.arguments.prefix(2) == ["release", "create"] }?.arguments)
        XCTAssertEqual(Array(arguments.suffix(2)), ["--notes-file", project.appendingPathComponent("NOTES.md").path])
    }

    func testAFileThatDidNotArriveWholeIsAProblemAndStaysOwed() async throws {
        let runner = recorded().remoteTag("v0.3.0", Sha.a, in: folder)
            .on(view, status: 1, err: "release not found\n")
            .on(view, out: Said.release("v0.3.0", assets: [("tidegauge-0.3.0.tar.gz", 100)]))
            .on("gh release create v0.3.0")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .release, tag: "v0.3.0", files: ["dist/tidegauge-0.3.0.tar.gz"]))
        XCTAssertEqual(outcome.did.map(\.kind), ["release"], "the file is not said to be there")
        XCTAssertTrue(outcome.expected.contains(Wanted(kind: "asset", name: "tidegauge-0.3.0.tar.gz")))
        XCTAssertEqual(outcome.problems.map(\.kind), ["asset"])
        XCTAssertTrue(outcome.problems[0].text.contains("at 100 bytes, and the file here is \(bytes)"))
    }

    func testAFileThatIsNotAmongTheReleasesFilesIsAProblem() async throws {
        let runner = recorded().remoteTag("v0.3.0", Sha.a, in: folder)
            .on(view, status: 1, err: "release not found\n").on(view, out: Said.release("v0.3.0"))
            .on("gh release create v0.3.0")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .release, tag: "v0.3.0", files: ["dist/tidegauge-0.3.0.tar.gz"]))
        XCTAssertEqual(outcome.problems.map(\.kind), ["asset"])
        XCTAssertTrue(outcome.problems[0].text.contains("is not among the release's files when read back"))
    }

    func testAFileThatIsNotThereIsRefusedBeforeAnythingIsMade() async throws {
        let runner = recorded()
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .release, tag: "v0.3.0", files: ["dist/nothing.tar.gz"])))
        XCTAssertEqual(error.kind, .input)
        XCTAssertTrue(error.description.contains("`files` names dist/nothing.tar.gz, and there is no such file"))
        XCTAssertFalse(runner.ran("gh"))
        XCTAssertFalse(runner.ran("git tag"))
    }

    func testAReleaseThatDoesNotReadBackIsNotSaidToBeDone() async throws {
        let runner = recorded().remoteTag("v0.3.0", Sha.a, in: folder)
            .on(view, status: 1, err: "release not found\n").on("gh release create v0.3.0")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .release, tag: "v0.3.0")))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("reading it back found none"))
    }

    func testNoTagNamedAsksWithTheConvention() async throws {
        let error = await refusal(try await gitRun(recorded()).run(GitRequest(directory: folder, action: .release)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Which tag is released?"))
        XCTAssertTrue(error.description.contains("The next would be v0.2.1"))
    }

    func testARepositoryWithItsOwnReleaseScriptIsToldSoAndNothingIsTagged() async throws {
        try FileManager.default.createDirectory(at: project.appendingPathComponent("Scripts"), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: project.appendingPathComponent("Scripts/release.sh"), atomically: true, encoding: .utf8)
        let runner = recorded()
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .release, tag: "v0.3.0")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("releases through its own Scripts/release.sh: run that"))
        XCTAssertTrue(error.description.contains("Nothing was tagged or released by hand"))
        XCTAssertFalse(runner.ran("git tag"))
        XCTAssertFalse(runner.ran("git push"))
        XCTAssertFalse(runner.ran("gh"))
    }

    // MARK: A repository's own way of releasing

    func testEveryKindOfReleaseScriptIsFound() throws {
        func found(_ make: (URL) throws -> Void) throws -> String? {
            let root = try scratch("release-script")
            defer { try? FileManager.default.removeItem(at: root) }
            try make(root)
            return ReleaseScript.find(in: root.path)
        }
        XCTAssertNil(try found { _ in })
        XCTAssertEqual(try found { try "x".write(to: $0.appendingPathComponent("release.sh"), atomically: true, encoding: .utf8) }, "release.sh")
        XCTAssertEqual(try found {
            try FileManager.default.createDirectory(at: $0.appendingPathComponent("bin"), withIntermediateDirectories: true)
            try "x".write(to: $0.appendingPathComponent("bin/release"), atomically: true, encoding: .utf8)
        }, "bin/release")
        XCTAssertEqual(try found { try "builds: []\n".write(to: $0.appendingPathComponent(".goreleaser.yaml"), atomically: true, encoding: .utf8) }, "goreleaser (.goreleaser.yaml)")
        XCTAssertEqual(try found { try "build:\n\ttrue\nrelease: build\n\ttrue\n".write(to: $0.appendingPathComponent("Makefile"), atomically: true, encoding: .utf8) }, "make release")
        XCTAssertNil(try found { try "build:\n\ttrue\n".write(to: $0.appendingPathComponent("Makefile"), atomically: true, encoding: .utf8) })
        XCTAssertEqual(try found { try #"{"scripts":{"release":"node tools/cut.js"}}"#.write(to: $0.appendingPathComponent("package.json"), atomically: true, encoding: .utf8) }, "npm run release")
        XCTAssertNil(try found { try FileManager.default.createDirectory(at: $0.appendingPathComponent("release"), withIntermediateDirectories: true) }, "a folder named release is not a script")
    }
}
