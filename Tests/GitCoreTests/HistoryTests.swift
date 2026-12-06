import Foundation
import XCTest
@testable import GitCore

/// `history`: who reads (gh's login, a held GH_TOKEN, no one), the sign-in when no one can, GitHub's records read page
/// by page into a records folder replaced whole, the pull request's commits fetched into a bare store by
/// `refs/pull/N/head` and by sha, and every refusal naming its fix. GitHub is `FakeGitHub` (recorded REST and GraphQL
/// answers, made-up people) and its git is `HistoryOrigin` (a fixture origin built with real git); nothing reaches a
/// network, a login or a token of anyone's. Every answer is held to what `history` declares (`HeldRun`).
final class HistoryTests: XCTestCase {
    /// A made-up token: nothing real is ever handed to a test.
    let token = "tok_madeup_history_0123456789"
    let link = "https://github.com/harbor/tidebook/pull/7"
    let web = "gh auth login --web --hostname github.com"

    var origin: HistoryOrigin!
    var folder: URL!
    var originCopy: URL!

    var into: String { folder.appendingPathComponent("into").path }
    var support: URL { folder.appendingPathComponent("support", isDirectory: true) }
    var store: String { into + "/harbor/tidebook.git" }
    var records: String { into + "/harbor/tidebook/pull/7/records" }

