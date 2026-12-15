import XCTest
import AppKit
@testable import PRReviewDesktop

final class MonospacedFontTests: XCTestCase {

    func testFontsAreMadeOncePerSizeAndWeight() {
        let first = MonospacedFont.font(ofSize: 12, weight: .medium)

        XCTAssertEqual(first.pointSize, 12)
        XCTAssertTrue(first === MonospacedFont.font(ofSize: 12, weight: .medium))
        XCTAssertFalse(first === MonospacedFont.font(ofSize: 12, weight: .regular))
    }

    func testANilFontSwiftThinksIsNonOptionalIsDetected() {
        let missing = unsafeBitCast(0, to: NSFont.self)

        XCTAssertTrue(MonospacedFont.isMissing(missing))
        XCTAssertFalse(MonospacedFont.isMissing(MonospacedFont.font(ofSize: 12, weight: .regular)))
    }
}
