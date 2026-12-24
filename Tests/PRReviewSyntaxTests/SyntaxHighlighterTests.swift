import Foundation
@testable import PRReviewKit
@testable import PRReviewSyntax
import XCTest

final class SyntaxHighlighterTests: XCTestCase {
    private func file(_ path: String, _ lines: [(DiffLine.Kind, String)]) -> DiffFile {
        var old = 1
        var new = 1
        let diffLines = lines.map { kind, content -> DiffLine in
            defer {
                if kind != .added { old += 1 }
                if kind != .removed { new += 1 }
            }
            return DiffLine(kind: kind, content: content, oldLine: kind == .added ? nil : old, newLine: kind == .removed ? nil : new)
        }
        let hunk = DiffHunk(oldStart: 1, oldCount: old - 1, newStart: 1, newCount: new - 1, context: "", lines: diffLines)
        var file = DiffFile()
        file.oldPath = path
        file.newPath = path
        file.hunks = [hunk]
        return file
    }

    /// The kind painted over `token` on the given line, or nil when uncolored.
    private func kind(of token: String, line: Int, in syntax: FileSyntax, _ file: DiffFile, hunk: Int = 0) -> SyntaxKind? {
        let content = file.hunks[hunk].lines[line].content as NSString
        let range = content.range(of: token)
        XCTAssertNotEqual(range.location, NSNotFound, "\(token) not on line \(line)")
        return syntax.spans(hunk: hunk, line: line).first { NSIntersectionRange($0.range, range) == range }?.kind
    }

    func testSwiftKeywordsTypesStringsAndFunctions() throws {
        let diff = file("Sources/A.swift", [
            (.context, "struct Point {"),
            (.added, "    let label: String = \"origin\""),
            (.added, "    func move(by delta: Int) {}"),
            (.context, "}"),
        ])

        let syntax = try XCTUnwrap(SyntaxHighlighter.highlight(diff))

        XCTAssertEqual(kind(of: "struct", line: 0, in: syntax, diff), .keyword)
        XCTAssertEqual(kind(of: "String", line: 1, in: syntax, diff), .type)
        XCTAssertEqual(kind(of: "\"origin\"", line: 1, in: syntax, diff), .string)
        XCTAssertEqual(kind(of: "move", line: 2, in: syntax, diff), .function)
    }

    func testHunkOpeningOnALineCommentColorsIt() throws {
        let diff = file("Sources/SearchQuery.swift", [
            (.context, "    // search qualifiers, line 47"),
            (.context, "    public func searchQuery(filter: InboxFilter) -> String? {"),
            (.added, "        terms += filter.labels.map { \"label:\\\"\\($0)\\\"\" }"),
        ])

        let syntax = try XCTUnwrap(SyntaxHighlighter.highlight(diff))

        XCTAssertEqual(kind(of: "search qualifiers", line: 0, in: syntax, diff), .comment)
    }

    func testBlockCommentSpanningLinesColorsEveryLine() throws {
        let diff = file("main.go", [
            (.added, "/* first"),
            (.added, "   still a comment"),
            (.added, "*/ func main() {}"),
        ])

        let syntax = try XCTUnwrap(SyntaxHighlighter.highlight(diff))

        XCTAssertEqual(kind(of: "still a comment", line: 1, in: syntax, diff), .comment)
        XCTAssertEqual(kind(of: "func", line: 2, in: syntax, diff), .keyword)
    }

    func testPHPWithoutOpeningTagIsStillCode() throws {
        let diff = file("app/Service.php", [
            (.context, "    public function total(int $count): string"),
            (.context, "    {"),
            (.added, "        return \"n\" . $count;"),
            (.context, "    }"),
        ])

        let syntax = try XCTUnwrap(SyntaxHighlighter.highlight(diff))

        XCTAssertEqual(kind(of: "function", line: 0, in: syntax, diff), .keyword)
        XCTAssertEqual(kind(of: "return", line: 2, in: syntax, diff), .keyword)
        XCTAssertEqual(kind(of: "\"n\"", line: 2, in: syntax, diff), .string)
    }

    func testTypeScriptGetsJavaScriptHighlightsToo() throws {
        let diff = file("web/a.ts", [
            (.added, "export function f(a: number): string { return 'x' } // done"),
        ])

        let syntax = try XCTUnwrap(SyntaxHighlighter.highlight(diff))

        XCTAssertEqual(kind(of: "export", line: 0, in: syntax, diff), .keyword)
        XCTAssertEqual(kind(of: "number", line: 0, in: syntax, diff), .type)
        XCTAssertEqual(kind(of: "'x'", line: 0, in: syntax, diff), .string)
        XCTAssertEqual(kind(of: "// done", line: 0, in: syntax, diff), .comment)
    }

    func testCHeadersUseTheVendoredCQuery() throws {
        let diff = file("include/a.h", [
            (.added, "int main(void) { return 0; } // c"),
        ])

        let syntax = try XCTUnwrap(SyntaxHighlighter.highlight(diff))

        XCTAssertEqual(kind(of: "return", line: 0, in: syntax, diff), .keyword)
        XCTAssertEqual(kind(of: "// c", line: 0, in: syntax, diff), .comment)
    }

    func testRemovedAndAddedLinesParseOnTheirOwnSide() throws {
        let diff = file("a.py", [
            (.removed, "x = \"old"),
            (.added, "def f():"),
            (.context, "    return 1"),
        ])

        let syntax = try XCTUnwrap(SyntaxHighlighter.highlight(diff))

        XCTAssertEqual(kind(of: "def", line: 1, in: syntax, diff), .keyword)
        XCTAssertEqual(kind(of: "return", line: 2, in: syntax, diff), .keyword)
    }

    func testSpansUseUTF16OffsetsAfterWideCharacters() throws {
        let diff = file("a.js", [
            (.added, "const s = '😀'; const n = 42;"),
        ])

        let syntax = try XCTUnwrap(SyntaxHighlighter.highlight(diff))

        XCTAssertEqual(kind(of: "42", line: 0, in: syntax, diff), .number)
    }

    func testEveryLanguageLoadsItsQuery() {
        for language in SyntaxLanguage.allCases {
            XCTAssertNotNil(QueryStore.shared.query(for: language), "\(language)")
        }
    }

    func testUnknownExtensionHasNoSyntax() {
        XCTAssertNil(SyntaxHighlighter.highlight(file("notes.unknownext", [(.added, "plain")])))
    }

    func testPathsPickTheirLanguage() {
        XCTAssertEqual(SyntaxLanguage(path: "a/b.tsx"), .tsx)
        XCTAssertEqual(SyntaxLanguage(path: "dir/.zshrc"), .bash)
        XCTAssertEqual(SyntaxLanguage(path: "Gemfile"), .ruby)
        XCTAssertEqual(SyntaxLanguage(path: "README.MD"), .markdown)
    }
}
