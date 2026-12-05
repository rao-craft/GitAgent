import XCTest
@testable import GitCore

/// Which owner a folder's repository goes under: the call's, the folder's own remote, a kept route, the folders
/// beside it; two candidates are refused with both.
final class RoutingTests: XCTestCase {
    func route(_ folder: String, _ host: GitHost, _ owner: String) -> Routes.Route {
        Routes.Route(folder: folder, host: host, owner: owner, name: "x", at: "2026-12-01T09:00:00Z")
    }

    func testTheOrderOfTheRules() throws {
        let origin = RepoRef(host: .github, owner: "quill-press", name: "inkwell")
        let own = [route("/work/inkwell", .github, "mara")]
        let beside = [route("/work/other", .github, "tidewater")]
        let siblings = [RepoRef(host: .github, owner: "harbor-co", name: "a")]
        // The call's owner beats everything.
        var decision = try XCTUnwrap(OwnerRouting.local(.init(owner: "tidewater", origin: origin, own: own, beside: beside, siblings: siblings)))
        XCTAssertEqual(decision.owner, "tidewater")
        XCTAssertEqual(decision.why, "the call named the owner")
        // Then the folder's own remote.
        decision = try XCTUnwrap(OwnerRouting.local(.init(origin: origin, own: own, beside: beside, siblings: siblings)))
        XCTAssertEqual(decision.owner, "quill-press")
        XCTAssertTrue(decision.why.contains("the folder's own remote"))
        // Then the route kept for this folder.
        decision = try XCTUnwrap(OwnerRouting.local(.init(own: own, beside: beside, siblings: siblings)))
        XCTAssertEqual(decision.owner, "mara")
        XCTAssertTrue(decision.why.contains("the route kept for this folder"))
        // Then the routes kept for the folders beside it.
        decision = try XCTUnwrap(OwnerRouting.local(.init(beside: beside, siblings: siblings)))
        XCTAssertEqual(decision.owner, "tidewater")
        // Then the repositories beside it.
        decision = try XCTUnwrap(OwnerRouting.local(.init(siblings: siblings + siblings)))
        XCTAssertEqual(decision.owner, "harbor-co")
        XCTAssertTrue(decision.why.contains("the 2 repositories beside this folder are all under harbor-co (GitHub)"))
        // And nothing here says: the login's owners are next.
        XCTAssertNil(try OwnerRouting.local(.init()))
    }

    func testTwoCandidatesAreRefusedWithBoth() throws {
        let siblings = [RepoRef(host: .github, owner: "tidewater", name: "a"), RepoRef(host: .github, owner: "tidewater", name: "b"),
                        RepoRef(host: .github, owner: "quill-press", name: "c")]
        XCTAssertThrowsError(try OwnerRouting.local(.init(siblings: siblings))) { error in
            let refusal = error as? GitError
            XCTAssertEqual(refusal?.kind, .call)
            XCTAssertEqual(refusal?.description, "Which owner? The repositories beside this folder are under more than one: tidewater (GitHub), 2 beside this folder; quill-press (GitHub), 1 beside this folder. Say which with `owner`.")
        }
        XCTAssertThrowsError(try OwnerRouting.local(.init(beside: [route("/work/a", .github, "tidewater"), route("/work/b", .gitlab, "tidewater")]))) { error in
            XCTAssertTrue("\(error)".contains("tidewater (GitHub), tidewater (GitLab)"), "the same name on two hosts is two candidates")
        }
    }

    func testAHostNarrowsTheCandidates() throws {
        let siblings = [RepoRef(host: .github, owner: "tidewater", name: "a"), RepoRef(host: .gitlab, owner: "pier-works", name: "b")]
        let decision = try XCTUnwrap(OwnerRouting.local(.init(host: .gitlab, siblings: siblings)))
        XCTAssertEqual(decision.owner, "pier-works")
        XCTAssertEqual(decision.host, .gitlab)
    }

    func testWithNothingNearTheLoginsOnlyOwnerDecidesAndSeveralAreRefused() throws {
        let alone = try OwnerRouting.account(OwnerFacts(host: .github, signedIn: true, user: "mara"))
        XCTAssertEqual(alone.owner, "mara")
        XCTAssertThrowsError(try OwnerRouting.account(OwnerFacts(host: .github, signedIn: true, user: "mara", orgs: ["tidewater", "quill-press"]))) { error in
            XCTAssertEqual((error as? GitError)?.kind, .call)
            XCTAssertTrue("\(error)".contains("mara, tidewater, quill-press"))
            XCTAssertTrue("\(error)".contains("Say which with `owner`"))
        }
    }

