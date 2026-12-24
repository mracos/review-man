import XCTest
import PRReviewKit
@testable import PRReviewDesktop

private struct PollFailed: Error {}

/// Answers each metadata poll with the next queued result, repeating the
/// last one once the queue runs out.
private final class PollingService: GitHubServing {
    var answers: [Result<PRInfo, Error>] = []
    private(set) var polls = 0

    func fetchPRInfo(_ endpoint: PREndpoint) async throws -> PRInfo {
        polls += 1
        guard let next = answers.first else { throw PollFailed() }
        if answers.count > 1 { answers.removeFirst() }
        return try next.get()
    }

    func ensureAvailable() async throws {}
    func resolveEndpoint(from argument: String) async throws -> PREndpoint { endpoint }
    func fetchAll(_ endpoint: PREndpoint) async throws -> FetchBundle { throw PollFailed() }
    func submitReview(_ ep: PREndpoint, commitID: String, body: String, event: String, drafts: [DraftComment]) async throws {}
    func replyToThread(_ ep: PREndpoint, commentID: Int, body: String) async throws {}
    func resolveThread(_ ep: PREndpoint, threadID: String, resolved: Bool) async throws {}
}

private let endpoint = PREndpoint(owner: "o", repo: "r", number: 7)

private func pr(head: String, state: String = "OPEN", checks: PRChecksSummary? = nil) -> PRInfo {
    PRInfo(
        number: 7, title: "t", body: nil, author: "a", state: state, isDraft: false,
        headRefOid: head, headRefName: "feature", baseRefName: "main",
        additions: 1, deletions: 0, changedFiles: 1, reviewDecision: nil,
        url: "https://github.com/o/r/pull/7", checks: checks
    )
}

@MainActor
final class PullRequestWatchTests: XCTestCase {
    func testShowsTheLoadedChecksBeforeAnyPoll() {
        let watch = PullRequestWatch()
        let checks = PRChecksSummary(passed: 2, failed: 0, pending: 1)

        watch.track(endpoint: endpoint, pr: pr(head: "a", checks: checks), service: PollingService(), polls: false)

        XCTAssertEqual(watch.checks, checks)
        XCTAssertEqual(watch.checksURL?.absoluteString, "https://github.com/o/r/pull/7/checks")
        XCTAssertFalse(watch.hasNewChanges)
    }

    func testAPushAfterLoadingShowsNewChangesAndFreshChecks() async {
        let service = PollingService()
        let watch = PullRequestWatch(interval: .seconds(3600))
        watch.track(endpoint: endpoint, pr: pr(head: "a"), service: service, polls: true)
        let fresh = PRChecksSummary(passed: 0, failed: 1, pending: 0)
        service.answers = [.success(pr(head: "b", checks: fresh))]

        let keepPolling = await watch.poll()

        XCTAssertTrue(keepPolling)
        XCTAssertTrue(watch.hasNewChanges)
        XCTAssertEqual(watch.checks, fresh)
    }

    func testTrackingTheRefreshedHeadClearsNewChanges() async {
        let service = PollingService()
        let watch = PullRequestWatch(interval: .seconds(3600))
        watch.track(endpoint: endpoint, pr: pr(head: "a"), service: service, polls: true)
        service.answers = [.success(pr(head: "b"))]
        await watch.poll()

        watch.track(endpoint: endpoint, pr: pr(head: "b"), service: service, polls: true)

        XCTAssertFalse(watch.hasNewChanges)
    }

    func testStopsPollingOnceMerged() async {
        let service = PollingService()
        let watch = PullRequestWatch(interval: .seconds(3600))
        watch.track(endpoint: endpoint, pr: pr(head: "a"), service: service, polls: true)
        service.answers = [.success(pr(head: "a", state: "MERGED"))]

        let keepPolling = await watch.poll()

        XCTAssertFalse(keepPolling)
    }

    func testAFailedPollKeepsWhatItShowedAndTriesAgain() async {
        let service = PollingService()
        let watch = PullRequestWatch(interval: .seconds(3600))
        let checks = PRChecksSummary(passed: 1, failed: 0, pending: 0)
        watch.track(endpoint: endpoint, pr: pr(head: "a", checks: checks), service: service, polls: true)
        service.answers = [.failure(PollFailed())]

        let keepPolling = await watch.poll()

        XCTAssertTrue(keepPolling)
        XCTAssertEqual(watch.checks, checks)
        XCTAssertFalse(watch.hasNewChanges)
    }

    func testPollsOnItsIntervalWhileOpen() async throws {
        let service = PollingService()
        service.answers = [.success(pr(head: "b"))]
        let watch = PullRequestWatch(interval: .milliseconds(20))

        watch.track(endpoint: endpoint, pr: pr(head: "a"), service: service, polls: true)
        for _ in 0..<100 where !watch.hasNewChanges {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertTrue(watch.hasNewChanges)
    }
}
