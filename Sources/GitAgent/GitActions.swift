//  WHAT: What each of git's actions is, as Granite's declaration says it: built from the action enum the run switches
//        on (`GitAction`: whether it acts, the fields it reads and requires, the parts its answer gives, what it makes),
//        the moment each is the default in (`GitMoment.bare`, with the two reads only a moment asks for, `route` and
//        `verify`), and the CLI each host is reached through, as a table, from `GitHost`.
//  PIN:  NO SECOND COPY (2026-12-06). Every value is read from a table the run uses: the run hands an action only the
//        fields `reads` lists; every outcome of the core's suite is held to `gives`, `mayGive` and `makes`; and Granite
//        holds each answer to the declaration, so a drift is refused in the tests before it ships.
//  PIN:  THE CORE'S PARTS ARE THE ANSWER'S OWN KEYS. `GitAnswerKey` names each by the key `GitResult` encodes it under;
//        GitActionsTests holds the two lists equal.

import GitCore
import GraniteAgents

/// git's declared actions and the table they know.
enum GitActions {
    /// The CLI each host is reached through, by the host a call names: what a call that installs it answers as `cli`.
    static let clis = AgentReference(name: "clis", by: "host", from: [GitField.host.rawValue],
                                     rows: GitHost.allCases.map { AgentReference.Row($0.rawValue, answers: GitAnswerKey.cli.rawValue, ["tool": $0.tool]) })

    /// One action for each a call may name, in the enum's order, then the reads only a moment asks for.
    static let all: [AgentAction] = GitAction.allCases.map(action) + GitDefault.allCases.filter { $0.action == nil }.map(action)

    static func action(_ git: GitAction) -> AgentAction {
        AgentAction(git.rawValue, git.acts ? .acts : .looks, reads: git.reads.map(\.rawValue), required: git.requires.map(\.rawValue),
                    knows: knows(git.gives + git.mayGive), gives: git.gives.map(\.rawValue), mayGive: git.mayGive.map(\.rawValue),
                    makes: git.makes, defaultIn: defaults(git.rawValue))
    }

    static func action(_ bare: GitDefault) -> AgentAction {
        .looks(bare.rawValue, reads: bare.reads.map(\.rawValue), knows: knows(bare.gives + bare.mayGive), gives: bare.gives.map(\.rawValue),
               mayGive: bare.mayGive.map(\.rawValue), defaultIn: defaults(bare.rawValue))
    }

    /// The phases in which a call that names no action does the one named `name`, as the run chooses (`GitMoment.bare`).
    static func defaults(_ name: String) -> [AgentPhase] {
        GitMoment.allCases.filter { $0.bare.rawValue == name }.compactMap { AgentPhase(rawValue: $0.rawValue) }
    }

    /// The tables an action knows: `clis` for one whose answer carries the CLI it installed.
    static func knows(_ keys: [GitAnswerKey]) -> [String] {
        keys.contains(.cli) ? [clis.name] : []
    }
}
