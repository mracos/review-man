import XCTest
import PRReviewKit
import PRReviewSyntax
@testable import PRReviewDesktop

@MainActor
final class DiffSyntaxCacheTests: XCTestCase {
    private func swiftFile(_ added: String) -> DiffFile {
        DiffParser.parse("""
        diff --git a/A.swift b/A.swift
        --- a/A.swift
        +++ b/A.swift
        @@ -1,1 +1,2 @@
         struct A {}
        +\(added)

        """)[0]
    }

    func testComputesOffTheMainActorThenServesFromCache() async {
        let cache = DiffSyntaxCache()
        let file = swiftFile("let x = 1")
        let ready = expectation(description: "ready")
        var delivered: FileSyntax?
        var lateCallbacks = 0

        let first = cache.syntax(for: file) { syntax in
            delivered = syntax
            ready.fulfill()
        }
        await fulfillment(of: [ready], timeout: 10)
        let second = cache.syntax(for: file) { _ in lateCallbacks += 1 }

        XCTAssertNil(first)
        XCTAssertEqual(delivered?.spans(hunk: 0, line: 1).first?.kind, .keyword)
        XCTAssertEqual(second?.spans(hunk: 0, line: 1), delivered?.spans(hunk: 0, line: 1))
        XCTAssertEqual(lateCallbacks, 0)
    }

    func testChangedHunksAreWorkedOutAgain() async {
        let cache = DiffSyntaxCache()
        let ready = expectation(description: "first")
        _ = cache.syntax(for: swiftFile("let x = 1")) { _ in ready.fulfill() }
        await fulfillment(of: [ready], timeout: 10)
        let again = expectation(description: "changed")

        let changed = cache.syntax(for: swiftFile("var y = 2")) { _ in again.fulfill() }
        await fulfillment(of: [again], timeout: 10)

        XCTAssertNil(changed)
    }

    func testCallersWaitingOnTheSameFileAllHearBack() async {
        let cache = DiffSyntaxCache()
        let file = swiftFile("let x = 1")
        let both = expectation(description: "both")
        both.expectedFulfillmentCount = 2

        _ = cache.syntax(for: file) { _ in both.fulfill() }
        _ = cache.syntax(for: file) { _ in both.fulfill() }

        await fulfillment(of: [both], timeout: 10)
    }
}
