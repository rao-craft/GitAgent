import XCTest
@testable import GitCore

/// The actions that look: owners, list, show, secrets. Each reads through the CLI and changes nothing.
final class LookTests: XCTestCase {
    let folder = "/work/tidegauge"

    func testOwnersSaysWhoIsSignedInOnEachHost() async throws {
        let runner = RecordedRunner().signedIn()
            .on("glab api user", out: "{\"id\":7,\"username\":\"mara\",\"name\":\"Mara Tide\"}\n")
            .on("glab api groups?min_access_level=30&per_page=100", out: "[{\"id\":3,\"full_path\":\"tidewater\"}]\n")
        let outcome = try await gitRun(runner).run(GitRequest(action: .owners))
        XCTAssertEqual(outcome.owners?.map(\.host), [.github, .gitlab])
        XCTAssertEqual(outcome.owners?[0].all, ["mara", "tidewater", "quill-press"])
        XCTAssertEqual(outcome.owners?[1].orgs, ["tidewater"])
        XCTAssertFalse(runner.lines.contains { $0.contains("auth token") || $0.contains("auth status") }, "who is signed in is asked of the host, and no token is read")
    }

    func testAHostWhoseCLIIsMissingIsAFactWithItsFix() async throws {
        let runner = RecordedRunner().signedIn().on("glab", status: 127, ending: .missing)
        let outcome = try await gitRun(runner).run(GitRequest(action: .owners))
        XCTAssertEqual(outcome.owners?.map(\.signedIn), [true, false])
        XCTAssertTrue(try XCTUnwrap(outcome.owners?[1].note).contains("brew install glab"))
        // Asked of that host alone, it is the refusal.
        let error = await refusal(try await gitRun(runner).run(GitRequest(action: .owners, host: .gitlab)))
        XCTAssertEqual(error.kind, .device)
    }

    func testNoHostSignedInIsRefused() async throws {
        let runner = RecordedRunner().on("gh", status: 4, err: Said.signedOut).on("glab", status: 127, ending: .missing)
        let error = await refusal(try await gitRun(runner).run(GitRequest(action: .owners)))
        XCTAssertEqual(error.kind, .reach)
        XCTAssertTrue(error.description.contains("gh auth login"))
    }

    func testAnOwnersRepositoriesAreListed() async throws {
        let runner = RecordedRunner().on("gh repo list tidewater", out: "[" + [
            "{\"nameWithOwner\":\"tidewater/tidegauge\",\"visibility\":\"PRIVATE\",\"description\":\"Reads the tide\",\"pushedAt\":\"2026-12-01T09:00:00Z\",\"isArchived\":false,\"isFork\":false}",
            "{\"nameWithOwner\":\"tidewater/harbor-notes\",\"visibility\":\"PUBLIC\",\"description\":\"\",\"pushedAt\":\"2026-11-01T09:00:00Z\",\"isArchived\":false,\"isFork\":false}",
        ].joined(separator: ",") + "]\n")
        let outcome = try await gitRun(runner).run(GitRequest(action: .list, owner: "tidewater"))
        XCTAssertTrue(runner.lines.contains("gh repo list tidewater --limit 20 --json nameWithOwner,visibility,description,pushedAt,isArchived,isFork"))
        XCTAssertEqual(outcome.repositories?.map(\.repository), ["tidewater/tidegauge", "tidewater/harbor-notes"])
        XCTAssertEqual(outcome.repositories?.map(\.visibility), [.private, .public])
        XCTAssertNil(outcome.repositories?[1].description, "an empty description is none")
    }

