import XCTest
@testable import GitCore

/// `tag`: a tag on the head commit, written the way the repository's own tags are, pushed and read back; a tag that
/// is out is not moved unless the repository itself moves that name.
final class TagTests: XCTestCase {
    let folder = "/work/tidegauge"

    /// A repository that tags `v0.1.0`, `v0.2.0`, annotated.
    func versioned() -> RecordedRunner {
        RecordedRunner().folder().tags([("v0.1.0", Sha.c, true), ("v0.2.0", Sha.b, true)])
    }

    /// A repository that numbers its builds: `v0.0.0-1`, `v0.0.0-2`, and `v0.0.0` moving with each.
    func numbered() -> RecordedRunner {
        RecordedRunner().folder(origin: "git@github.com:quill-press/inkwell.git")
            .tags([("v0.0.0", Sha.b, true), ("v0.0.0-1", Sha.c, true), ("v0.0.0-2", Sha.b, true)])
    }

    func testATagIsMadeTheWayTheRepositoryTagsAndReadBack() async throws {
        let runner = versioned().on("git tag").on("git push").remoteTag("v0.3.0", Sha.a)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .tag, tag: "v0.3.0"))
        XCTAssertTrue(runner.lines.contains("git tag -a v0.3.0 -m v0.3.0"), "annotated, as its tags are")
        XCTAssertTrue(runner.lines.contains("git push origin refs/tags/v0.3.0"), "the tag alone, by its full name")
        XCTAssertTrue(runner.lines.contains("git ls-remote origin refs/tags/v0.3.0 refs/tags/v0.3.0^{}"), "read back through the tag object to its commit")
        XCTAssertEqual(outcome.did, [Did(kind: "tag", name: "v0.3.0", state: .created, checked: "`git ls-remote origin refs/tags/v0.3.0` answered aaaaaaa, the head commit")])
        XCTAssertEqual(outcome.convention?.annotated, true)
        XCTAssertEqual(outcome.convention?.latest, "v0.2.0")
        XCTAssertTrue(outcome.notes[0].contains("annotated, as this repository's tags are"))
        XCTAssertFalse(runner.lines.contains { $0.contains("--tags") }, "no other tag rides along")
    }

    func testALightweightRepositoryGetsALightweightTag() async throws {
        let runner = RecordedRunner().folder().tags([("v1.0.0", Sha.b, false)])
            .on("git tag").on("git push").remoteTag("v1.0.1", Sha.a, annotated: false)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .tag, tag: "v1.0.1"))
        XCTAssertTrue(runner.lines.contains("git tag v1.0.1"))
        XCTAssertFalse(runner.ran("git tag -a"))
        XCTAssertTrue(outcome.notes[0].contains("lightweight"))
    }

    func testAFirstTagIsAnnotatedWithTheTitleAsItsMessage() async throws {
        let runner = RecordedRunner().folder().tags([]).on("git tag").on("git push").remoteTag("v0.1.0", Sha.a)
        _ = try await gitRun(runner).run(GitRequest(directory: folder, action: .tag, tag: "v0.1.0", title: "First cut"))
        XCTAssertEqual(runner.calls.first { $0.arguments.first == "tag" }?.arguments, ["tag", "-a", "v0.1.0", "-m", "First cut"])
    }

    func testATagThatIsOutIsNotMoved() async throws {
        let runner = versioned()
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .tag, tag: "v0.2.0")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("The tag v0.2.0 is taken"))
        XCTAssertTrue(error.description.contains("A tag that is out is not moved"))
        XCTAssertTrue(error.description.contains("The next would be v0.2.1 or v0.3.0 or v1.0.0"), "the convention's next names are the fix")
        XCTAssertFalse(runner.ran("git tag"))
        XCTAssertFalse(runner.ran("git push"))
    }

    func testATagAlreadyOnTheHeadIsUnchanged() async throws {
        let runner = RecordedRunner().folder().tags([("v0.2.0", Sha.a, true)])
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .tag, tag: "v0.2.0"))
        XCTAssertEqual(outcome.did.map(\.state), [.unchanged])
        XCTAssertFalse(runner.ran("git push"))
    }

    func testANameTheRepositoryMovesIsMovedWithALease() async throws {
        let runner = numbered().on("git tag").on("git push").remoteTag("v0.0.0", Sha.a)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .tag, tag: "v0.0.0"))
        XCTAssertEqual(outcome.convention?.floating, ["v0.0.0"])
        XCTAssertTrue(runner.lines.contains("git tag -a -f v0.0.0 -m v0.0.0"))
        XCTAssertTrue(runner.lines.contains("git push origin refs/tags/v0.0.0 --force-with-lease=refs/tags/v0.0.0:\(Sha.object)"),
                      "held to the tag object it named, so a move made elsewhere is not thrown away")
        XCTAssertEqual(outcome.did.map(\.state), [.updated])
        XCTAssertTrue(outcome.did[0].checked.contains("it named bbbbbbb"))
        XCTAssertTrue(outcome.notes[0].contains("this repository moves it with each release"))
    }

    func testATakenBuildNameGetsTheNextNumberWhereTheRepositoryNumbers() async throws {
        let runner = numbered().on("git tag").on("git push").remoteTag("v0.0.0-3", Sha.a)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .tag, tag: "v0.0.0-2"))
        XCTAssertTrue(runner.lines.contains("git tag -a v0.0.0-3 -m v0.0.0-3"))
        XCTAssertEqual(outcome.did.map(\.name), ["v0.0.0-3"])
        XCTAssertEqual(outcome.expected, [Wanted(kind: "tag", name: "v0.0.0-3")], "what is owed is the tag that was made")
        XCTAssertTrue(outcome.notes[0].contains("v0.0.0-2 is taken"))
        XCTAssertFalse(runner.lines.contains { $0.contains("force") }, "a build tag is never moved")
    }

    func testNoTagNamedAsksWithTheConvention() async throws {
        let error = await refusal(try await gitRun(versioned()).run(GitRequest(directory: folder, action: .tag)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Which tag? Say it with `tag`"))
        XCTAssertTrue(error.description.contains("versions are tagged with a v (the highest is v0.2.0)"))
        XCTAssertTrue(error.description.contains("The next would be v0.2.1"))
    }

    func testANameATagCannotHaveIsRefused() async throws {
        let error = await refusal(try await gitRun(versioned()).run(GitRequest(directory: folder, action: .tag, tag: "v0.3 beta")))
        XCTAssertEqual(error.kind, .input)
        XCTAssertTrue(error.description.contains("Give one like v0.2.1"))
    }

    func testALocalTagOnAnotherCommitIsNotPushedAsThisOne() async throws {
        let runner = RecordedRunner().folder().tags([("v0.2.0", Sha.b, true)])
            .now("git for-each-ref refs/tags", in: folder, out: "v0.2.0\ttag\t\(Sha.object)\t\(Sha.b)\nv0.3.0\ttag\t\(Sha.object)\t\(Sha.c)\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .tag, tag: "v0.3.0")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("never pushed"))
        XCTAssertTrue(error.description.contains("git tag -d v0.3.0"))
        XCTAssertFalse(runner.ran("git push"))
    }

    func testATagThatDoesNotReadBackIsNotSaidToBeDone() async throws {
        let runner = versioned().on("git tag").on("git push").remoteTag("v0.3.0", nil)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .tag, tag: "v0.3.0")))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("the remote does not read it at aaaaaaa"))
    }

    func testATagPushRefusedAtTheKeySaysUnlock() async throws {
        let runner = versioned().on("git tag").on("git push", status: 128, err: Said.lockedKey)
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: folder, action: .tag, tag: "v0.3.0")))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("Unlock the Mac"))
    }

    func testARepositoryWithItsOwnReleaseScriptIsToldSoBesideTheTag() async throws {
        let project = try scratch("inkwell")
        defer { try? FileManager.default.removeItem(at: project) }
        try FileManager.default.createDirectory(at: project.appendingPathComponent("Scripts"), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: project.appendingPathComponent("Scripts/release.sh"), atomically: true, encoding: .utf8)
        let runner = RecordedRunner().folder(project.path, origin: "git@github.com:quill-press/inkwell.git")
            .tags([("v0.1.0", Sha.b, true)], in: project.path)
            .on("git tag").on("git push").remoteTag("v0.2.0", Sha.a, in: project.path)
        let outcome = try await gitRun(runner).run(GitRequest(directory: project.path, action: .tag, tag: "v0.2.0"))
        XCTAssertEqual(outcome.did.map(\.kind), ["tag"])
        XCTAssertEqual(outcome.problems.map(\.kind), ["release-script"])
        XCTAssertTrue(outcome.problems[0].text.contains("Scripts/release.sh"))
    }

    // MARK: The convention, read from the tags alone

    func testTheConventionIsReadFromTheTagsThereAre() {
        var convention = TagConvention.read([])
        XCTAssertEqual(convention.said, "no tags yet")
        XCTAssertTrue(convention.annotated, "a first tag is annotated")
        XCTAssertNil(convention.prefix)
        XCTAssertTrue(convention.next.isEmpty)

        convention = TagConvention.read([TagFacts(name: "1.9.0", annotated: false), TagFacts(name: "1.10.0", annotated: false), TagFacts(name: "latest", annotated: false)])
        XCTAssertEqual(convention.prefix, "", "bare versions")
        XCTAssertEqual(convention.latest, "1.10.0", "by number, not by letter")
        XCTAssertFalse(convention.annotated)
        XCTAssertEqual(convention.floating, ["latest"])
        XCTAssertFalse(convention.numbered)
        XCTAssertEqual(convention.next, ["1.10.1", "1.11.0", "2.0.0"])

        convention = TagConvention.read([TagFacts(name: "v0.0.0", annotated: true), TagFacts(name: "v0.0.0-1", annotated: true), TagFacts(name: "v0.0.0-2", annotated: true)])
        XCTAssertEqual(convention.prefix, "v")
        XCTAssertTrue(convention.numbered)
        XCTAssertEqual(convention.floating, ["v0.0.0"])
        XCTAssertEqual(convention.next.first, "v0.0.0-3")
        XCTAssertTrue(convention.said.contains("v0.0.0 moves with each release"))
        XCTAssertTrue(convention.said.contains("a build gets a number after the version"))
    }

    func testVersionsAndBuildsAreToldApart() {
        XCTAssertEqual(TagConvention.version(of: "v1.2.3"), [1, 2, 3])
        XCTAssertEqual(TagConvention.version(of: "1.2"), [1, 2])
        XCTAssertNil(TagConvention.version(of: "v1.2.3-4"), "a build tag is not a version of its own")
        XCTAssertNil(TagConvention.version(of: "latest"))
        XCTAssertEqual(TagConvention.build(of: "v0.4.0-12")?.base, "v0.4.0")
        XCTAssertEqual(TagConvention.build(of: "v0.4.0-12")?.number, 12)
        XCTAssertNil(TagConvention.build(of: "release-candidate"))
    }
}
