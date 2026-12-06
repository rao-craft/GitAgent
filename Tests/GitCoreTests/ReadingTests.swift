import XCTest
@testable import GitCore

/// What an action is handed: the fields it reads and no other, the fields it requires among them, and what a call
/// that names none does in each moment.
final class ReadingTests: XCTestCase {
    /// A call that gives every field.
    let full = GitRequest(ask: "tag it", directory: "/work/tidegauge", moment: .craft, action: .tag, host: .gitlab, owner: "tidewater",
                          name: "tidegauge", description: "Reads the tide", isPublic: true, visibility: .internal, to: "tidewater/gauge",
                          branch: "moorings", base: "main", force: true, tag: "v0.3.0", title: "Moorings", body: "- Lists the moorings.",
                          notes: "NOTES.md", files: ["dist/gauge.tar.gz"], number: 12, workflow: "ci.yml", run: 71, commit: Sha.a,
                          path: "README.md", watch: true, what: .tags, limit: 5, topics: ["tides"], homepage: "https://example.com")

    func testARequestReadForItsFieldsKeepsOnlyThose() {
        XCTAssertEqual(full.reading(GitField.allCases), full, "every field read: the call as it came")
        XCTAssertEqual(full.reading([]), GitRequest(ask: full.ask, directory: full.directory, moment: full.moment, action: full.action),
                       "no field read: the person's words, the folder, the moment and the action stay")
        let tag = full.reading(GitAction.tag.reads)
        XCTAssertEqual(tag.tag, "v0.3.0")
        XCTAssertEqual(tag.title, "Moorings")
        XCTAssertNil(tag.owner)
        XCTAssertNil(tag.force)
        XCTAssertEqual(tag.files, [], "a list not read is an empty one, as a call that gave none")
    }

    func testAnActionRequiresOnlyFieldsItReads() {
        for action in GitAction.allCases {
            XCTAssertTrue(Set(action.requires).isSubset(of: Set(action.reads)), action.rawValue)
            XCTAssertEqual(Set(action.reads).count, action.reads.count, "\(action.rawValue) reads each field once")
        }
        XCTAssertEqual(GitAction.allCases.filter { !$0.requires.isEmpty }.map { "\($0.rawValue): \($0.requires.map(\.rawValue))" },
                       ["tag: [\"tag\"]", "release: [\"tag\"]", "rename: [\"to\"]"], "the fields whose absence the run refuses (TagTests, ReleaseTests, GuardedTests)")
    }

    func testOnlyAnActionThatActsMakesAnything() {
        for action in GitAction.allCases {
            XCTAssertEqual(action.makes.isEmpty, !action.acts, action.rawValue)
            XCTAssertFalse(action.acts && action.gives.isEmpty && action.mayGive.isEmpty, "\(action.rawValue) gives something")
        }
    }

    func testWhatACallThatNamesNoActionDoesIsTheMomentsOwn() {
        XCTAssertEqual(GitMoment.allCases.map(\.bare), [.status, .route, .status, .verify])
        XCTAssertEqual(GitDefault.allCases.map(\.action), [.status, nil, nil], "`route` and `verify` only a moment asks for")
        XCTAssertEqual(GitDefault.status.reads, GitAction.status.reads)
        XCTAssertEqual(GitDefault.status.gives, GitAction.status.gives)
        XCTAssertEqual(GitDefault.status.mayGive, GitAction.status.mayGive)
    }

    func testAnOutcomeSaysThePartsItHolds() {
        var outcome = GitOutcome(action: "push", host: .github, repository: "tidewater/tidegauge")
        XCTAssertEqual(outcome.keys, [.host, .repository])
        outcome.done("push", "tidewater/tidegauge@main", .updated, checked: "read")
        outcome.convention = TagConvention.read([])
        XCTAssertEqual(outcome.keys, [.host, .repository, .convention, .did], "in the answer's order, `did` once something was done")
        XCTAssertEqual(GitOutcome(action: "status").keys, [])
    }
}
