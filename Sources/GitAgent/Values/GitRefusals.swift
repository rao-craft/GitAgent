import Foundation
import GitCore
import GraniteAgents

/// The core's refusals as the answer standard counts them, kind for kind: a call to correct (`call`), an input that
/// cannot be read (`input`), a CLI that is not installed (`device`), a host or a login out of reach (`reach`).
extension GitError: AgentRefusing {
    public var refusal: AgentRefusal {
        switch kind {
        case .input: return AgentRefusal(.input, reasons)
        case .call: return AgentRefusal(.call, reasons)
        case .device: return AgentRefusal(.device, reasons)
        case .reach: return AgentRefusal(.reach, reasons)
        }
    }
}
