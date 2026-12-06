import XCTest
@testable import GitCore

/// A call with no action does what the moment needs, and a call that would change something is refused while
/// nothing may change.
final class MomentTests: XCTestCase {
    let folder = "/work/tidegauge"

    func recorded() -> RecordedRunner {
        RecordedRunner().folder().remoteHead(Sha.a)
            .github("tidewater/tidegauge", Said.repo("tidewater/tidegauge"))
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)/check-runs", out: Said.checks(("build", "completed", "success")))
            .on("gh api repos/tidewater/tidegauge/commits/\(Sha.a)/status", out: Said.noStatuses)
            .on("git for-each-ref refs/tags", out: "")
            .on("gh run list -R tidewater/tidegauge", out: Said.runs(Said.run(71)))
    }

    func testSourcingSaysWhereTheFolderStands() async throws {
        let runner = recorded()
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, moment: .sourcing))
        XCTAssertEqual(outcome.action, "status")
        XCTAssertEqual(outcome.repository, "tidewater/tidegauge")
        XCTAssertEqual(outcome.remote?.visibility, .private)
        XCTAssertEqual(outcome.folder?.branch, "main")
        XCTAssertEqual(outcome.folder?.inStep, true)
        XCTAssertEqual(outcome.checks?.map(\.conclusion), ["success"])
        XCTAssertFalse(runner.ran("git fetch"), "nothing is fetched to look")
        XCTAssertFalse(runner.ran("git push"))
    }

    func testCraftAndNoPhaseAnswerTheSame() async throws {
        for moment in [GitMoment.craft, nil] {
            let outcome = try await gitRun(recorded()).run(GitRequest(directory: folder, moment: moment))
            XCTAssertEqual(outcome.action, "status")
        }
    }

    func testStrategizingSaysTheRouteAPlanNeeds() async throws {
        let outcome = try await gitRun(recorded()).run(GitRequest(directory: folder, moment: .strategizing))
        XCTAssertEqual(outcome.action, "route")
        let route = try XCTUnwrap(outcome.route)
        XCTAssertEqual(route.owner, "tidewater")
        XCTAssertEqual(route.name, "tidegauge")
        XCTAssertTrue(route.why.contains("the folder's own remote"))
        XCTAssertTrue(route.exists)
        XCTAssertEqual(route.visibility, .private)
        XCTAssertEqual(route.needsWord.count, 4, "what only the person can ask for")
        XCTAssertTrue(route.conventions.contains { $0.contains("A push goes to main") })
    }

    func testTestReadsBackWhatWasPushedAndItsRuns() async throws {
        let runner = recorded()
        let outcome = try await gitRun(runner).run(GitRequest(directory: folder, moment: .test))
        XCTAssertEqual(outcome.action, "verify")
        XCTAssertTrue(outcome.notes.contains { $0.contains("What was pushed is what is here") })
        XCTAssertEqual(outcome.runs?.map(\.conclusion), ["success"])
        XCTAssertTrue(runner.ran("gh run list -R tidewater/tidegauge --limit 20 --json databaseId,workflowName,displayTitle,status,conclusion,headBranch,headSha,event,createdAt,url --commit \(Sha.a)"))
        XCTAssertTrue(outcome.problems.isEmpty)
    }

    func testAnActingCallIsRefusedWhileNothingMayChange() async throws {
        for moment in [GitMoment.sourcing, .strategizing] {
            for action in GitAction.allCases where action.acts {
                let runner = recorded()
                let error = await refusal(try await gitRun(runner).run(GitRequest(ask: "force delete rename public", directory: folder, moment: moment, action: action)))
                XCTAssertEqual(error.kind, .call, "\(action) in \(moment)")
                XCTAssertTrue(error.description.contains("nothing changes while a turn is \(moment.rawValue)"))
                XCTAssertTrue(error.description.contains("Put it in the plan as a step"), "the fix names the plan step")
                XCTAssertTrue(runner.lines.isEmpty, "refused before anything runs")
            }
        }
    }

    func testALookingCallIsAnsweredInEveryMoment() async throws {
        for moment in GitMoment.allCases {
            let outcome = try await gitRun(recorded()).run(GitRequest(directory: folder, moment: moment, action: .show))
            XCTAssertEqual(outcome.remote?.repository, "tidewater/tidegauge", "\(moment)")
        }
    }

    func testTheActionsThatActAreTheOnesThatChangeSomething() {
        XCTAssertEqual(GitAction.allCases.filter { !$0.acts }.map(\.rawValue), ["status", "owners", "list", "show", "runs", "secrets", "history"])
        XCTAssertEqual(GitAction.allCases.filter(\.acts).map(\.rawValue), ["create", "push", "tag", "release", "pr", "workflow", "settings", "mirror", "setup", "login", "visibility", "rename", "delete"])
        XCTAssertEqual(GitMoment.allCases.filter(\.changes), [.craft, .test])
    }
}