    func testWithNoOwnerTheFoldersOwnerOrTheLoginIsListed() async throws {
        var runner = RecordedRunner().folder().on("gh repo list tidewater", out: "[]\n")
        var outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .list))
        XCTAssertTrue(outcome.notes[0].hasPrefix("tidewater on GitHub: 0 repositories"))
        runner = RecordedRunner().signedIn().on("gh repo list mara", out: "[]\n")
        outcome = try await gitRun(runner).run(GitRequest(action: .list, limit: 500))
        XCTAssertTrue(runner.lines.contains { $0.hasPrefix("gh repo list mara --limit 100 ") }, "never more than 100")
    }

    func testWithNoOwnerOrRemoteTheFoldersBesideItNameWhoseRepositoriesAreListed() async throws {
        let parent = try scratch("list")
        defer { try? FileManager.default.removeItem(at: parent) }
        try sibling("tidegauge", origin: "git@github.com:tidewater/tidegauge.git", under: parent)
        try sibling("harbor-notes", origin: "https://github.com/tidewater/harbor-notes.git", under: parent)
        let folder = parent.appendingPathComponent("tidelib")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let runner = RecordedRunner().signedIn("mara", orgs: ["tidewater"]).folder(folder.path, origin: nil, upstream: false)
            .on("gh repo list tidewater", out: "[]\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder.path, action: .list))
        XCTAssertTrue(runner.lines.contains { $0.hasPrefix("gh repo list tidewater ") }, "the owner the folders beside it use, not the login's")
        XCTAssertFalse(runner.lines.contains { $0.hasPrefix("gh repo list mara") })
        XCTAssertTrue(outcome.notes.contains("tidewater: the 2 repositories beside this folder are all under tidewater (GitHub); signed in as mara."))
    }

    func testPullsReleasesWorkflowsAndTagsAreListed() async throws {
        let runner = RecordedRunner().folder()
            .on("gh pr list -R tidewater/tidegauge", out: "[" + Said.pull(1, title: "Harmonic fit", head: "harmonics") + "]\n")
            .on("gh release list -R tidewater/tidegauge", out: "[{\"tagName\":\"v0.2.0\",\"name\":\"v0.2.0\",\"isLatest\":true,\"isDraft\":false,\"isPrerelease\":false,\"publishedAt\":\"2026-11-20T09:00:00Z\"}]\n")
            .on("gh workflow list -R tidewater/tidegauge", out: "[{\"name\":\"CI\",\"state\":\"active\",\"id\":11,\"path\":\".github/workflows/ci.yml\"},{\"name\":\"Listing\",\"state\":\"active\",\"id\":12,\"path\":\".github/workflows/listing.yml\"}]\n")
            .tags([("v0.1.0", Sha.c, true), ("v0.2.0", Sha.b, true)])
        var outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .list, what: .pulls))
        XCTAssertEqual(outcome.pulls?.map(\.head), ["harmonics"])
        XCTAssertEqual(outcome.pulls?.first?.state, "open")
        outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .list, what: .releases))
        XCTAssertEqual(outcome.releases?.first?.latest, true)
        outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .list, what: .workflows))
        XCTAssertEqual(outcome.workflows?.map(\.name), ["CI", "Listing"])
        XCTAssertEqual(outcome.notes, ["tidewater/tidegauge: CI (ci.yml), Listing (listing.yml)."])
        outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .list, what: .tags))
        XCTAssertEqual(outcome.tags?.map(\.name), ["v0.1.0", "v0.2.0"])
        XCTAssertEqual(outcome.tags?.map(\.remote), [Sha.c, Sha.b], "each says where it is on the remote")
        XCTAssertEqual(outcome.convention?.next.first, "v0.2.1")
    }

    func testATagOnlyTheRemoteHasIsListed() async throws {
        let runner = RecordedRunner().folder().tags([("v0.1.0", Sha.c, true)])
            .now("git ls-remote origin refs/tags/*", in: folder, out: RecordedRunner.listed("v0.1.0", Sha.c, annotated: true) + RecordedRunner.listed("v0.2.0", Sha.b, annotated: true))
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .list, what: .tags))
        XCTAssertEqual(outcome.tags?.map(\.name), ["v0.1.0", "v0.2.0"])
        XCTAssertNil(outcome.tags?[1].commit, "the folder does not have it")
        XCTAssertEqual(outcome.tags?[1].remote, Sha.b)
    }

    func testShowReadsARepositoryAPullRequestAReleaseACommitAndAFile() async throws {
        let text = "def level(reading):\n    return reading * 0.1\n"
        let encoded = Data(text.utf8).base64EncodedString()
        let runner = RecordedRunner()
            .github("tidewater/tidegauge", Said.repo("tidewater/tidegauge", description: "Reads the tide", topics: ["tides", "python"], homepage: "https://example.invalid/tide"))
            .on("gh pr view 1 -R tidewater/tidegauge", out: Said.pull(1, title: "Harmonic fit", head: "harmonics", body: "Fits the harmonics."))
            .on("gh release view v0.2.0 -R tidewater/tidegauge", out: Said.release("v0.2.0", assets: [("tidegauge-0.2.0.tar.gz", 512)]))
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)", out: "{\"sha\":\"\(Sha.a)\",\"commit\":{\"message\":\"Scale the reading\\n\\nBy a tenth.\",\"author\":{\"name\":\"Mara Tide\",\"date\":\"2026-12-01T09:00:00Z\"}},\"files\":[{\"filename\":\"tidegauge/gauge.py\"}]}\n")
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)/check-runs", out: Said.checks(("build", "completed", "success")))
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)/status", out: Said.noStatuses)
            .on("gh api repos/tidewater/tidegauge/contents/tidegauge/gauge.py?ref=harmonics", out: "{\"name\":\"gauge.py\",\"path\":\"tidegauge/gauge.py\",\"size\":\(text.utf8.count),\"type\":\"file\",\"encoding\":\"base64\",\"content\":\"\(encoded)\\n\"}\n")
            .on("gh api repos/tidewater/tidegauge/contents/tidegauge", out: "[{\"name\":\"__init__.py\",\"type\":\"file\"},{\"name\":\"gauge.py\",\"type\":\"file\"},{\"name\":\"data\",\"type\":\"dir\"}]\n")
        let run = gitRun(runner)
        var outcome = try await run.run(GitRequest(action: .show, name: "tidewater/tidegauge"))
        XCTAssertEqual(outcome.remote?.topics, ["tides", "python"])
        XCTAssertEqual(outcome.remote?.homepage, "https://example.invalid/tide")
        XCTAssertEqual(outcome.remote?.defaultBranch, "main")
        outcome = try await run.run(GitRequest(action: .show, name: "tidewater/tidegauge", number: 1))
        XCTAssertEqual(outcome.pull?.body, "Fits the harmonics.")
        XCTAssertEqual(outcome.pull?.commit, Sha.a, "the head commit the host has for it")
        XCTAssertEqual(outcome.pull?.commits, 2)
        XCTAssertTrue(runner.lines.contains("gh pr view 1 -R tidewater/tidegauge --json number,title,state,headRefName,baseRefName,url,isDraft,body,files,headRefOid,commits"))
        outcome = try await run.run(GitRequest(action: .show, name: "tidewater/tidegauge", tag: "v0.2.0"))
        XCTAssertEqual(outcome.release?.assets, [ReleaseFacts.Asset(name: "tidegauge-0.2.0.tar.gz", size: 512)])
        outcome = try await run.run(GitRequest(action: .show, name: "tidewater/tidegauge", commit: Sha.a))
        XCTAssertEqual(outcome.commit?.subject, "Scale the reading", "the first line of the message")
        XCTAssertEqual(outcome.commit?.files, ["tidegauge/gauge.py"])
        XCTAssertEqual(outcome.checks?.map(\.name), ["build"])
        outcome = try await run.run(GitRequest(action: .show, name: "tidewater/tidegauge", branch: "harmonics", path: "tidegauge/gauge.py"))
        XCTAssertEqual(outcome.file?.text, text)
        XCTAssertEqual(outcome.file?.kind, "file")
        outcome = try await run.run(GitRequest(action: .show, name: "tidewater/tidegauge", path: "/tidegauge/"))
        XCTAssertEqual(outcome.file?.entries, ["__init__.py", "gauge.py", "data/"])
        XCTAssertFalse(runner.ran("git"), "read from the host: nothing is cloned or fetched")
    }

    func testALongFileIsCutAndSaysSo() {
        let fitted = GitHubClient.fitted(String(repeating: "x", count: FileFacts.limit + 10), path: "big.txt", ref: nil, size: nil)
        XCTAssertEqual(fitted.text?.count, FileFacts.limit)
        XCTAssertEqual(fitted.cut, true)
    }

    func testWhatIsNotThereIsRefusedWithWhereToLook() async throws {
        let runner = RecordedRunner().github("tidewater/nothing", nil)
            .on("gh release view v9 -R tidewater/tidegauge", status: 1, err: "release not found\n")
            .on("gh api repos/tidewater/tidegauge/contents/nothing.md", status: 1, out: "{\"message\":\"Not Found\",\"status\":\"404\"}\n", err: "gh: Not Found (HTTP 404)\n")
        var error = await refusal(try await gitRun(runner).run(GitRequest(action: .show, name: "tidewater/nothing")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("GitHub has no repository tidewater/nothing"))
        error = await refusal(try await gitRun(runner).run(GitRequest(action: .show, name: "tidewater/tidegauge", tag: "v9")))
        XCTAssertTrue(error.description.contains("has no release for the tag v9"))
        error = await refusal(try await gitRun(runner).run(GitRequest(action: .show, name: "tidewater/tidegauge", path: "nothing.md")))
        XCTAssertTrue(error.description.contains("has no nothing.md"))
    }

    func testSecretsAreNamesOnly() async throws {
        let runner = RecordedRunner().folder()
            .on("gh secret list -R tidewater/tidegauge", out: "[{\"name\":\"PYPI_TOKEN\"},{\"name\":\"DOCS_DEPLOY_KEY\"}]\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .secrets))
        XCTAssertTrue(runner.lines.contains("gh secret list -R tidewater/tidegauge --json name"), "only the name is asked for")
        XCTAssertEqual(outcome.secrets, ["PYPI_TOKEN", "DOCS_DEPLOY_KEY"])
        XCTAssertTrue(outcome.notes[0].contains("Names only: a value is never read"))
        XCTAssertFalse(runner.ran("gh secret set"))
    }

    func testWhichRepositoryIsAskedWhenNothingSays() async throws {
        var error = await refusal(try await gitRun(RecordedRunner()).run(GitRequest(action: .show)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Which repository?"))
        error = await refusal(try await gitRun(RecordedRunner()).run(GitRequest(action: .show, name: "tidegauge")))
        XCTAssertTrue(error.description.contains("Whose repository is tidegauge?"))
        error = await refusal(try await gitRun(RecordedRunner().folder()).run(GitRequest(directory: folder, action: .show, owner: "quill-press")))
        XCTAssertTrue(error.description.contains("Which repository of quill-press?"))
        // A name alone is the folder's owner's.
        let runner = RecordedRunner().folder().github("tidewater/harbor-notes", Said.repo("tidewater/harbor-notes", visibility: "PUBLIC"))
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .show, name: "harbor-notes"))
        XCTAssertEqual(outcome.repository, "tidewater/harbor-notes")
    }

    func testTagsNeedAFolder() async throws {
        let error = await refusal(try await gitRun(RecordedRunner()).run(GitRequest(action: .list, what: .tags)))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("Tags are read from the project's folder"))
    }
}
