import Foundation

/// One `history` read once a reader could read the pull request: GitHub's records read page by page through the one
/// door (`HistoryHTTP`) and written as they come (`HistoryRecords`), each said in the manifest with its count, its
/// pages and whether it is whole; what could not be read; and where GitHub's rate limits stood after the last response
/// of each kind.
///
/// PIN: EVERY PAGE, ONE PROCESS EACH. REST lists are read `per_page=100&page=k` from 1 until a page holds fewer than
/// 100 items; GraphQL connections `first: 100` until `hasNextPage` is false. Nothing stops a list short: a list GitHub
/// caps (250 commits, 3,000 files) is said with its `cap`, and `complete` false.
struct HistoryRead {
    let http: HistoryHTTP
    let reader: HistoryReader
    let ref: RepoRef
    let number: Int
    let records: HistoryRecords
    var written: [HistoryRecord] = []
    var unread: [HistoryUnread] = []
    var rate = HistoryRate()

    static let page = 100
    var repository: String { "repos/\(ref.full)" }

    init(http: HistoryHTTP, reader: HistoryReader, ref: RepoRef, number: Int, records: HistoryRecords) {
        self.http = http; self.reader = reader; self.ref = ref; self.number = number; self.records = records
    }

    // MARK: REST

    /// One REST page through the door, its rate headers kept.
    mutating func get(_ route: String, what: HistoryRecordName, page: Int = 1, accept: Set<Int> = []) async throws -> HistoryAnswer {
        let answer = try await http.get(route, as: reader, what: what.rawValue, page: page, accept: accept)
        noteRate(answer)
        return answer
    }

    mutating func noteRate(_ answer: HistoryAnswer) {
        guard let limit = answer.headers["x-ratelimit-limit"].flatMap(Int.init), let remaining = answer.headers["x-ratelimit-remaining"].flatMap(Int.init),
              let reset = answer.headers["x-ratelimit-reset"].flatMap(Double.init) else { return }
        rate.core = HistoryRateBucket(limit: limit, remaining: remaining, reset: HistoryHTTP.iso(reset))
    }

    /// Writes a record GitHub answered in one piece (`pull.json`).
    mutating func one(_ name: HistoryRecordName, _ value: Any) throws {
        written.append(HistoryRecord(name: name, path: try records.write(name, value), source: name.source, count: 1, pages: 1, complete: true))
    }

    /// A REST list, every page, written; answers its items.
    @discardableResult
    mutating func list(_ name: HistoryRecordName, route: String, total: Int? = nil, cap: Int? = nil) async throws -> [Any] {
        var items: [Any] = []
        var page = 0
        while true {
            page += 1
            let answer = try await get(Self.paged(route, page: page), what: name, page: page)
            guard let got = answer.json as? [Any] else {
                throw GitError.reach("GitHub answered \(name.rawValue), page \(page), with no list (\(answer.message)). Try again later.")
            }
            items += got
            if got.count < Self.page { break }
        }
        let capped = cap.flatMap { items.count >= $0 ? $0 : nil }
        let complete = capped == nil && (total == nil || total == items.count)
        written.append(HistoryRecord(name: name, path: try records.write(name, items), source: .rest, count: items.count, pages: page,
                                     complete: complete, total: total, cap: capped))
        return items
    }

    static func paged(_ route: String, page: Int) -> String {
        route + (route.contains("?") ? "&" : "?") + "per_page=\(Self.page)&page=\(page)"
    }

    // MARK: GraphQL

    /// One GraphQL query through the door, its `rateLimit` kept.
    mutating func query(_ text: String, variables: [String], what: HistoryRecordName, page: Int) async throws -> [String: Any] {
        var arguments = ["-f", "query=" + text]
        arguments += variables
        let answer = try await http.query(arguments, as: reader, what: what.rawValue, page: page)
        let object = answer.json as? [String: Any] ?? [:]
        if let limits = (object["data"] as? [String: Any])?["rateLimit"] as? [String: Any], let limit = Read(limits)["limit"].int,
           let remaining = Read(limits)["remaining"].int, let reset = Read(limits)["resetAt"].string {
            rate.graphql = HistoryRateBucket(limit: limit, remaining: remaining, reset: reset, cost: Read(limits)["cost"].int)
        }
        return object
    }

