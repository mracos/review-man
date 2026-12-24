import XCTest
@testable import PRReviewDesktop

final class DiffLineWrapTests: XCTestCase {
    func testAShortLineStaysOneVisualLine() {
        XCTAssertEqual(DiffLineWrap(columns: 10).starts(in: "let x = 1"), [0])
    }

    func testBreaksAfterTheLastSpaceInTheSecondHalf() {
        // "let value " | "= compute(" has no space after column 5, so it breaks at 20.
        XCTAssertEqual(DiffLineWrap(columns: 10).starts(in: "let value = compute(a, b)"), [0, 10, 20])
    }

    func testBreaksAtTheColumnWhenTheLineHasNoSpace() {
        XCTAssertEqual(DiffLineWrap(columns: 4).starts(in: "abcdefghij"), [0, 4, 8])
    }

    func testNeverSplitsAnEmoji() {
        // "abc" then an emoji: 3 + 2 UTF-16 units; a 4-column break would land inside it.
        XCTAssertEqual(DiffLineWrap(columns: 4).starts(in: "abc😀def"), [0, 3, 7])
    }

    func testFindsTheVisualLineOfAnOffset() {
        let wrap = DiffLineWrap(columns: 4)
        let starts = wrap.starts(in: "abcdefghij")

        XCTAssertEqual(wrap.visualLine(containing: 0, starts: starts), 0)
        XCTAssertEqual(wrap.visualLine(containing: 5, starts: starts), 1)
        XCTAssertEqual(wrap.visualLine(containing: 10, starts: starts), 2)
    }
}
