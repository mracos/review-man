import XCTest
import PRReviewKit
@testable import PRReviewDesktop

final class DiffGutterTests: XCTestCase {
    func testGutterTextPadsBothColumnsToTheDigitWidth() {
        let added = DiffLine(kind: .added, content: "x", oldLine: nil, newLine: 42)
        let removed = DiffLine(kind: .removed, content: "x", oldLine: 7, newLine: nil)

        XCTAssertEqual(added.gutterText(digits: 4), "       42 +")
        XCTAssertEqual(removed.gutterText(digits: 4), "   7      -")
    }
}