    /// A connection of the pull request (`timelineItems`, `reviewThreads`, `userContentEdits`), every page: the object
    /// that holds it on the first page, every node, and the count GitHub says it has. Nil when GitHub answered no pull
    /// request for it, which is said in `unread`.
    mutating func connection(_ name: HistoryRecordName, query text: String, key: String) async throws -> (holder: [String: Any], nodes: [Any], total: Int?, pages: Int)? {
        var nodes: [Any] = []
        var holder: [String: Any]?
        var total: Int?
        var after: String?
        var page = 0
        while true {
            page += 1
            var variables = ["-f", "owner=\(ref.owner)", "-f", "name=\(ref.name)", "-F", "number=\(number)"]
            if let after { variables += ["-f", "after=\(after)"] }
            let object = try await query(text, variables: variables, what: name, page: page)
            guard let pull = Read(object)["data"]["repository"]["pullRequest"].raw as? [String: Any], let connection = pull[key] as? [String: Any] else {
                unread.append(HistoryUnread(record: name, why: .notFound, said: Self.errors(object)))
                return nil
            }
            if holder == nil { holder = pull }
            total = total ?? Read(connection)["totalCount"].int
            nodes += connection["nodes"] as? [Any] ?? []
            let info = Read(connection)["pageInfo"]
            guard info["hasNextPage"].bool == true, let cursor = info["endCursor"].string else { break }
            after = cursor
        }
        return (holder ?? [:], nodes, total, page)
    }

    /// The pull request's own record with its body's every revision (`header.json`).
    mutating func header() async throws {
        guard let read = try await connection(.header, query: HistoryQueries.header, key: "userContentEdits") else { return }
        var holder = read.holder
        holder["userContentEdits"] = ["totalCount": read.total ?? read.nodes.count, "nodes": read.nodes]
        written.append(HistoryRecord(name: .header, path: try records.write(.header, holder), source: .graphql, count: read.nodes.count, pages: read.pages,
                                     complete: read.total == nil || read.total == read.nodes.count, total: read.total))
    }

    /// Every node of one of the pull request's connections, as a list (`timeline.json`, `threads.json`).
    @discardableResult
    mutating func nodes(_ name: HistoryRecordName, query text: String, key: String) async throws -> [Any]? {
        guard let read = try await connection(name, query: text, key: key) else { return nil }
        written.append(HistoryRecord(name: name, path: try records.write(name, read.nodes), source: .graphql, count: read.nodes.count, pages: read.pages,
                                     complete: read.total == nil || read.total == read.nodes.count, total: read.total))
        return read.nodes
    }

    /// The revisions of every comment and review that was edited (`edits.json`): node id to its `totalCount` and every
    /// revision, up to 100 ids a query, a node with more than 100 revisions read again alone and paged.
    mutating func edits(_ ids: [String]) async throws {
        var result: [String: Any] = [:]
        var pages = 0
        var count = 0
        var total = 0
        let safe = ids.filter(HistoryQueries.isNode)
        var start = 0
        while start < safe.count {
            let batch = Array(safe[start..<min(start + Self.page, safe.count)])
            start += Self.page
            pages += 1
            let object = try await query(HistoryQueries.edits(batch), variables: [], what: .edits, page: pages)
            for node in Read(object)["data"]["nodes"].list {
                guard let id = node["id"].string else { continue }
                let edits = node["userContentEdits"]
                var all = edits["nodes"].raw as? [Any] ?? []
                let said = edits["totalCount"].int ?? all.count
                if said > all.count {
                    all = []
                    var after: String?
                    while true {
                        pages += 1
                        var variables = ["-f", "id=\(id)"]
                        if let after { variables += ["-f", "after=\(after)"] }
                        let more = Read(try await query(HistoryQueries.editsMore, variables: variables, what: .edits, page: pages))["data"]["node"]["userContentEdits"]
                        all += more["nodes"].raw as? [Any] ?? []
                        guard more["pageInfo"]["hasNextPage"].bool == true, let cursor = more["pageInfo"]["endCursor"].string else { break }
                        after = cursor
                    }
                }
                result[id] = ["totalCount": said, "nodes": all]
                count += all.count
                total += said
            }
        }
        written.append(HistoryRecord(name: .edits, path: try records.write(.edits, result), source: .graphql, count: count, pages: pages,
                                     complete: count == total && safe.count == ids.count, total: total))
    }

