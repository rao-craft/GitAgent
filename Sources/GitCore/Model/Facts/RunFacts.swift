import Foundation

/// A workflow run (GitHub) or a pipeline (GitLab), in one shape.
public struct RunFacts: Codable, Sendable, Equatable {
    public struct Job: Codable, Sendable, Equatable {
        public var id: Int?
        public var name: String
        public var status: String
        public var conclusion: String?
        /// The steps that failed, by name.
        public var failedSteps: [String]?

        public init(id: Int? = nil, name: String, status: String, conclusion: String? = nil, failedSteps: [String]? = nil) {
            self.id = id; self.name = name; self.status = status; self.conclusion = conclusion; self.failedSteps = failedSteps
        }
    }

    public var id: Int
    /// The workflow's name; `pipeline` on GitLab.
    public var workflow: String?
    public var title: String?
    /// `queued`, `in_progress` or `completed`.
    public var status: String
    /// How it ended, once completed: `success`, `failure`, `cancelled`, `skipped`.
    public var conclusion: String?
    public var branch: String?
    public var commit: String?
    public var event: String?
    public var createdAt: String?
    public var url: String?
    public var jobs: [Job]?

    public init(id: Int, workflow: String? = nil, title: String? = nil, status: String, conclusion: String? = nil, branch: String? = nil,
                commit: String? = nil, event: String? = nil, createdAt: String? = nil, url: String? = nil, jobs: [Job]? = nil) {
        self.id = id; self.workflow = workflow; self.title = title; self.status = status; self.conclusion = conclusion
        self.branch = branch; self.commit = commit; self.event = event; self.createdAt = createdAt; self.url = url; self.jobs = jobs
    }

    public var running: Bool { status != "completed" }
    public var failed: Bool { status == "completed" && ["failure", "timed_out", "startup_failure"].contains(conclusion ?? "") }
}
