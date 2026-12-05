import XCTest
@testable import GitCore

/// GitLab through `glab`: the same actions, over answers written from GitLab's API documentation and `glab`'s own.
/// None of this has run against GitLab; these tests hold the commands to what the documentation gives.
final class GitLabTests: XCTestCase {
    let folder = "/work/pier"
    let full = "tidewater/pier"
    let project = "glab api projects/tidewater%2Fpier"

    func onGitLab(branch: String = "main") -> RecordedRunner {
        RecordedRunner().folder(folder, branch: branch, origin: "git@gitlab.com:tidewater/pier.git")
    }

    func signedIn(_ runner: RecordedRunner) -> RecordedRunner {
        runner.on("glab api user", out: "{\"id\":7,\"username\":\"mara\",\"name\":\"Mara Tide\"}\n")
            .on("glab api groups?min_access_level=30&per_page=100", out: "[{\"id\":3,\"full_path\":\"tidewater\"}]\n")
    }

    func testWhereAGitLabFolderStands() async throws {
        let runner = onGitLab().on(project, out: Said.project(full, visibility: "internal")).remoteHead(Sha.a, in: folder)
            .on(project + "/pipelines?sha=\(Sha.a)", out: "[" + Said.pipeline(301, status: "running") + "]\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder))
        XCTAssertEqual(outcome.host, .gitlab)
        XCTAssertEqual(outcome.remote?.visibility, .internal)
        XCTAssertEqual(outcome.remote?.defaultBranch, "main")
        XCTAssertEqual(outcome.checks, [CheckFacts(name: "pipeline #301", status: "in_progress", conclusion: nil, url: "https://gitlab.com/tidewater/pier/-/pipelines/301")])
        XCTAssertFalse(runner.ran("gh"), "a GitLab remote is asked of `glab` alone")
    }

    func testAProjectIsCreatedPrivateItsRemoteAddedAndPushed() async throws {
        let quay = "/work/quay"
        let runner = signedIn(RecordedRunner().folder(quay, origin: nil, upstream: false))
            .on("glab api projects/tidewater%2Fquay", status: 1, err: "ERROR: GET https://gitlab.com/api/v4/projects/tidewater%2Fquay: 404 {message: 404 Project Not Found}.\n")
            .on("glab api projects/tidewater%2Fquay", out: Said.project("tidewater/quay"))
            .on("glab repo create tidewater/quay", out: "✓ Created repository tidewater / quay on GitLab: https://gitlab.com/tidewater/quay\n")
            .on("glab config get git_protocol", out: "ssh\n")
            .on("git remote add").remoteHead(nil, in: quay).remoteHead(Sha.a, in: quay).on("git push")
        let outcome = try await gitRun(runner).run(GitRequest(directory: quay, action: .create, host: .gitlab, owner: "tidewater", description: "The quay's log"))
        XCTAssertTrue(runner.lines.contains("glab repo create tidewater/quay --private --skipGitInit --description The quay's log"))
        XCTAssertTrue(runner.lines.contains("git remote add origin git@gitlab.com:tidewater/quay.git"), "written the way the CLI is set to")
        XCTAssertTrue(runner.lines.contains("git push -u origin main"))
        XCTAssertEqual(outcome.did.map(\.kind), ["repository", "push"])
        XCTAssertTrue(outcome.did[0].checked.contains("glab api projects/tidewater%2Fquay"))
    }

    func testAProjectNameThatIsTakenIsRefused() async throws {
        let quay = "/work/quay"
        let runner = signedIn(RecordedRunner().folder(quay, origin: nil))
            .on("glab api projects/tidewater%2Fquay", status: 1, err: "ERROR: 404 {message: 404 Project Not Found}.\n")
            .on("glab repo create", status: 1, err: "ERROR: POST https://gitlab.com/api/v4/projects: 400 {message: {name: [has already been taken], path: [has already been taken]}}\n")
        let error = await refusal(try await gitRun(runner).run(GitRequest(directory: quay, action: .create, host: .gitlab, owner: "tidewater")))
        XCTAssertEqual(error.kind, .call)
        XCTAssertTrue(error.description.contains("GitLab already has a project of that name"))
    }

    func testAFailedPipelineComesWithTheEndOfItsJobsLog() async throws {
        let runner = onGitLab()
            .on(project + "/pipelines?per_page=10", out: "[" + Said.pipeline(302, status: "failed") + "," + Said.pipeline(301, status: "success", sha: Sha.b) + "]\n")
            .on(project + "/pipelines/302", out: Said.pipeline(302, status: "failed") + "\n")
            .on(project + "/pipelines/302/jobs?per_page=100", out: "[{\"id\":9102,\"name\":\"test\",\"stage\":\"test\",\"status\":\"failed\"},{\"id\":9101,\"name\":\"lint\",\"stage\":\"test\",\"status\":\"success\"}]\n")
            .on("glab ci trace 9102", out: "$ python -m unittest\nAssertionError: no slots\nERROR: Job failed: exit code 1\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .runs))
        XCTAssertEqual(outcome.runs?.map(\.conclusion), ["failure", "success"], "GitLab's states in the words every host's runs are said in")
        XCTAssertEqual(outcome.runs?.first?.workflow, "pipeline")
        XCTAssertTrue(runner.lines.contains("glab ci trace 9102 -R \(full)"), "the failed job's log, by the job's id")
        XCTAssertFalse(runner.ran("glab ci trace 9101"))
        XCTAssertTrue(try XCTUnwrap(outcome.log).contains("test\tAssertionError: no slots"))
        XCTAssertEqual(outcome.problems.map(\.kind), ["checks"])
        XCTAssertFalse(runner.ran("glab ci view"), "which needs a terminal")
    }

    func testAPipelinesStatesAreSaidInOneVocabulary() {
        XCTAssertEqual(GitLabClient.state("success").conclusion, "success")
        XCTAssertEqual(GitLabClient.state("failed").conclusion, "failure")
        XCTAssertEqual(GitLabClient.state("canceled").conclusion, "cancelled")
        XCTAssertEqual(GitLabClient.state("running").status, "in_progress")
        XCTAssertEqual(GitLabClient.state("pending").status, "queued")
        XCTAssertEqual(GitLabClient.state("created").status, "queued")
        XCTAssertEqual(GitLabClient.state("manual").status, "completed", "nothing more happens on its own")
        XCTAssertEqual(GitLabClient.encoded("tidewater/charts/pier"), "tidewater%2Fcharts%2Fpier")
    }

    func testAMergeRequestIsOpenedAndReadBack() async throws {
        let mr = "{\"iid\":4,\"title\":\"Book the slots\",\"state\":\"opened\",\"source_branch\":\"slots\",\"target_branch\":\"main\",\"web_url\":\"https://gitlab.com/tidewater/pier/-/merge_requests/4\",\"draft\":false,\"description\":\"Books them.\"}\n"
        let runner = onGitLab(branch: "slots").on(project, out: Said.project(full))
            .on(project + "/merge_requests?state=opened&per_page=10&source_branch=slots", out: "[]\n")
            .remoteHead(Sha.a, branch: "slots", in: folder)
            .on("glab mr create", out: "Creating merge request for slots into main in tidewater/pier\n\n!4 Book the slots (slots)\n https://gitlab.com/tidewater/pier/-/merge_requests/4\n")
            .on(project + "/merge_requests/4", out: mr)
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .pr, title: "Book the slots", body: "Books them."))
        XCTAssertEqual(runner.calls.first { $0.arguments.prefix(2) == ["mr", "create"] }?.arguments,
                       ["mr", "create", "-R", full, "--source-branch", "slots", "--target-branch", "main", "--title", "Book the slots", "--description", "Books them.", "--yes"])
        XCTAssertEqual(outcome.pull?.number, 4)
        XCTAssertEqual(outcome.pull?.state, "open")
        XCTAssertTrue(outcome.notes[0].contains("Opened merge request 4"))
        XCTAssertFalse(runner.ran("glab mr merge"))
    }