    override func setUpWithError() throws {
        origin = try HistoryOrigin.shared()
        folder = try scratch("git-history")
        originCopy = try origin.copy(into: folder)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    func fake(_ state: HistoryStory.State = .open, visibility: String = "public") throws -> FakeGitHub {
        let fake = FakeGitHub(origin: originCopy)
        try HistoryStory(origin: origin, state: state, visibility: visibility).lay(on: fake, origin: originCopy)
        return fake
    }

    func run(_ fake: FakeGitHub, token: String? = nil, call: Double = 5, fetch: Double = 60, support: String?? = .none) -> HeldRun {
        let folder = support ?? self.support.path
        return HeldRun(GitRun(runner: fake, signins: Signins(support: folder),
                              limits: GitLimits(call: call, push: 5, watch: 0, poll: 0, appear: 0, signin: 5, fetch: fetch),
                              token: { $0 == "GH_TOKEN" ? token : nil }, support: folder))
    }

    func history(_ url: String? = "https://github.com/harbor/tidebook/pull/7", number: Int? = nil, into: String?? = .none,
                 directory: String = "/work/tidebook", moment: GitMoment = .sourcing) -> GitRequest {
        GitRequest(directory: directory, moment: moment, action: .history, number: number, url: url, into: into ?? self.into)
    }

    /// The routes and queries `gh` and `curl` were asked, in order.
    func reads(_ fake: FakeGitHub) -> [String] {
        fake.calls.compactMap { command -> String? in
            if command.tool == "curl" { return "curl " + String((command.arguments.last ?? "").dropFirst("https://api.github.com/".count)) }
            guard command.tool == "gh", command.arguments.first == "api" else { return nil }
            if command.arguments.contains("graphql") {
                let query = command.arguments.first { $0.hasPrefix("query=") }.map { HistoryQueries.name(of: String($0.dropFirst(6))) } ?? "?"
                return "graphql " + query
            }
            return "gh " + (command.arguments.last ?? "")
        }
    }

    func fetches(_ fake: FakeGitHub) -> [Command] { fake.calls.filter { $0.tool == "git" && $0.arguments.contains("fetch") } }

    func files(under path: String) -> [String] {
        let manager = FileManager.default
        guard let walker = manager.enumerator(atPath: path) else { return [] }
        return walker.compactMap { $0 as? String }.filter { name in
            var folder: ObjCBool = false
            return manager.fileExists(atPath: path + "/" + name, isDirectory: &folder) && !folder.boolValue
        }
    }

    // MARK: The probe

    func testGhsOwnLoginReadsFirst() async throws {
        let fake = try fake()
        let outcome = try await run(fake).run(history())
        let facts = try XCTUnwrap(outcome.history)
        XCTAssertEqual(facts.format, "git-history/1")
        XCTAssertEqual(facts.access, HistoryAccess(read: true, as: .gh, user: "dev-one", visibility: .public, tried: [HistoryTry(as: .gh, user: "dev-one", status: 200)]))
        XCTAssertEqual(facts.url, link)
        XCTAssertEqual(facts.link, HistoryLink(given: link))
        XCTAssertEqual(facts.into, into)
        XCTAssertEqual(outcome.repository, "harbor/tidebook")
        XCTAssertEqual(fake.lines.first, "gh auth status --active --hostname github.com", "gh's login is asked first")
        XCTAssertEqual(reads(fake).first, "gh \(HistoryStory.pull)")
        XCTAssertFalse(fake.calls.contains { $0.tool == "curl" }, "gh read it: no one else is asked")
        XCTAssertTrue(fake.tokens.isEmpty, "no token was held, and none was handed down")
        XCTAssertTrue(outcome.notes.contains { $0.hasPrefix("Read harbor/tidebook#7 (open) as dev-one through gh: 12 records, ") }, "\(outcome.notes)")
        XCTAssertTrue(fake.unanswered.isEmpty, "\(fake.unanswered)")
    }

    func testAHeldTokenReadsWhatGhsLoginCannotSee() async throws {
        let fake = try fake(visibility: "private")
        fake.on("gh \(HistoryStory.pull)", .notFound)
        let outcome = try await run(fake, token: token).run(history())
        let facts = try XCTUnwrap(outcome.history)
        XCTAssertEqual(facts.access, HistoryAccess(read: true, as: .token, user: "dev-two", visibility: .private,
                                                   tried: [HistoryTry(as: .gh, user: "dev-one", status: 404), HistoryTry(as: .token, user: "dev-two", status: 200)]))
        XCTAssertEqual(fake.tokens, [token], "the held token reached the children that read with it")
        let after = fake.calls.drop { !($0.tool == "gh" && $0.environment != nil) }
        XCTAssertTrue(after.filter { $0.tool == "gh" }.allSatisfy { $0.environment?.names == ["GH_TOKEN"] }, "every read after it is the token's")
        XCTAssertTrue(fetches(fake).allSatisfy { $0.environment?.names.contains("GH_TOKEN") == true }, "and every fetch")
        XCTAssertTrue(outcome.notes.contains { $0.contains("with the GH_TOKEN the host holds (dev-two)") }, "\(outcome.notes)")
    }

    func testATokenGitHubRefusesAloneAsksForAnother() async throws {
        let fake = try fake(visibility: "private")
        fake.login = nil
        fake.on("token \(HistoryStory.pull)", FakeGitHub.Reply(401, ["message": "Bad credentials", "status": "401"]))
        fake.on("anonymous \(HistoryStory.pull)", .notFound)
        let outcome = try await run(fake, token: token).run(history())
        let facts = try XCTUnwrap(outcome.history)
        XCTAssertEqual(facts.access, HistoryAccess(read: false, reason: .tokenRefused, tried: [
            HistoryTry(as: .gh, skipped: .signedOut), HistoryTry(as: .token, status: 401), HistoryTry(as: .anonymous, status: 404),
        ]))
        XCTAssertEqual(outcome.signin, SigninFacts(host: .github, state: .asked, url: GitHost.github.secret.url, secret: "GH_TOKEN"))
        XCTAssertEqual(outcome.problems.map(\.kind), ["signin"])
        XCTAssertTrue(outcome.notes.contains { $0.contains("GitHub refused the GH_TOKEN the host holds (401)") }, "\(outcome.notes)")
        XCTAssertFalse(fake.lines.contains(web), "a token was refused: no page is started over it")
        XCTAssertNil(facts.pull)
        XCTAssertNil(facts.records)
    }

    func testAPublicRepositoryIsReadWithNoLogin() async throws {
        let fake = try fake(.forcePushed)
        fake.login = nil
        let outcome = try await run(fake).run(history())
        let facts = try XCTUnwrap(outcome.history)
        XCTAssertEqual(facts.access, HistoryAccess(read: true, as: .anonymous, visibility: .public, tried: [
            HistoryTry(as: .gh, skipped: .signedOut), HistoryTry(as: .token, skipped: .noToken), HistoryTry(as: .anonymous, status: 200),
        ]))
        XCTAssertEqual(fake.lines.filter { $0.hasPrefix("gh ") }, ["gh auth status --active --hostname github.com"], "past the probe, curl alone reads")
        XCTAssertTrue(reads(fake).allSatisfy { $0.hasPrefix("curl ") }, "\(reads(fake))")
        XCTAssertTrue(fake.calls.filter { $0.tool == "curl" }.allSatisfy { $0.arguments.first == "-q" && !$0.arguments.contains { $0.lowercased().contains("authorization") } },
                      "curl reads no .curlrc and sends no token")
        XCTAssertEqual(facts.records?.map(\.name), [.pull, .commits, .files, .reviews, .reviewComments, .issueComments, .timelineRest, .checks, .unservedCommits])
        XCTAssertEqual(facts.unread?.map(\.record), [.header, .timeline, .threads, .edits])
        XCTAssertTrue(facts.unread?.allSatisfy { $0.why == .anonymous } == true)
        XCTAssertTrue(fetches(fake).allSatisfy { command in
            command.arguments.contains("credential.helper=") && !command.arguments.contains { $0.hasPrefix("credential.https://github.com.helper") }
        }, "an anonymous fetch has no credential helper at all")
        // The REST timeline's force pushes name their afters.
        XCTAssertTrue(facts.fetched?.contains(HistoryFetch(sha: origin["a2"], as: .after, ref: "refs/history/7/seen/\(origin["a2"])")) == true, "\(facts.fetched ?? [])")
        XCTAssertTrue(outcome.notes.contains { $0.hasPrefix("Read with no login: GitHub's GraphQL API answers no anonymous caller") })
    }

    func testEveryReaderMissingAPullRequestOfARepositoryThatAnswersIsTheCalls() async throws {
        let fake = try fake()
        fake.now(HistoryStory.pull, .notFound)
        let error = await refusal(try await run(fake).run(history()))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("harbor/tidebook has no pull request #7 that GitHub shows (read as dev-one through gh)"), error.description)
        XCTAssertEqual(reads(fake).suffix(2), ["curl \(HistoryStory.pull)", "gh \(HistoryStory.repo)"], "the best reader asks the repository")
    }

