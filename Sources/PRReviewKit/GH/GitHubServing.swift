import Foundation

/// The GitHub operations the UI depends on, backed by the authenticated `gh`
/// CLI. Asynchronous so callers can be cancelled and so writes can be tracked
/// independently.
public protocol GitHubServing {
    /// Verifies `gh` exists (and that authentication is configured) with a
    /// minimal probe.
    func ensureAvailable() async throws
    /// Accepts a full PR URL, `owner/repo#number`, or a bare number resolved
    /// against the current working directory's repository.
    func resolveEndpoint(from argument: String) async throws -> PREndpoint
    /// Fetches only the pull request's metadata: head commit, state, checks.
    func fetchPRInfo(_ endpoint: PREndpoint) async throws -> PRInfo
    /// Fetches PR info, the diff, and review threads in one bundle.
    func fetchAll(_ endpoint: PREndpoint) async throws -> FetchBundle
    /// `fetchAll`, reporting how far it got while it runs. Big pull requests
    /// take several requests, and the window shows each step.
    func fetchAll(_ endpoint: PREndpoint, progress: @escaping FetchProgressHandler) async throws -> FetchBundle
    /// Submits a review anchored to `commitID`.
    func submitReview(
        _ endpoint: PREndpoint,
        commitID: String,
        body: String,
        event: String,
        drafts: [DraftComment]
    ) async throws
    /// Posts a reply to a thread's root comment.
    func replyToThread(_ endpoint: PREndpoint, commentID: Int, body: String) async throws
    /// Resolves or unresolves a review thread.
    func resolveThread(_ endpoint: PREndpoint, threadID: String, resolved: Bool) async throws
    /// Runs the direct `gh` dependency health checks (version, auth, minimal
    /// API probe) and returns an actionable status.
    func dependencyStatus() async -> GitHubDependencyStatus
    /// Paths the authenticated user marked viewed on GitHub. Files changed
    /// since they were viewed (`DISMISSED`) are not included.
    func fetchViewedFiles(_ endpoint: PREndpoint) async throws -> Set<String>
    /// Marks or unmarks one file as viewed on GitHub.
    func setFileViewed(pullRequestID: String, path: String, viewed: Bool) async throws
    /// Pull requests matching a GitHub search query, across repositories.
    func searchPullRequests(query: String, first: Int) async throws -> [PRSummary]
    /// The authenticated user's login and organizations.
    func fetchViewerScope() async throws -> InboxScope
    /// A file's lines at a commit, for revealing context between hunks.
    func fetchFileLines(_ endpoint: PREndpoint, path: String, ref: String) async throws -> [String]
    /// What the viewer may do to the pull request (merge, approve, close...).
    func fetchActionState(_ endpoint: PREndpoint) async throws -> PRActionState?
    /// Runs a pull request action such as merging or approving.
    func perform(_ action: PRAction, on endpoint: PREndpoint) async throws
}

/// What a pull request fetch has got to.
public enum FetchProgress: Equatable, Sendable {
    /// The pull request's size, from its metadata.
    case size(files: Int, additions: Int, deletions: Int)
    /// GitHub refused the diff in one piece (over 300 files or too many
    /// lines), so files come page by page.
    case diffRefused
    /// Files fetched so far through those pages.
    case filesFetched(Int)
}

public typealias FetchProgressHandler = @Sendable (FetchProgress) -> Void

public extension GitHubServing {
    /// Default: the metadata out of a full fetch, so test doubles need only
    /// `fetchAll(_:)`. `GitHubClient` fetches the metadata alone.
    func fetchPRInfo(_ endpoint: PREndpoint) async throws -> PRInfo {
        try await fetchAll(endpoint).pr
    }

    /// Default: no progress, so test doubles need only `fetchAll(_:)`.
    func fetchAll(_ endpoint: PREndpoint, progress: @escaping FetchProgressHandler) async throws -> FetchBundle {
        try await fetchAll(endpoint)
    }

    /// Default: an inert "checking" status so lightweight test doubles do not
    /// need to implement health probing. `GitHubClient` overrides this.
    func dependencyStatus() async -> GitHubDependencyStatus {
        GitHubDependencyStatus(state: .checking)
    }

    /// Default: no remote viewed state, so test doubles that never sync need
    /// not implement it. `GitHubClient` overrides both.
    func fetchViewedFiles(_ endpoint: PREndpoint) async throws -> Set<String> { [] }

    func setFileViewed(pullRequestID: String, path: String, viewed: Bool) async throws {}

    /// Default: an empty inbox, so test doubles without one need not
    /// implement it. `GitHubClient` overrides both.
    func searchPullRequests(query: String, first: Int) async throws -> [PRSummary] { [] }

    func fetchViewerScope() async throws -> InboxScope { InboxScope(login: "", organizations: []) }

    /// Default: no file content, so doubles that never expand context need
    /// not implement it. `GitHubClient` overrides it.
    func fetchFileLines(_ endpoint: PREndpoint, path: String, ref: String) async throws -> [String] {
        throw GitHubError.parse("File contents are not available")
    }

    /// Default: no actions, so read-only test doubles show no controls.
    func fetchActionState(_ endpoint: PREndpoint) async throws -> PRActionState? { nil }

    func perform(_ action: PRAction, on endpoint: PREndpoint) async throws {
        throw GitHubError.api("Pull request actions are not supported here")
    }
}