    func testAReleaseIsMadeThroughGlabAndReadBack() async throws {
        let release = "{\"tag_name\":\"v1.1.0\",\"name\":\"Slots\",\"description\":\"- Books slots.\",\"released_at\":\"2026-12-01T09:00:00Z\",\"_links\":{\"self\":\"https://gitlab.com/tidewater/pier/-/releases/v1.1.0\"},\"assets\":{\"links\":[]}}\n"
        let runner = onGitLab().tags([("v1.0.0", Sha.b, false)], in: folder).remoteTag("v1.1.0", Sha.a, annotated: false, in: folder)
            .on(project + "/releases/v1.1.0", status: 1, err: "ERROR: 404 {message: 404 Not Found}.\n")
            .on(project + "/releases/v1.1.0", out: release)
            .on("glab release create v1.1.0")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .release, tag: "v1.1.0", title: "Slots", body: "- Books slots."))
        XCTAssertTrue(runner.lines.contains("glab release create v1.1.0 -R \(full) --name Slots --notes - Books slots."))
        XCTAssertEqual(outcome.did.map(\.state), [.created])
        XCTAssertEqual(outcome.release?.name, "Slots")
    }

    func testVariableNamesAreAskedForByNameSoNoValueLeavesTheServer() async throws {
        let runner = onGitLab().on("glab api graphql", out: "{\"data\":{\"project\":{\"ciVariables\":{\"nodes\":[{\"key\":\"DEPLOY_HOST\"}]}}}}\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .secrets))
        XCTAssertEqual(outcome.secrets, ["DEPLOY_HOST"])
        let asked = try XCTUnwrap(runner.calls.first { $0.tool == "glab" })
        XCTAssertEqual(asked.arguments, ["api", "graphql", "-f", "query=query { project(fullPath: \"tidewater/pier\") { ciVariables { nodes { key } } } }"])
        XCTAssertFalse(runner.lines.contains { $0.contains("/variables") || $0.contains("variable list") || $0.contains("value") }, "the list that answers values is never asked")
    }

    func testVisibilityIsSetOnThePersonsWordThroughTheAPI() async throws {
        // Read once by the call that is refused, then before and after the change.
        let runner = onGitLab().on(project, out: Said.project(full)).on(project, out: Said.project(full)).on(project, out: Said.project(full, visibility: "internal"))
            .on("glab api -X PUT projects/tidewater%2Fpier")
        let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "open it up to the company", directory: folder, action: .visibility, visibility: .internal)))
        XCTAssertEqual(error.kind, .call)
        let outcome = try await gitRun(runner).run(GitRequest(ask: "make it internal", directory: folder, action: .visibility, visibility: .internal))
        XCTAssertTrue(runner.lines.contains("glab api -X PUT projects/tidewater%2Fpier -f visibility=internal"))
        XCTAssertEqual(outcome.did.map(\.state), [.updated])
    }

    func testAPersonsProjectsAndAGroupsAreListedByTheirOwnRoutes() async throws {
        let runner = signedIn(RecordedRunner())
            .on("glab api groups/tidewater/projects?per_page=20&order_by=last_activity_at", out: "[" + Said.project(full) + "]\n")
            .on("glab api users/mara/projects?per_page=20&order_by=last_activity_at", out: "[]\n")
        var outcome = try await gitRun(runner).run(GitRequest(action: .list, host: .gitlab, owner: "tidewater"))
        XCTAssertEqual(outcome.repositories?.map(\.repository), [full])
        outcome = try await gitRun(runner).run(GitRequest(action: .list, host: .gitlab))
        XCTAssertEqual(outcome.repositories, [])
        XCTAssertTrue(runner.ran("glab api users/mara/projects?per_page=20&order_by=last_activity_at"))
    }

    func testAPipelineIsStartedAndItsIdReadFromWhatGlabSays() async throws {
        let runner = onGitLab()
            .on(project + "/pipelines?per_page=1", out: "[" + Said.pipeline(302, status: "success") + "]\n")
            .on("glab ci run", out: "Created pipeline (id: 303), status: created, ref: main, weburl: https://gitlab.com/tidewater/pier/-/pipelines/303\n")
            .on(project + "/pipelines/303", out: Said.pipeline(303, status: "created") + "\n")
            .on(project + "/pipelines/303/jobs?per_page=100", out: "[]\n")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .workflow))
        XCTAssertTrue(runner.lines.contains("glab ci run -b main -R \(full)"))
        XCTAssertEqual(outcome.run?.id, 303)
        XCTAssertEqual(outcome.did, [Did(kind: "run", name: "pipeline", state: .created, checked: "`glab` read run 303 back: queued, on main")])
    }

    func testTopicsAreSetWholeAndAHomepageIsSaidNotToExist() async throws {
        let after = Said.project(full).replacingOccurrences(of: "\"topics\":[]", with: "\"topics\":[\"pier\",\"booking\"]")
        let runner = onGitLab().on(project, out: Said.project(full)).on(project, out: after).on("glab api -X PUT projects/tidewater%2Fpier")
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, action: .settings, topics: ["pier", "booking"], homepage: "https://example.invalid/pier"))
        XCTAssertTrue(runner.lines.contains("glab api -X PUT projects/tidewater%2Fpier -f topics=pier,booking"))
        XCTAssertEqual(outcome.problems.map(\.kind), ["settings"])
        XCTAssertTrue(outcome.problems[0].text.contains("GitLab keeps no homepage"))
        XCTAssertTrue(outcome.did[0].checked.contains("answered the new topics"))
    }

    func testAFileIsReadAtTheDefaultBranchAndAFolderListed() async throws {
        let text = "SLOTS = 0\n"
        let runner = RecordedRunner().on(project, out: Said.project(full))
            .on(project + "/repository/files/pier%2Fbook.py?ref=main", out: "{\"file_name\":\"book.py\",\"file_path\":\"pier/book.py\",\"size\":\(text.utf8.count),\"encoding\":\"base64\",\"content\":\"\(Data(text.utf8).base64EncodedString())\"}\n")
            .on(project + "/repository/files/pier?ref=main", status: 1, err: "ERROR: 404 {message: 404 File Not Found}.\n")
            .on(project + "/repository/tree?per_page=100&ref=main&path=pier", out: "[{\"name\":\"book.py\",\"type\":\"blob\"},{\"name\":\"data\",\"type\":\"tree\"}]\n")
        var outcome = try await gitRun(runner).run(GitRequest(action: .show, host: .gitlab, name: full, path: "pier/book.py"))
        XCTAssertEqual(outcome.file?.text, text)
        outcome = try await gitRun(runner).run(GitRequest(action: .show, host: .gitlab, name: full, path: "pier"))
        XCTAssertEqual(outcome.file?.entries, ["book.py", "data/"])
    }
}
