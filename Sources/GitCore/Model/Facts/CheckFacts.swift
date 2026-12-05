import Foundation

/// One check on a commit: a workflow's job, a status another service reported, a GitLab pipeline.
public struct CheckFacts: Codable, Sendable, Equatable {
    public var name: String
    /// `queued`, `in_progress` or `completed`.
    public var status: String
    /// How it ended, once completed: `success`, `failure`, `cancelled`, `skipped`.
    public var conclusion: String?
    public var url: String?

    public init(name: String, status: String, conclusion: String? = nil, url: String? = nil) {
        self.name = name; self.status = status; self.conclusion = conclusion; self.url = url
    }

    public var failed: Bool { status == "completed" && ["failure", "timed_out", "cancelled", "startup_failure", "action_required"].contains(conclusion ?? "") }
    public var running: Bool { status != "completed" }
}