    func testSiblingsAreReadFromTheFoldersBeside() throws {
        let parent = try scratch()
        defer { try? FileManager.default.removeItem(at: parent) }
        try sibling("harbor-notes", origin: "git@github.com:tidewater/harbor-notes.git", under: parent)
        try sibling("tidebook", origin: "https://github.com/tidewater/tidebook", under: parent)
        try sibling("pier", origin: "https://gitlab.com/tidewater/charts/pier.git", under: parent)
        try sibling("elsewhere", origin: "https://codeberg.org/mara/elsewhere.git", under: parent)
        try FileManager.default.createDirectory(at: parent.appendingPathComponent("not-a-repo"), withIntermediateDirectories: true)
        let mine = parent.appendingPathComponent("tidegauge")
        try sibling("tidegauge", origin: "git@github.com:mara/tidegauge.git", under: parent)
        let found = Siblings.read(beside: mine.path)
        XCTAssertEqual(found, [RepoRef(host: .github, owner: "tidewater", name: "harbor-notes"),
                               RepoRef(host: .gitlab, owner: "tidewater/charts", name: "pier"),
                               RepoRef(host: .github, owner: "tidewater", name: "tidebook")], "its own folder and other hosts are left out")
    }

    func testARemotesAddressIsReadInEverySpelling() {
        for address in ["git@github.com:tidewater/tidegauge.git", "https://github.com/tidewater/tidegauge.git", "https://github.com/tidewater/tidegauge",
                        "ssh://git@github.com/tidewater/tidegauge.git", "https://mara@github.com/tidewater/tidegauge.git/"] {
            XCTAssertEqual(RepoRef(remote: address), RepoRef(host: .github, owner: "tidewater", name: "tidegauge"), address)
        }
        XCTAssertNil(RepoRef(remote: "https://codeberg.org/mara/x.git"))
        XCTAssertNil(RepoRef(remote: "/private/tmp/remotes/x.git"))
        XCTAssertEqual(RepoRef(host: .gitlab, owner: "tidewater", name: "pier").address(.ssh), "git@gitlab.com:tidewater/pier.git")
        XCTAssertEqual(RepoRef(host: .github, owner: "tidewater", name: "pier").address(.https), "https://github.com/tidewater/pier.git")
    }

    func testRoutesAreKeptReadAndForgotten() throws {
        let support = try scratch()
        defer { try? FileManager.default.removeItem(at: support) }
        let routes = try XCTUnwrap(Routes(support: support.path))
        XCTAssertNil(Routes(support: nil), "no folder from the host, nothing kept")
        XCTAssertTrue(routes.all().isEmpty)
        try routes.keep(folder: "/work/tidegauge", RepoRef(host: .github, owner: "tidewater", name: "tidegauge"))
        try routes.keep(folder: "/work/tidegauge/", RepoRef(host: .github, owner: "tidewater", name: "tide-gauge"))
        try routes.keep(folder: "/work/harbor-notes", RepoRef(host: .github, owner: "tidewater", name: "harbor-notes"))
        try routes.keep(folder: "/elsewhere/pier", RepoRef(host: .gitlab, owner: "tidewater", name: "pier"))
        XCTAssertEqual(routes.all().count, 3, "a folder has one route on a host: the newer replaces the older")
        XCTAssertEqual(routes.file.lastPathComponent, "routes.json")
        let near = routes.near("/work/tidebook")
        XCTAssertTrue(near.own.isEmpty)
        XCTAssertEqual(Set(near.beside.map(\.name)), ["tide-gauge", "harbor-notes"])
        XCTAssertEqual(routes.near("/work/tidegauge").own.map(\.name), ["tide-gauge"])
        try routes.forget(RepoRef(host: .github, owner: "Tidewater", name: "harbor-notes"))
        XCTAssertEqual(routes.all().count, 2)
        let text = try String(contentsOf: routes.file, encoding: .utf8)
        XCTAssertTrue(text.contains("\"folder\" : \"/work/tidegauge\""))
    }
}
