import Foundation

/// Why a push did not go, read from what git said, as a refusal that names its fix.
///
/// PIN: A LOCKED MAC IS SAID AS ONE. A push over ssh that is refused at the key is, on this Mac, a screen that is
/// locked or a key that is not unlocked. The fix is to unlock it. The remote's address and the credentials are never
/// changed to get around it.
public enum PushFailure {
    public static func read(_ result: CommandResult, host: GitHost?, remote: String, doing: String) -> GitError {
        let title = host?.title ?? "the remote"
        if result.ending == .timedOut {
            return .reach("\(doing) did not answer in time and was ended: \(title) is out of reach or waiting on a login. Try again when it answers.")
        }
        let said = result.said
        let lowered = said.lowercased()
        func has(_ words: String...) -> Bool { words.contains { lowered.contains($0) } }
        if has("permission denied (publickey", "sign_and_send_pubkey", "agent refused operation", "host key verification failed") {
            return .reach("\(doing) was refused at the ssh key: the Mac is locked, or its key is not unlocked. Unlock the Mac and call again. Do not switch credentials or change the remote's address.")
        }
        if has("repository not found", "does not appear to be a git repository", "project you were looking for could not be found") {
            return .call("\(doing) found no repository at \(remote): \(title) does not have it, or this login cannot see it. Call `create` to make it.")
        }
        if has("stale info") {
            return .call("\(doing) was refused: the remote moved since this folder last fetched it, so the forced push would have thrown away work it has not seen. Fetch, look at what is there, and call again.")
        }
        if has("protected branch", "gh006", "pre-receive hook declined") {
            return .call("\(doing) was refused by the branch's protection: \(result.tail(2)). Push a branch of its own and open a pull request with `pr`.")
        }
        if has("non-fast-forward", "fetch first", "[rejected]") {
            return .call("\(doing) was rejected: the remote has commits this folder does not. Pull or rebase onto them and call again; overwriting them is a forced push, which needs the person's word.")
        }
        if has("could not resolve host", "unable to access", "connection timed out", "network is unreachable", "connection refused", "operation timed out", "connection reset") {
            return .reach("\(doing) could not reach \(title): \(result.tail(1)). Try again when the network answers.")
        }
        if has("authentication failed", "could not read username", "terminal prompts disabled", "invalid credentials", "http 401", "the requested url returned error: 403") {
            let fix = host.map { "run `\($0.tool) auth setup-git` (after `\($0.login)` when it has no login)" } ?? "sign git in to the remote"
            return .reach("\(doing) was refused: git has no login \(title) takes. To fix it, \(fix), then call again.")
        }
        return .call("\(doing) failed, and git said: \(result.tail(4)). Fix what it names and call again.")
    }
}
