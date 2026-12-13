import XCTest
import AppKit
@testable import PRReviewKit
@testable import PRReviewDesktop

/// Clicks on the AppKit side-by-side diff, in an unshown window.
@MainActor
final class SideBySideSurfaceClickTests: XCTestCase {

    func testClickingEachHalfOfAPairSelectsThatSidesLine() throws {
        _ = NSApplication.shared
        let file = DiffParser.parse("""
        diff --git a/A.swift b/A.swift
        --- a/A.swift
        +++ b/A.swift
        @@ -1,2 +1,2 @@
         keep
        -old
        +new
        """)[0]
        let store = ReviewSessionStore(service: GitHubClient(), persistence: ReviewPersistence.shared)
        store.review = ReviewPresentation(endpoint: nil, pr: nil, files: [file], threads: [], drafts: [], viewed: [])
        store.select(filePath: file.path)
        let rows = store.review!.diffRows(for: file)
        let id = { (index: Int) in rows.first { $0.row == Row.line(hunkIndex: 0, lineIndex: index) }!.id }
        let snapshot = AppKitDiffRenderSnapshot(file: file, rows: rows, sideBySide: true)
        let container = AppKitDiffSurfaceContainer(store: store, snapshot: snapshot)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        container.frame = NSRect(x: 0, y: 0, width: 800, height: 300)
        window.contentView = container
        container.layoutSubtreeIfNeeded()
        let surface = try XCTUnwrap(find(in: container))
        let pairRow = try XCTUnwrap(snapshot.layout.rows.first { $0.id == id(2) })
        func click(x: CGFloat) {
            let point = surface.convert(NSPoint(x: x, y: pairRow.originY + pairRow.height / 2), to: nil)
            surface.mouseDown(with: NSEvent.mouseEvent(
                with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )!)
        }

        click(x: 100)
        XCTAssertEqual(store.selection.rowID, id(1), "left half is the removed line")

        click(x: surface.bounds.width - 100)
        XCTAssertEqual(store.selection.rowID, id(2), "right half is the added line")
    }

    private func find(in view: NSView) -> NSView? {
        if String(describing: type(of: view)).contains("AppKitDiffSurfaceNSView") { return view }
        return view.subviews.lazy.compactMap(find(in:)).first
    }
}
