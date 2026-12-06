import Foundation

/// A field of a call, by the name the agent's input gives it: what an action reads and requires.
public enum GitField: String, Sendable, CaseIterable {
    case host, owner, name, description
    case `public`
    case visibility, to, branch, base, force, tag, title, body, notes, files, number, workflow, run, commit, path, watch, what, limit
    case topics, homepage
    case url, into
}
