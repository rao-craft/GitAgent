import Foundation
import XCTest
@testable import GitCore

/// A pull request's link, read by the one grammar `history` and prreview share: every row of the table both suites hold
/// their parsers to (`Fixtures/links.json`), each accepted form with its owner, name, number, tail and fragment, each
/// refused form with its kind.
final class PullLinkTests: XCTestCase {
    struct Table: Decodable {
        struct Accepted: Decodable {
            var given: String
            var owner: String
            var name: String
            var number: Int
            var tail: String?
            var fragment: String?
        }

        struct Refused: Decodable {
            var given: String
            var kind: String
            var why: String
        }

        var accepted: [Accepted]
        var refused: [Refused]
    }

    static let table = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/links.json")

    func read() throws -> Table { try JSONDecoder().decode(Table.self, from: Data(contentsOf: Self.table)) }

    func testEveryAcceptedFormNamesItsPullRequest() throws {
        let table = try read()
        XCTAssertEqual(table.accepted.count, 16)
        for row in table.accepted {
            let link = try PullLink.read(row.given)
            XCTAssertEqual(link, PullLink(owner: row.owner, name: row.name, number: row.number, tail: row.tail, fragment: row.fragment, given: row.given), row.given)
            XCTAssertEqual(link.url, "https://github.com/\(row.owner)/\(row.name)/pull/\(row.number)", row.given)
        }
    }

    func testEveryRefusedFormIsRefusedWithItsKind() throws {
        let table = try read()
        XCTAssertEqual(table.refused.count, 10)
        for row in table.refused {
            do {
                let link = try PullLink.read(row.given)
                XCTFail("\(row.given) read as \(link.said), and it is refused: \(row.why)")
            } catch let error as GitError {
                XCTAssertEqual(error.kind.rawValue, row.kind, "\(row.given): \(error.description)")
                XCTAssertTrue(error.description.hasPrefix("`url`"), "a refusal names the field: \(error.description)")
            }
        }
    }

    func testTheAPIsLinkNamesThePageToGiveInstead() {
        XCTAssertThrowsError(try PullLink.read("https://api.github.com/repos/harbor/tidebook/pulls/7")) { error in
            XCTAssertTrue((error as? GitError)?.description.contains("`https://github.com/harbor/tidebook/pull/7`") == true, "\(error)")
        }
    }
}
