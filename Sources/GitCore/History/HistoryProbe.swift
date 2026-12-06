import Foundation

/// Who reads a pull request for `history` (H4): each reader asks `GET repos/O/R/pulls/N` in turn, `gh`'s own login,
/// then a GH_TOKEN the host holds (through `gh`, in that child's environment), then no one (`curl`), and the first that
/// answers 200 reads everything after. When every reader that tried answered 404, the best of them asks `GET repos/O/R`:
/// a repository that answers has no such pull request, which is the call's to correct; one that does not is private or
/// missing to every reader, which the sign-in answers.
///
/// PIN: SAML, A RATE LIMIT, GITHUB'S SIDE AND THE NETWORK END THE PROBE. Any reader that meets one is refused with it
/// (`HistoryHTTP`): no other reader is tried around it.
struct HistoryProbe: Sendable {
    let http: HistoryHTTP
    let runner: any CommandRunning
    let limits: GitLimits
    let ref: RepoRef
    let number: Int
    /// The GH_TOKEN the host holds; nil when it holds none.
    let token: String?

    /// What the probe found.
    enum Found: Sendable {
        /// A reader read the pull request: its answer is `pull.json`.
        case read(HistoryReader, HistoryAnswer, [HistoryTry])
        /// No reader could.
        case nobody(Nobody)
    }

    /// The readers tried, none of which read, and what stood behind each.
    struct Nobody: Sendable {
        var tried: [HistoryTry]
        var ghSignedIn: Bool
        var ghMissing: Bool
        var tokenHeld: Bool
    }

    var route: String { "repos/\(ref.full)/pulls/\(number)" }

    func run(client: any HostClient) async throws -> Found {
        var tried: [HistoryTry] = []
        var best: HistoryReader?
        var ghSignedIn = false
        var ghMissing = false

        // 1. gh's own login.
        do {
            let status = try await client.login()
            if status.signedIn {
                ghSignedIn = true
                let reader = HistoryReader(reads: .gh, user: status.user)
                let answer = try await http.get(route, as: reader, what: "pull.json", accept: [401, 404])
                if answer.ok { return .read(reader, answer, tried + [HistoryTry(as: .gh, user: status.user, status: answer.status)]) }
                tried.append(HistoryTry(as: .gh, user: status.user, status: answer.status))
                best = reader
            } else {
                tried.append(HistoryTry(as: .gh, skipped: .signedOut))
            }
        } catch let error as GitError where error.kind == .device {
            ghMissing = true
            tried.append(HistoryTry(as: .gh, skipped: .noCLI))
        }

        // 2. A GH_TOKEN the host holds, in the environment of the one gh that reads with it.
        if let token {
            if ghMissing {
                tried.append(HistoryTry(as: .token, skipped: .noCLI))
            } else {
                var reader = HistoryReader(reads: .token, environment: CommandEnvironment(["GH_TOKEN": token]))
                let answer = try await http.get(route, as: reader, what: "pull.json", accept: [401, 404])
                if answer.ok {
                    reader.user = await user(reader)
                    return .read(reader, answer, tried + [HistoryTry(as: .token, user: reader.user, status: answer.status)])
                }
                tried.append(HistoryTry(as: .token, status: answer.status))
                best = best ?? reader
            }
        } else {
            tried.append(HistoryTry(as: .token, skipped: .noToken))
        }

        // 3. No one: GitHub's REST API over HTTPS with no token.
        do {
            let answer = try await http.get(route, as: .anonymous, what: "pull.json", accept: [401, 404])
            if answer.ok { return .read(.anonymous, answer, tried + [HistoryTry(as: .anonymous, status: answer.status)]) }
            tried.append(HistoryTry(as: .anonymous, status: answer.status))
            best = best ?? .anonymous
        } catch let error as GitError where error.kind == .device {
            tried.append(HistoryTry(as: .anonymous, skipped: .noCurl))
        }

        // Every reader that tried answered 404: does the repository answer?
        let statuses = tried.compactMap(\.status)
        if let best, !statuses.isEmpty, statuses.allSatisfy({ $0 == 404 }) {
            let repository = try await http.get("repos/\(ref.full)", as: best, what: "the repository", accept: [401, 404])
            if repository.ok {
                throw GitError.call("\(ref.full) has no pull request #\(number) that GitHub shows (read \(best.said)): the repository answers, so #\(number) is an issue or no number at all. Check `number` or the link.")
            }
        }
        return .nobody(Nobody(tried: tried, ghSignedIn: ghSignedIn, ghMissing: ghMissing, tokenHeld: token != nil))
    }

    /// Who a held token reads as (`gh api user --jq .login`, in the same environment); nil when it does not say.
    func user(_ reader: HistoryReader) async -> String? {
        let result = await runner.run(Command("gh", ["api", "user", "--jq", ".login"], seconds: limits.call, environment: reader.environment))
        return result.ok && !result.text.isEmpty ? result.text : nil
    }
}
