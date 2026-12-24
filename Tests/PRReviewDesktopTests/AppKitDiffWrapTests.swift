import XCTest
@testable import PRReviewKit
@testable import PRReviewDesktop

final class AppKitDiffWrapTests: XCTestCase {
    private let long = String(repeating: "word ", count: 60)

    private func file() -> DiffFile {
        DiffParser.parse("""
        diff --git a/A.swift b/A.swift
        --- a/A.swift
        +++ b/A.swift
        @@ -1,2 +1,2 @@
         short
        -\(long)
        +short too

        """)[0]
    }

    private func snapshot(wrapsLines: Bool, sideBySide: Bool = false, width: CGFloat = 600) -> AppKitDiffRenderSnapshot {
        let file = file()
        let rows = ReviewPresentation(endpoint: nil, pr: nil, files: [file], threads: [], drafts: [], viewed: []).diffRows(for: file)
        return AppKitDiffRenderSnapshot(
            file: file, rows: rows, metrics: .forFontSize(12, wrapsLines: wrapsLines),
            sideBySide: sideBySide, viewportWidth: width
        )
    }

    private func height(ofLine index: Int, in snapshot: AppKitDiffRenderSnapshot) -> CGFloat? {
        snapshot.layout.rows.first { row in
            if case .line(_, let line) = row.row.row { return line == index }
            return false
        }?.height
    }

    func testUnwrappedLinesKeepOneLineHeight() {
        let snapshot = snapshot(wrapsLines: false)

        XCTAssertNil(snapshot.wrap)
        XCTAssertEqual(height(ofLine: 1, in: snapshot), 18)
    }

    func testALongLineGrowsOneLineHeightPerVisualLine() throws {
        let snapshot = snapshot(wrapsLines: true)
        let wrap = try XCTUnwrap(snapshot.wrap)
        let visualLines = wrap.starts(in: long).count

        XCTAssertGreaterThan(visualLines, 1)
        XCTAssertEqual(height(ofLine: 1, in: snapshot), CGFloat(visualLines) * 18)
        XCTAssertEqual(height(ofLine: 0, in: snapshot), 18, "a short line stays one line high")
    }

    func testANarrowerPaneWrapsToFewerColumns() throws {
        let wide = try XCTUnwrap(snapshot(wrapsLines: true, width: 900).wrap)
        let narrow = try XCTUnwrap(snapshot(wrapsLines: true, width: 500).wrap)

        XCTAssertLessThan(narrow.columns, wide.columns)
    }

    func testASideBySideRowIsAsTallAsItsLongerLine() throws {
        let snapshot = snapshot(wrapsLines: true, sideBySide: true)
        let wrap = try XCTUnwrap(snapshot.wrap)
        let pairRow = try XCTUnwrap(snapshot.layout.rows.first { snapshot.sideBySide?.pairs[$0.id]?.old == 1 })

        XCTAssertEqual(pairRow.height, CGFloat(wrap.starts(in: long).count) * 18)
    }
}