    func testSignedOutWithAPrivateRepositoryStartsGhsSignInAndSaysItWhileItWaits() async throws {
        let fake = try fake(visibility: "private")
        fake.login = nil
        fake.now(HistoryStory.pull, .notFound)
        fake.now(HistoryStory.repo, .notFound)
        fake.starts.onStart(web, out: Said.webSignin, pid: 601)
        let outcome = try await run(fake).run(history())
        let facts = try XCTUnwrap(outcome.history)
        XCTAssertEqual(facts.access, HistoryAccess(read: false, reason: .signedOut, tried: [
            HistoryTry(as: .gh, skipped: .signedOut), HistoryTry(as: .token, skipped: .noToken), HistoryTry(as: .anonymous, status: 404),
        ]))
        let signin = try XCTUnwrap(outcome.signin)
        XCTAssertEqual(signin.state, .waiting)
        XCTAssertEqual(signin.url, "https://github.com/login/device")
        XCTAssertEqual(signin.code, "WDJB-MJHT")
        XCTAssertEqual(outcome.problems.map(\.kind), ["signin"])
        XCTAssertTrue(try XCTUnwrap(outcome.problems.first?.text).contains("call `history` again once they have"), "the call to make again is this one, never `login`")
        XCTAssertEqual(fake.calls.filter { $0.line == web }.count, 1)
        XCTAssertTrue(fake.alive(601), "it goes on waiting after the call has answered")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store), "nothing is fetched before anyone can read")

        let again = try await run(fake).run(history())
        XCTAssertEqual(again.signin?.state, .waiting, "said again while it waits")
        XCTAssertEqual(fake.calls.filter { $0.line == web }.count, 1, "and never started twice")
    }

    func testSignedInAsAnAccountThatSeesNothingAsksForAToken() async throws {
        let fake = try fake(visibility: "private")
        fake.now(HistoryStory.pull, .notFound)
        fake.now(HistoryStory.repo, .notFound)
        let outcome = try await run(fake).run(history())
        let facts = try XCTUnwrap(outcome.history)
        XCTAssertEqual(facts.access, HistoryAccess(read: false, reason: .privateOrMissing, tried: [
            HistoryTry(as: .gh, user: "dev-one", status: 404), HistoryTry(as: .token, skipped: .noToken), HistoryTry(as: .anonymous, status: 404),
        ]))
        XCTAssertEqual(outcome.signin, SigninFacts(host: .github, state: .asked, url: GitHost.github.secret.url, secret: "GH_TOKEN"))
        XCTAssertFalse(fake.lines.contains(web), "gh's own login is left as it is")
        XCTAssertTrue(outcome.notes.contains { $0.contains("answers 404 to gh as dev-one and an anonymous reader") }, "\(outcome.notes)")
    }

    func testNoGhAndNoAnonymousReadIsTheMachines() async throws {
        let fake = try fake(visibility: "private")
        fake.gh = nil
        fake.now(HistoryStory.pull, .notFound)
        fake.now(HistoryStory.repo, .notFound)
        let error = await refusal(try await run(fake, token: token).run(history()))
        XCTAssertEqual(error.kind, .device)
        XCTAssertTrue(error.description.contains("`gh` is not on the PATH"), error.description)
        XCTAssertTrue(fake.tokens.isEmpty, "with no gh, a held token reaches nothing")
    }

    // MARK: The records

    func testEachRecordIsReadInOrderOnePageACommandAndWrittenAsCanonicalJSON() async throws {
        let fake = try fake()
        let outcome = try await run(fake).run(history())
        let pull = HistoryStory.pull
        let repo = HistoryStory.repo
        XCTAssertEqual(reads(fake), [
            "gh \(pull)",
            "gh \(pull)/commits?per_page=100&page=1",
            "gh \(pull)/files?per_page=100&page=1",
            "gh \(pull)/reviews?per_page=100&page=1",
            "gh \(pull)/comments?per_page=100&page=1",
            "gh \(repo)/issues/7/comments?per_page=100&page=1",
            "graphql GitHistoryHeader", "graphql GitHistoryTimeline", "graphql GitHistoryThreads", "graphql GitHistoryEdits",
        ] + [origin["b1"], origin["b2"]].sorted().flatMap { ["gh \(repo)/commits/\($0)/check-runs?per_page=100&page=1", "gh \(repo)/commits/\($0)/status"] })
        let facts = try XCTUnwrap(outcome.history)
        let manifest = try XCTUnwrap(facts.records)
        XCTAssertEqual(manifest.map(\.name), [.pull, .commits, .files, .reviews, .reviewComments, .issueComments, .header, .timeline, .threads, .edits, .checks, .unservedCommits])
        XCTAssertEqual(manifest.map(\.path), manifest.map { records + "/" + $0.name.file })
        XCTAssertTrue(manifest.allSatisfy { $0.complete && FileManager.default.fileExists(atPath: $0.path) })
        XCTAssertEqual(Set(files(under: records)), Set(manifest.map(\.name.file)), "every record listed, and nothing else")
        let commits = try XCTUnwrap(manifest.first { $0.name == .commits })
        XCTAssertEqual(commits.count, 2)
        XCTAssertEqual(commits.total, 2)
        XCTAssertEqual(commits.pages, 1)
        XCTAssertEqual(commits.source, .rest)
        XCTAssertEqual(manifest.first { $0.name == .edits }?.count, 2, "the edited issue comment and review comment")

        // Canonical bytes: sorted keys, slashes as they are.
        let story = HistoryStory(origin: origin, state: .open)
        let written = try Data(contentsOf: URL(fileURLWithPath: records + "/pull.json"))
        XCTAssertEqual(written, try JSONSerialization.data(withJSONObject: story.record, options: [.sortedKeys, .withoutEscapingSlashes]))
        XCTAssertTrue(String(decoding: written, as: UTF8.self).contains("\"full_name\":\"harbor/tidebook\""))
        let edits = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: records + "/edits.json"))) as? [String: Any])
        XCTAssertEqual(Set(edits.keys), ["IC_202", "PRRC_101"])
        let checks = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: records + "/checks.json"))) as? [String: [String: Any]])
        XCTAssertEqual(Set(checks.keys), [origin["b1"], origin["b2"]])
        XCTAssertEqual(checks[origin["b2"]]?["found"] as? Bool, true)
        XCTAssertEqual(facts.rate?.core, HistoryRateBucket(limit: 5_000, remaining: 4_990, reset: "2026-03-01T11:00:00Z"))
        XCTAssertEqual(facts.rate?.graphql, HistoryRateBucket(limit: 5_000, remaining: 4_980, reset: "2026-03-01T11:00:00Z", cost: 1))
    }

    func testEveryPageIsReadUntilAShortPageOrNoNextPage() async throws {
        let fake = try fake()
        let story = HistoryStory(origin: origin, state: .open)
        var record = story.record
        record["comments"] = 101
        fake.now(HistoryStory.pull, .ok(record))
        let comments: [Any] = (1...101).map { ["id": 1_000 + $0, "node_id": "IC_\(1_000 + $0)", "body": "Note \($0)"] }
        let route = "\(HistoryStory.repo)/issues/7/comments"
        fake.now(HistoryStory.page(route, 1), .ok(Array(comments[0..<100])))
        fake.now(HistoryStory.page(route, 2), .ok(Array(comments[100...])))
        let nodes = story.timelineNodes
        fake.now("graphql GitHistoryTimeline", .ok(HistoryStory.data(["timelineItems": HistoryStory.connection(Array(nodes[0..<2]), total: nodes.count, next: "c1")])))
        fake.now("graphql GitHistoryTimeline after=c1", .ok(HistoryStory.data(["timelineItems": HistoryStory.connection(Array(nodes[2...]), total: nodes.count)])))
        // One comment edited 101 times: read again alone, paged.
        let revisions: [Any] = (1...101).map { ["id": "UCE_\($0)", "diff": "Revision \($0)"] }
        fake.now("graphql GitHistoryEdits", .ok(["data": ["rateLimit": HistoryStory.graphRate(), "nodes": [
            ["id": "IC_202", "userContentEdits": HistoryStory.connection(Array(revisions[0..<100]), total: 101)],
            ["id": "PRRC_101", "userContentEdits": HistoryStory.connection([revisions[0]])],
        ]]]))
        fake.now("graphql GitHistoryEditsMore id=IC_202", .ok(["data": ["rateLimit": HistoryStory.graphRate(), "node": ["userContentEdits": HistoryStory.connection(Array(revisions[0..<100]), total: 101, next: "e1")]]]))
        fake.now("graphql GitHistoryEditsMore id=IC_202 after=e1", .ok(["data": ["rateLimit": HistoryStory.graphRate(), "node": ["userContentEdits": HistoryStory.connection([revisions[100]], total: 101)]]]))

        let outcome = try await run(fake).run(history())
        let manifest = try XCTUnwrap(outcome.history?.records)
        let issueComments = try XCTUnwrap(manifest.first { $0.name == .issueComments })
        XCTAssertEqual(issueComments.count, 101)
        XCTAssertEqual(issueComments.pages, 2)
        XCTAssertTrue(issueComments.complete)
        let timeline = try XCTUnwrap(manifest.first { $0.name == .timeline })
        XCTAssertEqual(timeline.count, nodes.count)
        XCTAssertEqual(timeline.pages, 2)
        XCTAssertTrue(timeline.complete)
        let edits = try XCTUnwrap(manifest.first { $0.name == .edits })
        XCTAssertEqual(edits.count, 102)
        XCTAssertEqual(edits.total, 102)
        XCTAssertEqual(edits.pages, 3, "one batch, then two pages for the one with more than 100")
        XCTAssertTrue(edits.complete)
        XCTAssertEqual(reads(fake).filter { $0.hasPrefix("gh \(route)") }.count, 2, "one command a page")
        XCTAssertTrue(fake.unanswered.isEmpty, "\(fake.unanswered)")
        let written = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: records + "/edits.json"))) as? [String: [String: Any]])
        XCTAssertEqual((written["IC_202"]?["nodes"] as? [Any])?.count, 101)
    }

    func testEachReadReplacesTheRecordsWholeAndARefusalPartWayLeavesThem() async throws {
        let fake = try fake()
        _ = try await run(fake).run(history())
        let sentinel = records + "/left-by-the-first-read"
        FileManager.default.createFile(atPath: sentinel, contents: Data())

        _ = try await run(fake).run(history())
        XCTAssertFalse(FileManager.default.fileExists(atPath: sentinel), "the records folder is replaced whole")
        let pullFolder = into + "/harbor/tidebook/pull/7"
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: pullFolder), ["records"], "nothing of a read is left beside it")

        FileManager.default.createFile(atPath: sentinel, contents: Data())
        fake.now(HistoryStory.page("\(HistoryStory.pull)/reviews"), FakeGitHub.Reply(502, ["message": "Server Error"]))
        let error = await refusal(try await run(fake).run(history()))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sentinel), "a refused read leaves the records before it")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: pullFolder), ["records"], "and nothing of its own")
    }

    // MARK: The fetches

    func testTheHeadIsFetchedByItsPullRefAndTheMergeRefNever() async throws {
        let fake = try fake()
        let outcome = try await run(fake).run(history())
        let facts = try XCTUnwrap(outcome.history)
        let first = try XCTUnwrap(fetches(fake).first)
        XCTAssertEqual(Array(first.arguments.suffix(3)), ["https://github.com/harbor/tidebook.git", "+refs/pull/7/head:refs/history/7/head", "+refs/heads/main:refs/history/7/base"])
        XCTAssertFalse(fake.lines.contains { $0.contains("refs/pull/7/merge") }, "GitHub's trial merge is never asked for")
        XCTAssertEqual(facts.store, HistoryStore(path: store, head: "refs/history/7/head", base: "refs/history/7/base", seen: "refs/history/7/seen/"))
        XCTAssertEqual(facts.fetched, [
            HistoryFetch(sha: origin["b2"], as: .head, ref: "refs/history/7/head"),
            HistoryFetch(sha: origin["m2"], as: .base, ref: "refs/history/7/base"),
            HistoryFetch(sha: origin["m2"], as: .baseSha, ref: "refs/history/7/seen/\(origin["m2"])"),
        ])
        XCTAssertEqual(fetches(fake).count, 1, "the base commit was in the store already: kept, not fetched")
        XCTAssertEqual(try HistoryOrigin.git(["rev-parse", "refs/history/7/head"], in: URL(fileURLWithPath: store)), origin["b2"])
        XCTAssertEqual(facts.unfetched, [])
        XCTAssertEqual(facts.pull?.head, HistoryHead(ref: "batch-reads", sha: origin["b2"], repository: "harbor/tidebook"))
    }

    func testAForcePushedPullRequestFetchesEachReplacedHeadBySha() async throws {
        let fake = try fake(.forcePushed)
        let outcome = try await run(fake).run(history())
        let facts = try XCTUnwrap(outcome.history)
        let a2 = origin["a2"]
        let gone = HistoryStory.gone
        let bySha = fetches(fake).dropFirst().map { $0.arguments.last ?? "" }
        XCTAssertEqual(bySha, ["\(gone):refs/history/7/seen/\(gone)", "\(a2):refs/history/7/seen/\(a2)"], "one fetch for each sha the store lacks")
        XCTAssertTrue(facts.fetched?.contains(HistoryFetch(sha: a2, as: .after, ref: "refs/history/7/seen/\(a2)")) == true)
        XCTAssertTrue(facts.fetched?.contains(HistoryFetch(sha: a2, as: .before, ref: "refs/history/7/seen/\(a2)")) == true)
        XCTAssertEqual(facts.unfetched, [HistoryUnfetched(sha: gone, as: .before, why: .notServed,
                                                          said: "fatal: remote error: upload-pack: not our ref \(gone)")])
        XCTAssertEqual(try HistoryOrigin.git(["rev-parse", "refs/history/7/seen/\(a2)"], in: URL(fileURLWithPath: store)), a2)
        let unserved = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: records + "/unserved-commits.json"))) as? [[String: Any]])
        XCTAssertEqual(unserved.count, 1)
        XCTAssertEqual(unserved.first?["sha"] as? String, gone)
        XCTAssertEqual(unserved.first?["status"] as? Int, 422)
        let checks = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: records + "/checks.json"))) as? [String: Any])
        XCTAssertEqual(Set(checks.keys), [a2, origin["b1"], origin["b2"]], "the replaced head GitHub still has is checked too")
        XCTAssertTrue(outcome.notes.contains { $0.hasSuffix("1 not served by GitHub.") }, "\(outcome.notes)")
    }

    func testAForcePushWithNoBeforeIsSaidWithNoSha() async throws {
        let fake = try fake(.forcePushed)
        let story = HistoryStory(origin: origin, state: .forcePushed)
        var nodes = story.timelineNodes
        nodes[0] = ["__typename": "HeadRefForcePushedEvent", "id": "HRFPE_1", "beforeCommit": NSNull(), "afterCommit": ["oid": origin["a2"]]]
        fake.now("graphql GitHistoryTimeline", .ok(HistoryStory.data(["timelineItems": HistoryStory.connection(nodes)])))
        let outcome = try await run(fake).run(history())
        XCTAssertEqual(outcome.history?.unfetched, [HistoryUnfetched(as: .before, why: .noSha)])
        XCTAssertFalse(fake.lines.contains { $0.contains(HistoryStory.gone) })
    }

    func testAClosedPullRequestWhoseBranchIsGoneReadsByItsPullRef() async throws {
        let fake = try fake(.closedHeadDeleted)
        let outcome = try await run(fake).run(history())
        let pull = try XCTUnwrap(outcome.history?.pull)
        XCTAssertEqual(pull.state, .closed)
        XCTAssertEqual(pull.closed, HistoryClosed(at: "2026-03-01T11:00:00Z"))
        XCTAssertNil(pull.merged, "closed without merge: GitHub's last trial merge is not a merge")
        XCTAssertEqual(pull.head, HistoryHead(ref: "batch-reads", sha: origin["b2"]), "the head's repository is gone")
        XCTAssertEqual(outcome.history?.fetched?.first, HistoryFetch(sha: origin["b2"], as: .head, ref: "refs/history/7/head"))
        XCTAssertFalse(fake.lines.contains { $0.contains("refs/heads/batch-reads") }, "the branch is never asked for")
        XCTAssertTrue(outcome.notes.contains { $0.hasPrefix("Read harbor/tidebook#7 (closed without merge)") }, "\(outcome.notes)")
    }

    func testAPullRequestMergedBySquashSaysSo() async throws {
        let fake = try fake(.mergedSquash)
        let outcome = try await run(fake).run(history())
        let pull = try XCTUnwrap(outcome.history?.pull)
        XCTAssertEqual(pull.state, .merged)
        XCTAssertEqual(pull.merged, HistoryMerged(sha: origin["s1"], at: "2026-03-01T11:00:00Z", by: "dev-two", kind: .squash))
        XCTAssertTrue(outcome.history?.fetched?.contains(HistoryFetch(sha: origin["s1"], as: .merge, ref: "refs/history/7/seen/\(origin["s1"])")) == true)
        XCTAssertTrue(outcome.notes.contains { $0.hasPrefix("Read harbor/tidebook#7 (merged by squash)") }, "\(outcome.notes)")
    }

    func testADeletedBaseBranchIsFetchedAgainHeadOnly() async throws {
        let fake = try fake()
        var record = HistoryStory(origin: origin, state: .open).record
        record["base"] = ["ref": "release-1", "sha": origin["m1"], "repo": ["full_name": "harbor/tidebook", "visibility": "public"]]
        fake.now(HistoryStory.pull, .ok(record))
        let outcome = try await run(fake).run(history())
        let named = fetches(fake).prefix(2).map { Array($0.arguments.drop { $0 != "https://github.com/harbor/tidebook.git" }.dropFirst()) }
        XCTAssertEqual(named, [["+refs/pull/7/head:refs/history/7/head", "+refs/heads/release-1:refs/history/7/base"], ["+refs/pull/7/head:refs/history/7/head"]])
        let facts = try XCTUnwrap(outcome.history)
        XCTAssertNil(facts.store?.base, "no base branch to keep")
        XCTAssertTrue(facts.fetched?.contains(HistoryFetch(sha: origin["m1"], as: .baseSha, ref: "refs/history/7/seen/\(origin["m1"])")) == true, "its commit read by sha")
    }

    // MARK: The refusals

    func testSAMLSingleSignOnIsRefusedWithThePageThatAuthorizesIt() async throws {
        let fake = try fake()
        let page = "https://github.com/orgs/harbor/sso?authorization_request=MADEUP01"
        fake.on("gh \(HistoryStory.pull)", FakeGitHub.Reply(403, ["message": "Resource protected by organization SAML enforcement. You must grant your OAuth token access to this organization."],
                                                             headers: ["X-GitHub-SSO": "required; url=\(page)"]))
        let error = await refusal(try await run(fake).run(history()))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("harbor requires SAML single sign-on"), error.description)
        XCTAssertTrue(error.description.contains("Authorize it for harbor at \(page)"), error.description)
        XCTAssertFalse(fake.calls.contains { $0.tool == "curl" }, "no other reader is tried around it")
    }

    func testARateLimitSaysWhenItResets() async throws {
        let fake = try fake()
        fake.now(HistoryStory.page("\(HistoryStory.pull)/files"), FakeGitHub.Reply(403, ["message": "API rate limit exceeded for user ID 1."],
                                                                                   headers: FakeGitHub.rate(remaining: 0, reset: 1_767_225_600)))
        let error = await refusal(try await run(fake).run(history()))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertEqual(error.description, "GitHub's rate limit stopped `history` at files, page 1, read as dev-one through gh: 0 of 5000 left, resetting at 2026-01-01T00:00:00Z. Call again after that.")
    }

    func testGitHubsSideFailingIsRefused() async throws {
        let fake = try fake()
        fake.now(HistoryStory.page("\(HistoryStory.pull)/commits"), FakeGitHub.Reply(502, ["message": "Server Error"]))
        let error = await refusal(try await run(fake).run(history()))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("failed on GitHub's side (502: Server Error)"), error.description)
    }

    func testGitHubOutOfReachIsRefused() async throws {
        let fake = try fake()
        fake.on("gh \(HistoryStory.pull)", .process(CommandResult(status: 1, err: "error connecting to api.github.com\ncheck your internet connection or https://githubstatus.com\n")))
        let error = await refusal(try await run(fake).run(history()))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("GitHub is out of reach"), error.description)
    }

    func testAPageThatNeverAnswersIsEndedAtItsLimit() async throws {
        let fake = try fake()
        fake.now(HistoryStory.page("\(HistoryStory.pull)/reviews"), .hang)
        let began = Date()
        let error = await refusal(try await run(fake, call: 1).run(history()))
        XCTAssertLessThan(Date().timeIntervalSince(began), 10, "ended at its own limit, not waited out")
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("(reviews, page 1) did not answer in 1 seconds"), error.description)
    }

    func testAFetchThatNeverAnswersIsEndedAtItsLimit() async throws {
        let fake = try fake()
        fake.fetchHangs = true
        let began = Date()
        let error = await refusal(try await run(fake, fetch: 1).run(history()))
        XCTAssertLessThan(Date().timeIntervalSince(began), 10)
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("`git fetch` of refs/pull/7/head and refs/heads/main from https://github.com/harbor/tidebook.git did not answer in 1 seconds"), error.description)
        XCTAssertEqual(fetches(fake).first?.seconds, 1)
    }

    // MARK: Naming the pull request and the folder

    func testIntoIsAnAbsoluteFolderOutsideTheProjects() async throws {
        let fake = try fake()
        let project = folder.appendingPathComponent("project", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let relative = await refusal(try await run(fake).run(history(into: "records")))
        XCTAssertEqual(relative.kind, .input)
        let inside = await refusal(try await run(fake).run(history(into: project.path + "/.history", directory: project.path)))
        XCTAssertEqual(inside.kind, .call)
        XCTAssertTrue(inside.description.contains("`into` is inside the project's folder"), inside.description)
        let link = folder.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: project)
        let through = await refusal(try await run(fake).run(history(into: link.path + "/history", directory: project.path)))
        XCTAssertEqual(through.kind, .call, "inside through a symlink is inside")
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.path + "/.history"))
        XCTAssertFalse(fake.calls.contains { $0.tool == "gh" }, "refused before anything is read")
    }

    func testLeftOutIntoIsTheAgentsOwnFolderAndWithNoneItIsTheCalls() async throws {
        let fake = try fake()
        let outcome = try await run(fake).run(history(into: .some(nil)))
        XCTAssertEqual(outcome.history?.into, support.appendingPathComponent("history").path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: support.path + "/history/harbor/tidebook/pull/7/records/pull.json"))
        let error = await refusal(try await run(fake, support: .some(nil)).run(history(into: .some(nil))))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Give `into`"), error.description)
    }

    func testAPullRequestIsNamedByLinkOrByNumber() async throws {
        let fake = try fake()
        // A link of any form, its tail and fragment kept.
        let given = "<https://github.com/harbor/tidebook/pull/7/files#discussion_r101>"
        let outcome = try await run(fake).run(history(given))
        XCTAssertEqual(outcome.history?.link, HistoryLink(given: given, tail: "files", fragment: "discussion_r101"))
        // owner, name and number, with no folder read.
        let named = try await run(fake).run(GitRequest(directory: "/work/elsewhere", moment: .craft, action: .history, owner: "harbor", name: "tidebook", number: 7, into: into))
        XCTAssertEqual(named.history?.url, link)
        XCTAssertFalse(fake.calls.contains { $0.directory == "/work/elsewhere" }, "a repository named is never the folder's")
        // A bare number: the folder's GitHub remote.
        let work = folder.appendingPathComponent("work", isDirectory: true)
        try HistoryOrigin.git(["init", "-q", work.path], in: folder)
        try HistoryOrigin.git(["remote", "add", "origin", "https://github.com/harbor/tidebook.git"], in: work)
        let numbered = try await run(fake).run(history(nil, number: 7, directory: work.path))
        XCTAssertEqual(numbered.history?.url, link)
        // Two that disagree, and none.
        let both = await refusal(try await run(fake).run(GitRequest(directory: "/work/tidebook", action: .history, number: 8, url: link, into: into)))
        XCTAssertEqual(both.kind, .call)
        let neither = await refusal(try await run(fake).run(history(nil)))
        XCTAssertEqual(neither.kind, .call)
        XCTAssertTrue(neither.description.contains("Which pull request?"), neither.description)
        // GitLab, for now, is the call's to correct.
        let gitlab = await refusal(try await run(fake).run(GitRequest(directory: "/work/tidebook", action: .history, host: .gitlab, number: 7, into: into)))
        XCTAssertEqual(gitlab.kind, .call)
        XCTAssertTrue(gitlab.description.contains("GitHub pull requests only, for now"), gitlab.description)
    }

    func testItLooksInEveryPhase() async throws {
        let fake = try fake()
        for moment in [GitMoment.sourcing, .strategizing, .craft, .test] {
            let outcome = try await run(fake).run(history(moment: moment))
            XCTAssertEqual(outcome.history?.access.read, true, "\(moment)")
            XCTAssertEqual(outcome.did, [], "it changes nothing")
        }
    }

    // MARK: No token anywhere

    func testAHeldTokenIsInNoLineAnswerNoteOrFile() async throws {
        let fake = try fake(.forcePushed, visibility: "private")
        fake.on("gh \(HistoryStory.pull)", .notFound)
        let outcome = try await run(fake, token: token).run(history())
        XCTAssertEqual(outcome.history?.access.as, .token)
        XCTAssertEqual(fake.tokens, [token], "it was handed to the children that read")

        XCTAssertFalse(fake.lines.contains { $0.contains(token) }, "no command line")
        let answer = String(decoding: try JSONEncoder().encode(outcome.history), as: UTF8.self)
        XCTAssertFalse(answer.contains(token), "no answer")
        XCTAssertFalse((outcome.notes + outcome.problems.map(\.text)).contains { $0.contains(token) }, "no note")
        for name in files(under: into) {
            let bytes = try Data(contentsOf: URL(fileURLWithPath: into + "/" + name))
            XCTAssertNil(bytes.range(of: Data(token.utf8)), "no file under into: \(name)")
        }
        let config = try String(contentsOfFile: store + "/config", encoding: .utf8)
        XCTAssertFalse(config.contains("url"), "the store keeps no remote: \(config)")
        XCTAssertFalse(config.contains("helper"))
        XCTAssertFalse(config.contains("github.com"))
        // GH_TOKEN appears only as a name, on gh and git commands.
        let carried = fake.calls.filter { $0.environment?.names.contains("GH_TOKEN") == true }
        XCTAssertFalse(carried.isEmpty)
        XCTAssertEqual(Set(carried.map(\.tool)), ["gh", "git"])
        XCTAssertTrue(carried.allSatisfy { $0.environment?.withheld == $0.environment }, "kept by name alone")
        XCTAssertTrue(fake.calls.filter { $0.tool == "git" && !$0.arguments.contains("fetch") }.allSatisfy { $0.environment?.names.contains("GH_TOKEN") != true },
                      "a git command that does not fetch is given no token")
    }
}
