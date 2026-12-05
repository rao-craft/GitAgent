import Foundation

/// The actions done only on the person's own words: who can see a repository, its name, and its deletion. Each reads
/// the ask the host handed over, never the call: a model writes the call, and only the person writes the ask.
extension GitRun {
    func visibility(_ request: GitRequest) async throws -> GitOutcome {
        let local = try await openIfAny(request)
        let ref = try await target(request, local: local)
        let client = client(ref.host)
        var outcome = GitOutcome(action: "visibility", host: ref.host, repository: ref.full)
        guard let wanted = request.visibility ?? request.isPublic.map({ $0 ? GitVisibility.public : .private }) else {
            throw GitError.call("Seen by whom? Say `visibility`: public, private or internal.")
        }
        guard let before = try await client.repo(ref) else {
            throw GitError.call("\(ref.host.title) has no repository \(ref.full), or this login cannot see it: there is nothing to change.")
        }
        let name = "\(ref.full) visibility"
        outcome.want("settings", name)
        let reading = "`\(Self.view(ref))`, read with the CLI's own login,"
        if before.visibility == wanted {
            outcome.remote = before
            outcome.done("settings", name, .unchanged, checked: "\(reading) already answered \(wanted.rawValue)")
            outcome.note("\(ref.full) is already \(wanted.rawValue): nothing was changed.")
            return outcome
        }
        guard PersonWords(request.ask).says(wanted) else {
            throw GitError.call("Making \(ref.full) \(wanted.rawValue) changes who can see it, so it needs the person's own word: \"\(wanted.rawValue)\" is not in what they asked. Ask them; never change it on your own.")
        }
        note("making \(ref.full) \(wanted.rawValue)")
        try await client.setVisibility(ref, to: wanted)
        guard let after = try await client.repo(ref), after.visibility == wanted else {
            throw GitError.reach("\(ref.full) was changed, and reading it back did not answer \(wanted.rawValue). It is not said to be done: look at \(ref.host.title), then call again.")
        }
        outcome.remote = after
        outcome.done("settings", name, .updated, checked: "\(reading) answered \(wanted.rawValue); it was \(before.visibility?.rawValue ?? "unknown")")
        outcome.note("\(ref.full) is now \(wanted.rawValue) (it was \(before.visibility?.rawValue ?? "unknown")), as the person asked. Checked by reading the repository back with the CLI's own login, not as a stranger would see it.\(wanted == .public ? " Anyone can read it now, with its whole history." : "")")
        return outcome
    }

    func rename(_ request: GitRequest) async throws -> GitOutcome {
        let local = try await openIfAny(request)
        let ref = try await target(request, local: local)
        let client = client(ref.host)
        var outcome = GitOutcome(action: "rename", host: ref.host, repository: ref.full)
        guard let asked = request.to, !asked.isEmpty else { throw GitError.call("Renamed to what? Say the new name with `to`.") }
        let to = asked.split(separator: "/").last.map(String.init) ?? asked
        guard to.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
            throw GitError.input("A repository's name is letters, digits, dots, dashes and underscores, and \"\(to)\" is not. Give one in `to`.")
        }
        guard PersonWords(request.ask).saysRename else {
            throw GitError.call("Renaming \(ref.full) changes its address for everyone who has it, so it needs the person's own word: \"rename\" is not in what they asked. Ask them; never rename on your own.")
        }
        guard try await client.repo(ref) != nil else {
            throw GitError.call("\(ref.host.title) has no repository \(ref.full), or this login cannot see it: there is nothing to rename.")
        }
        let renamed = RepoRef(host: ref.host, owner: ref.owner, name: to)
        outcome.want("repository", renamed.full)
        if try await client.repo(renamed) != nil, renamed.full.lowercased() != ref.full.lowercased() {
            throw GitError.call("\(renamed.full) is taken. Give another name in `to`.")
        }
        note("renaming \(ref.full) to \(to)")
        try await client.rename(ref, to: to)
        guard try await client.repo(renamed) != nil else {
            throw GitError.reach("\(ref.full) was renamed, and \(renamed.full) could not be read back. It is not said to be done: look at \(ref.host.title), then call again.")
        }
        outcome.repository = renamed.full
        outcome.done("repository", renamed.full, .updated, checked: "`\(Self.view(renamed))` answered it; it was \(ref.full)")
        outcome.note("Renamed \(ref.full) to \(renamed.full), as the person asked.")
        // The folder's remote, when it named the old address, is written to the new one in the same spelling.
        if let local, let address = try await local.address(), RepoRef(remote: address) == ref {
            let set = try await local.git("remote", "set-url", "origin", renamed.address(RemoteScheme(address: address) ?? .https))
            if set.ok {
                outcome.note("The folder's `origin` now names \(renamed.full).")
                try? routes?.forget(ref)
                keep(&outcome, folder: local.directory, renamed)
            } else {
                outcome.problem("remote", "The folder's `origin` still names \(ref.full): `git remote set-url origin \(renamed.address(RemoteScheme(address: address) ?? .https))` sets it.")
            }
        } else {
            try? routes?.forget(ref)
        }
        return outcome
    }

    func delete(_ request: GitRequest) async throws -> GitOutcome {
        let local = try await openIfAny(request)
        let ref = try await target(request, local: local)
        let client = client(ref.host)
        var outcome = GitOutcome(action: "delete", host: ref.host, repository: ref.full)
        let words = PersonWords(request.ask)
        guard words.saysDelete else {
            throw GitError.call("Deleting \(ref.full) cannot be undone, so it needs the person's own words: \"delete\" and the repository's name are not in what they asked. Ask them; never delete on your own.")
        }
        guard try await client.repo(ref) != nil else {
            throw GitError.call("\(ref.host.title) has no repository \(ref.full), or this login cannot see it: there is nothing to delete.")
        }
        // The ask names this repository and no other of the owner's: read against the names the owner has.
        let user = ref.host == .gitlab ? try await client.account().user : nil
        let others = try await client.repos(owner: ref.owner, user: user, limit: 100).compactMap { $0.repository.split(separator: "/").last.map(String.init) }
        guard words.names(ref.name, among: others) else {
            throw GitError.call("The person asked for a delete, and their words do not say which repository: they name neither \(ref.name) nor a part of it that no other repository of \(ref.owner) shares. Ask them to name it; nothing was deleted.")
        }
        outcome.want("repository", ref.full)
        note("deleting \(ref.full)")
        try await client.delete(ref)
        guard try await client.repo(ref) == nil else {
            throw GitError.reach("`\(ref.host.tool)` said it deleted \(ref.full), and the repository still answers. It is not said to be done: look at \(ref.host.title), then call again.")
        }
        outcome.done("repository", ref.full, .deleted, checked: "`\(Self.view(ref))` answered that there is no such repository")
        outcome.note("Deleted \(ref.full) from \(ref.host.title), as the person asked. The folder on this Mac and its commits are untouched\(local == nil ? "" : "; its remote still names the address that is gone").")
        try? routes?.forget(ref)
        return outcome
    }
}
