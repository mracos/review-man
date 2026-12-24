import Foundation
import PRReviewKit

/// Keeps an open review in step with GitHub between refreshes: polls the pull
/// request's metadata for its checks and for commits pushed since the review
/// loaded. A separate object from the store so a poll redraws only the
/// toolbar item that shows it.
@MainActor
public final class PullRequestWatch: ObservableObject {
    @Published public private(set) var checks: PRChecksSummary?
    /// The head commit moved since the review loaded; a refresh picks it up.
    @Published public private(set) var hasNewChanges = false
    public private(set) var checksURL: URL?

    private var endpoint: PREndpoint?
    private var loadedHead: String?
    private var service: GitHubServing?
    private var task: Task<Void, Never>?
    private let interval: Duration

    public init(interval: Duration = .seconds(60)) {
        self.interval = interval
    }

    deinit {
        task?.cancel()
    }

    /// Starts watching the pull request a review just loaded, or stops when
    /// there is none (closed, demo) to watch.
    func track(endpoint: PREndpoint?, pr: PRInfo?, service: GitHubServing, polls: Bool) {
        task?.cancel()
        task = nil
        self.endpoint = endpoint
        self.service = service
        loadedHead = pr?.headRefOid
        checks = pr?.checks
        checksURL = pr.flatMap { URL(string: $0.url + "/checks") }
        hasNewChanges = false
        guard polls, endpoint != nil, let pr, pr.state == "OPEN" else { return }
        let interval = self.interval
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { return }
                guard await self.poll() else { return }
            }
        }
    }

    /// One look at GitHub. Returns whether to keep polling: not once the pull
    /// request is merged or closed.
    @discardableResult
    func poll() async -> Bool {
        guard let endpoint, let service else { return false }
        do {
            let info = try await service.fetchPRInfo(endpoint)
            guard endpoint == self.endpoint else { return false }
            if info.checks != checks { checks = info.checks }
            let moved = loadedHead.map { $0 != info.headRefOid } ?? false
            if moved != hasNewChanges { hasNewChanges = moved }
            return info.state == "OPEN"
        } catch {
            AppLog.failure("watch", context: "Polling \(endpoint) failed; trying again next interval", error: error)
            return true
        }
    }
}

extension PRChecksSummary {
    var symbolName: String {
        if failed > 0 { return "xmark.circle.fill" }
        if pending > 0 { return "clock.fill" }
        return "checkmark.circle.fill"
    }

    /// "2 passed, 1 failed", as GitHub words it.
    var summaryText: String {
        [
            passed > 0 ? "\(passed) passed" : nil,
            failed > 0 ? "\(failed) failed" : nil,
            pending > 0 ? "\(pending) pending" : nil,
        ].compactMap { $0 }.joined(separator: ", ")
    }
}
