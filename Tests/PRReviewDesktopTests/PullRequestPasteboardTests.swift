import AppKit
import XCTest
import PRReviewKit
@testable import PRReviewDesktop

final class PullRequestPasteboardTests: XCTestCase {
    private var pasteboard: NSPasteboard!

    override func setUp() {
        pasteboard = NSPasteboard(name: NSPasteboard.Name("PullRequestPasteboardTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
    }

    override func tearDown() {
        pasteboard.releaseGlobally()
    }

    private func found() -> String? {
        PullRequestPasteboard.endpoint(in: pasteboard).map { "\($0.owner)/\($0.repo)#\($0.number)" }
    }

    func testALinkSelectedInABrowserOpensItsHref() {
        pasteboard.setString("fix coupons #491", forType: .string)
        pasteboard.setString(#"<a href="https://github.com/acme/api/pull/491">fix coupons #491</a>"#, forType: .html)

        XCTAssertEqual(found(), "acme/api#491")
    }

    func testALinkInRichTextOpensItsHyperlink() {
        pasteboard.setString("fix coupons #491", forType: .string)
        let rtf = #"{\rtf1\ansi {\field{\*\fldinst{HYPERLINK "https://github.com/acme/api/pull/491"}}{\fldrslt fix coupons #491}}}"#
        pasteboard.setData(Data(rtf.utf8), forType: .rtf)

        XCTAssertEqual(found(), "acme/api#491")
    }

    func testThePlainTextWinsWhenItNamesAPullRequest() {
        pasteboard.setString("acme/web#8", forType: .string)
        pasteboard.setString(#"<a href="https://github.com/acme/api/pull/9">acme/web#8</a>"#, forType: .html)

        XCTAssertEqual(found(), "acme/web#8")
    }

    func testNothingWhenNoFlavourNamesAPullRequest() {
        pasteboard.setString("hello", forType: .string)
        pasteboard.setString("<b>hello</b>", forType: .html)

        XCTAssertNil(found())
    }
}
