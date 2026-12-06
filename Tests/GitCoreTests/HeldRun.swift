import Foundation
import XCTest
@testable import GitCore

/// A run whose every outcome is held, as the agent's host holds its answer, to what its action declares: the action
/// the call asked for (or its moment's), every part the action always gives, no part it does not, and only the kinds
/// it makes. So each test of the suite that is answered also tests the declaration.
struct HeldRun {
    let base: GitRun

    init(_ base: GitRun) { self.base = base }

    func run(_ request: GitRequest, file: StaticString = #filePath, line: UInt = #line) async throws -> GitOutcome {
        let outcome = try await base.run(request)
        for problem in Self.problems(outcome, asked: request) { XCTFail(problem, file: file, line: line) }
        return outcome
    }

    /// Every way `outcome` breaks what its action declares; empty when it keeps it.
    static func problems(_ outcome: GitOutcome, asked request: GitRequest) -> [String] {
        let bare = request.moment?.bare ?? .status
        let name = request.action?.rawValue ?? bare.rawValue
        guard outcome.action == name else { return ["the call does `\(name)`, and the outcome says `\(outcome.action)`"] }
        let gives = request.action?.gives ?? bare.gives
        let mayGive = request.action?.mayGive ?? bare.mayGive
        let makes = (request.action ?? bare.action)?.makes ?? []
        let keys = outcome.keys
        var problems = gives.filter { !keys.contains($0) }.map { "`\(name)` gives `\($0.rawValue)`, and the outcome carries none" }
        problems += keys.filter { !gives.contains($0) && !mayGive.contains($0) }.map { "`\($0.rawValue)` is not a part `\(name)` gives" }
        problems += (outcome.did.map(\.kind) + outcome.expected.map(\.kind)).filter { !makes.contains($0) }
            .map { "`\(name)` made or wanted a `\($0)`, and it makes \(makes.isEmpty ? "nothing" : makes.joined(separator: ", "))" }
        return problems
    }
}