    /// GitHub's GraphQL errors, as one sentence; nil when it named none.
    static func errors(_ object: [String: Any]) -> String? {
        let messages = Read(object)["errors"].list.compactMap { $0["message"].string }
        return messages.isEmpty ? nil : messages.joined(separator: "; ")
    }

    // MARK: Commits GitHub's git no longer serves, and checks

    /// Each force push's before or after that git could not fetch, read from REST `commits/<sha>`, then each parent of
    /// one that answered that is not in the store, until every parent read is there or GitHub answers 404 or 422
    /// (`unserved-commits.json`). Answers the shas GitHub had a commit for.
    mutating func unserved(_ shas: [String], store: HistoryBareRepo) async throws -> Set<String> {
        var entries: [Any] = []
        var queue = shas
        var asked: Set<String> = []
        var found: Set<String> = []
        var pages = 0
        while !queue.isEmpty {
            let sha = queue.removeFirst()
            guard asked.insert(sha).inserted else { continue }
            pages += 1
            let answer = try await get("\(repository)/commits/\(sha)", what: .unservedCommits, page: pages, accept: [404, 422])
            guard answer.ok, let commit = answer.json as? [String: Any] else {
                entries.append(["sha": sha, "status": answer.status])
                continue
            }
            entries.append(["sha": sha, "status": answer.status, "commit": commit])
            found.insert(sha)
            for parent in Read(commit)["parents"].list.compactMap({ $0["sha"].string }) where HistoryBareRepo.isSha(parent) && !asked.contains(parent) {
                let there = try await store.has(parent)
                if !there { queue.append(parent) }
            }
        }
        written.append(HistoryRecord(name: .unservedCommits, path: try records.write(.unservedCommits, entries), source: .rest, count: entries.count,
                                     pages: pages, complete: true))
        return found
    }

    /// Every check run and the combined status of each commit (`checks.json`), sha to `found`, `check_runs` and
    /// `status`; a commit GitHub has no checks record for (404, 422) is `found: false` and said in `unread`.
    mutating func checks(_ shas: [String]) async throws {
        var result: [String: Any] = [:]
        var pages = 0
        var complete = true
        for sha in shas {
            var runs: [Any] = []
            var page = 0
            var found = true
            while true {
                page += 1
                pages += 1
                let answer = try await get(Self.paged("\(repository)/commits/\(sha)/check-runs", page: page), what: .checks, page: pages, accept: [404, 422])
                guard answer.ok else {
                    found = false
                    unread.append(HistoryUnread(record: .checks, why: .notFound, sha: sha, said: answer.message))
                    break
                }
                let object = Read(answer.json)
                let got = object["check_runs"].raw as? [Any] ?? []
                runs += got
                if got.count < Self.page || runs.count >= (object["total_count"].int ?? runs.count) {
                    if let total = object["total_count"].int, total != runs.count { complete = false }
                    break
                }
            }
            guard found else {
                result[sha] = ["found": false]
                continue
            }
            pages += 1
            let status = try await get("\(repository)/commits/\(sha)/status", what: .checks, page: pages, accept: [404, 422])
            result[sha] = ["found": true, "check_runs": runs, "status": status.ok ? (status.json ?? NSNull()) : NSNull()]
        }
        written.append(HistoryRecord(name: .checks, path: try records.write(.checks, result), source: .rest, count: shas.count, pages: pages, complete: complete))
    }

    /// The records written, in the order the manifest lists them.
    var manifest: [HistoryRecord] {
        let order = HistoryRecordName.allCases
        return written.sorted { order.firstIndex(of: $0.name)! < order.firstIndex(of: $1.name)! }
    }
}
