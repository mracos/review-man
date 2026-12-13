import XCTest
@testable import PRReviewKit
@testable import PRReviewDesktop

final class SideBySideSurfaceRowsTests: XCTestCase {

    private let file = DiffParser.parse("""
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1,4 +1,4 @@
     keep
    -old one
    -old two
    +new one
     tail
    """)[0]

    func testPairsRemovalsWithAdditionsAndAliasesTheOldSide() throws {
        let displayRows = ReviewPresentation(endpoint: nil, pr: nil, files: [file], threads: [], drafts: [], viewed: []).diffRows(for: file)
        let id = { (index: Int) in displayRows.first { $0.row == Row.line(hunkIndex: 0, lineIndex: index) }!.id }

        let sbs = SideBySideSurfaceRows(file: file, displayRows: displayRows)

        XCTAssertEqual(sbs.rows.count, 5, "header, keep, old one + new one, old two alone, tail")
        XCTAssertEqual(sbs.pairs[id(3)], .init(hunk: 0, old: 1, new: 3, oldID: id(1), newID: id(3)))
        XCTAssertEqual(sbs.pairs[id(2)], .init(hunk: 0, old: 2, new: nil, oldID: id(2), newID: nil))
        XCTAssertEqual(sbs.aliases[id(1)], id(3))
        XCTAssertNil(sbs.aliases[id(2)], "a line without a partner anchors its own row")
        XCTAssertEqual(sbs.pairs[id(0)]?.old, 0)
        XCTAssertEqual(sbs.pairs[id(0)]?.new, 0)
    }

    func testContentHeightMatchesTheLaidOutRows() {
        let displayRows = ReviewPresentation(endpoint: nil, pr: nil, files: [file], threads: [], drafts: [], viewed: []).diffRows(for: file)
        let metrics = AppKitDiffLayoutMetrics.forFontSize(12)

        let laidOut = AppKitDiffRenderSnapshot(file: file, rows: displayRows, metrics: metrics, sideBySide: true).layout.contentHeight

        XCTAssertEqual(SideBySideSurfaceRows.contentHeight(file: file, displayRows: displayRows, metrics: metrics), laidOut)
    }
}
