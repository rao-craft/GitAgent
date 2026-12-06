import Foundation

/// The GraphQL texts `history` reads with, each named `GitHistory<Name>` so a stand-in picks its recording by that
/// name, and each asking GitHub's `rateLimit` beside what it reads.
///
/// PIN: NO `itemTypes` FILTER ON THE TIMELINE (2026-12-06). Every item comes with its `__typename` and node id, so a type
/// GitHub adds later still arrives; the fragments name each type a reader of the history uses.
enum HistoryQueries {
    /// The pull request's own record and its body's every revision, paged on the revisions.
    static let header = """
        query GitHistoryHeader($owner: String!, $name: String!, $number: Int!, $after: String) {
          rateLimit { limit cost remaining resetAt }
          repository(owner: $owner, name: $name) { pullRequest(number: $number) {
            id url title body createdAt updatedAt lastEditedAt state isDraft merged mergedAt closedAt
            author { login } mergedBy { login } baseRefName baseRefOid headRefName headRefOid mergeCommit { oid }
            additions deletions changedFiles commits { totalCount }
            closingIssuesReferences(first: 50) { totalCount nodes { number title body url state repository { nameWithOwner } } }
            userContentEdits(first: 100, after: $after) { totalCount pageInfo { hasNextPage endCursor }
              nodes { id createdAt editedAt deletedAt editor { login } deletedBy { login } diff } } } } }
        """

    /// Every event of the pull request's timeline, paged.
    static let timeline = """
        query GitHistoryTimeline($owner: String!, $name: String!, $number: Int!, $after: String) {
          rateLimit { limit cost remaining resetAt }
          repository(owner: $owner, name: $name) { pullRequest(number: $number) {
            timelineItems(first: 100, after: $after) { totalCount pageInfo { hasNextPage endCursor } nodes {
              __typename
              ... on Node { id }
              ... on PullRequestCommit { commit { oid committedDate } }
              ... on HeadRefForcePushedEvent { createdAt actor { login } beforeCommit { oid } afterCommit { oid } }
              ... on BaseRefForcePushedEvent { createdAt actor { login } beforeCommit { oid } afterCommit { oid } }
              ... on BaseRefChangedEvent { createdAt actor { login } previousRefName currentRefName }
              ... on AutomaticBaseChangeSucceededEvent { createdAt oldBase newBase }
              ... on RenamedTitleEvent { createdAt actor { login } previousTitle currentTitle }
              ... on ReadyForReviewEvent { createdAt actor { login } }
              ... on ConvertToDraftEvent { createdAt actor { login } }
              ... on ReviewRequestedEvent { createdAt actor { login } requestedReviewer { ... on User { login } ... on Team { name } } }
              ... on ReviewRequestRemovedEvent { createdAt actor { login } requestedReviewer { ... on User { login } ... on Team { name } } }
              ... on PullRequestReview { databaseId url author { login } state body submittedAt createdAt lastEditedAt commit { oid } }
              ... on ReviewDismissedEvent { createdAt actor { login } dismissalMessage review { databaseId } }
              ... on IssueComment { databaseId url author { login } body createdAt lastEditedAt }
              ... on LabeledEvent { createdAt actor { login } label { name } }
              ... on UnlabeledEvent { createdAt actor { login } label { name } }
              ... on AssignedEvent { createdAt actor { login } assignee { ... on User { login } } }
              ... on UnassignedEvent { createdAt actor { login } assignee { ... on User { login } } }
              ... on MilestonedEvent { createdAt actor { login } milestoneTitle }
              ... on DemilestonedEvent { createdAt actor { login } milestoneTitle }
              ... on CrossReferencedEvent { createdAt actor { login } willCloseTarget
                  source { __typename ... on Issue { number url repository { nameWithOwner } } ... on PullRequest { number url repository { nameWithOwner } } } }
              ... on ReferencedEvent { createdAt actor { login } commit { oid } commitRepository { nameWithOwner } }
              ... on ConnectedEvent { createdAt actor { login }
                  source { ... on Issue { number url repository { nameWithOwner } } ... on PullRequest { number url } }
                  subject { ... on Issue { number url repository { nameWithOwner } } ... on PullRequest { number url } } }
              ... on DisconnectedEvent { createdAt actor { login }
                  source { ... on Issue { number url repository { nameWithOwner } } ... on PullRequest { number url } }
                  subject { ... on Issue { number url repository { nameWithOwner } } ... on PullRequest { number url } } }
              ... on MergedEvent { createdAt actor { login } commit { oid } mergeRefName }
              ... on ClosedEvent { createdAt actor { login } }
              ... on ReopenedEvent { createdAt actor { login } }
              ... on HeadRefDeletedEvent { createdAt actor { login } }
              ... on HeadRefRestoredEvent { createdAt actor { login } }
              ... on AutoMergeEnabledEvent { createdAt actor { login } }
              ... on AutoMergeDisabledEvent { createdAt actor { login } }
            } } } } }
        """

    /// Each review thread's state, joined to the review comments by its root comment, paged.
    static let threads = """
        query GitHistoryThreads($owner: String!, $name: String!, $number: Int!, $after: String) {
          rateLimit { limit cost remaining resetAt }
          repository(owner: $owner, name: $name) { pullRequest(number: $number) {
            reviewThreads(first: 100, after: $after) { totalCount pageInfo { hasNextPage endCursor }
              nodes { id isResolved isOutdated resolvedBy { login } path line originalLine startLine originalStartLine
                      diffSide subjectType comments(first: 1) { nodes { databaseId } } } } } } }
        """

    /// The revisions of up to 100 comments and reviews at once, by node id, each id checked (`isNode`) before it is
    /// written into the text.
    static func edits(_ ids: [String]) -> String {
        """
        query GitHistoryEdits {
          rateLimit { limit cost remaining resetAt }
          nodes(ids: [\(ids.map { "\"\($0)\"" }.joined(separator: ", "))]) { ... on Node { id }
            ... on UserContentEditable { userContentEdits(first: 100) { totalCount
              nodes { id createdAt editedAt deletedAt editor { login } deletedBy { login } diff } } } } }
        """
    }

    /// One node's revisions past the first 100, paged.
    static let editsMore = """
        query GitHistoryEditsMore($id: ID!, $after: String) {
          rateLimit { limit cost remaining resetAt }
          node(id: $id) { ... on UserContentEditable { userContentEdits(first: 100, after: $after) {
            totalCount pageInfo { hasNextPage endCursor }
            nodes { id createdAt editedAt deletedAt editor { login } deletedBy { login } diff } } } } }
        """

    /// Whether `id` is a node id that may be written into a query's text: letters, digits, `_`, `=` and `-` alone.
    static func isNode(_ id: String) -> Bool {
        !id.isEmpty && id.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) && $0.isASCII || "_=-".unicodeScalars.contains($0) }
    }

    /// The name a query text declares (`GitHistoryTimeline`).
    static func name(of text: String) -> String {
        let words = text.split(whereSeparator: { $0 == " " || $0 == "(" || $0 == "{" || $0 == "\n" })
        return words.count > 1 ? String(words[1]) : "query"
    }
}
