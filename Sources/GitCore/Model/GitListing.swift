import Foundation

/// What `list` lists: an owner's repositories, or one repository's pull requests, releases, tags or workflows.
public enum GitListing: String, Codable, Sendable, CaseIterable {
    case repositories, pulls, releases, tags, workflows
}
