import SwiftUI
import AppKit
import PRReviewKit

/// Which overview the window shows when no single file is focused.
public enum OverviewMode: String {
    case canvas
    case list

    public static let key = "PRReview.overviewMode"
}

/// The "List" overview: every file's diff in one scroll, GitHub's "Files
/// changed" page. Each file has a pinned header with its Viewed checkbox and
/// folds away; rows are the same ones the focused diff renders, so comments,
/// threads and hidden-line expansion work here too.
struct StackedDiffsView: View {
    @ObservedObject var store: ReviewSessionStore
    let files: [DiffFile]
    let presentation: DiffPresentation
    @Binding var showCanvas: Bool
    @AppStorage(DiffTextSize.key) private var diffFontSize = Double(DiffTextSize.defaultSize)
    @AppStorage(DiffLineWrapping.key) private var wrapsLines = false

    var body: some View {
        // An NSTableView builds only the rows on screen and reuses them; a
        // SwiftUI List builds every file up front and a LazyVStack keeps each
        // row it ever built, about 0.1 MB per file of a big pull request.
        StackedDiffsTable(
            store: store,
            files: files,
            sideBySide: presentation == .sideBySide,
            fontSize: CGFloat(diffFontSize),
            wrapsLines: wrapsLines,
            collapsed: Set(files.filter(store.isCollapsedInList).map(\.path)),
            header: header(for:)
        )
        .accessibilityIdentifier("stacked-diffs")
    }

    /// Plain values rather than the store, so a header does not re-render on
    /// every unrelated store change, and the comment count is a lookup rather
    /// than a scan of every file.
    private func header(for file: DiffFile) -> StackedFileHeader {
        let review = store.review
        let comments = review?.fileIndexByPath[file.path].map { review?.sidebarItems[$0].threadCount ?? 0 } ?? 0
        return StackedFileHeader(
            path: file.path,
            statusLetter: file.status.letter,
            additions: file.additions,
            deletions: file.deletions,
            collapsed: store.isCollapsedInList(file),
            isViewed: review?.viewed.contains(file.path) ?? false,
            comments: comments,
            toggleCollapsed: { store.toggleCollapsedInList(file) },
            toggleViewed: { store.toggleViewedInList(file) },
            open: {
                store.select(filePath: file.path)
                showCanvas = false
            }
        )
    }
}

private struct StackedFileHeader: View {
    let path: String
    let statusLetter: String
    let additions: Int
    let deletions: Int
    let collapsed: Bool
    let isViewed: Bool
    let comments: Int
    let toggleCollapsed: () -> Void
    let toggleViewed: () -> Void
    let open: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggleCollapsed) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(collapsed ? 0 : 90))
                    Text(statusLetter)
                        .font(.system(.caption, design: .monospaced).weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(path)
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(collapsed ? "Show this file's changes" : "Hide this file's changes")
            .accessibilityIdentifier("stacked-file-toggle-\(path)")
            Spacer(minLength: 8)
            Text(verbatim: "+\(additions) -\(deletions)")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
            if comments > 0 {
                Label(String(comments), systemImage: "bubble.left")
                    .font(.caption)
                    .foregroundStyle(.purple)
            }
            Toggle("Viewed", isOn: Binding(get: { isViewed }, set: { _ in toggleViewed() }))
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("stacked-file-viewed-\(path)")
            Button("Open", action: open)
                .help("Open this file's focused diff")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// The List overview's rows: each file's header (a floating group row) and,
/// unless folded, its diff on the AppKit surface.
private struct StackedDiffsTable: NSViewRepresentable {
    let store: ReviewSessionStore
    let files: [DiffFile]
    let sideBySide: Bool
    let fontSize: CGFloat
    let wrapsLines: Bool
    let collapsed: Set<String>
    let header: (DiffFile) -> StackedFileHeader

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
        table.addTableColumn(NSTableColumn(identifier: .init("file")))
        table.headerView = nil
        table.style = .plain
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        table.floatsGroupRows = true
        table.backgroundColor = .textBackgroundColor
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        context.coordinator.table = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.update(self)
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        enum Entry: Equatable {
            case header(Int)
            case body(Int)
        }

        weak var table: NSTableView?
        private var config: StackedDiffsTable?
        private var entries: [Entry] = []
        private var heights: [String: CGFloat] = [:]
        private static let headerHeight: CGFloat = 38
        private static let noticeHeight: CGFloat = 32

        func update(_ next: StackedDiffsTable) {
            let previous = config
            config = next
            let nextEntries = next.files.indices.flatMap { index -> [Entry] in
                next.collapsed.contains(next.files[index].path) ? [.header(index)] : [.header(index), .body(index)]
            }
            let layoutChanged = previous == nil || previous!.sideBySide != next.sideBySide || previous!.fontSize != next.fontSize
                || previous!.wrapsLines != next.wrapsLines
                || previous!.files.map(\.path) != next.files.map(\.path)
            if layoutChanged { heights.removeAll() }
            guard let table else { return }
            if layoutChanged || nextEntries != entries {
                entries = nextEntries
                table.reloadData()
                return
            }
            // Same rows: refresh the ones on screen (viewed marks, selection,
            // threads) without rebuilding the table.
            let visible = table.rows(in: table.visibleRect)
            for row in visible.location..<(visible.location + visible.length) {
                configure(table.view(atColumn: 0, row: row, makeIfNecessary: false), row: row)
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

        func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
            if case .header = entries[row] { return true }
            return false
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            guard let config else { return 1 }
            switch entries[row] {
            case .header:
                return Self.headerHeight
            case .body(let index):
                let file = config.files[index]
                guard Self.hasDiff(file) else { return Self.noticeHeight }
                if let height = heights[file.path] { return height }
                // The table asks for every row's height up front, so this sums
                // row heights instead of laying each file out; a comment that
                // grows once on screen reports its new height.
                let metrics = AppKitDiffLayoutMetrics.forFontSize(config.fontSize, wrapsLines: config.wrapsLines)
                let rows = config.store.review?.diffRows(for: file) ?? []
                // Wrapped heights depend on the table's width, so those files
                // are laid out; the rest only sum their rows.
                let height = config.wrapsLines
                    ? AppKitDiffRenderSnapshot(
                        file: file, rows: rows, metrics: metrics, sideBySide: config.sideBySide,
                        viewportWidth: tableView.bounds.width
                    ).layout.contentHeight + 1
                    : config.sideBySide
                    ? SideBySideSurfaceRows.contentHeight(file: file, displayRows: rows, metrics: metrics) + 1
                    : rows.reduce(1) { $0 + metrics.height(for: $1.row) }
                heights[file.path] = height
                return height
            }
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            PlainRowView()
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let config else { return nil }
            let view: NSView
            switch entries[row] {
            case .header:
                view = tableView.makeView(withIdentifier: .init("header"), owner: nil)
                    ?? NSHostingView(rootView: AnyView(EmptyView()))
            case .body(let index):
                if Self.hasDiff(config.files[index]) {
                    view = tableView.makeView(withIdentifier: .init("diff"), owner: nil) ?? makeSurface(config, file: config.files[index])
                } else {
                    view = tableView.makeView(withIdentifier: .init("notice"), owner: nil)
                        ?? NSHostingView(rootView: AnyView(EmptyView()))
                }
            }
            configure(view, row: row)
            return view
        }

        private func makeSurface(_ config: StackedDiffsTable, file: DiffFile) -> NSView {
            let surface = AppKitDiffSurfaceContainer(
                store: config.store,
                snapshot: AppKitDiffRenderSnapshot(
                    file: file,
                    rows: config.store.review?.diffRows(for: file) ?? [],
                    metrics: .forFontSize(config.fontSize, wrapsLines: config.wrapsLines),
                    sideBySide: config.sideBySide
                ),
                embedded: true
            )
            surface.identifier = .init("diff")
            return surface
        }

        private func configure(_ view: NSView?, row: Int) {
            guard let view, let config, entries.indices.contains(row) else { return }
            switch entries[row] {
            case .header(let index):
                guard let hosting = view as? NSHostingView<AnyView> else { return }
                hosting.identifier = .init("header")
                hosting.rootView = AnyView(config.header(config.files[index]))
            case .body(let index):
                let file = config.files[index]
                if let surface = view as? AppKitDiffSurfaceContainer {
                    surface.reload(
                        store: config.store,
                        file: file,
                        rows: config.store.review?.diffRows(for: file) ?? [],
                        metrics: .forFontSize(config.fontSize, wrapsLines: config.wrapsLines),
                        sideBySide: config.sideBySide
                    )
                    surface.onHeightChange = { [weak self] height in self?.heightChanged(path: file.path, to: height + 1) }
                    let height = surface.contentHeight + 1
                    DispatchQueue.main.async { [weak self] in self?.heightChanged(path: file.path, to: height) }
                } else if let hosting = view as? NSHostingView<AnyView> {
                    hosting.identifier = .init("notice")
                    hosting.rootView = AnyView(
                        Text(file.isBinary ? "Binary file" : file.tooLarge ? "Diff too large to show" : "No textual changes")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                    )
                }
            }
        }

        private func heightChanged(path: String, to height: CGFloat) {
            guard heights[path] != height, let table, let config else { return }
            heights[path] = height
            if let row = entries.firstIndex(where: { if case .body(let i) = $0 { return config.files[i].path == path } else { return false } }) {
                table.noteHeightOfRows(withIndexesChanged: IndexSet(integer: row))
            }
        }

        private static func hasDiff(_ file: DiffFile) -> Bool {
            !(file.isBinary || file.tooLarge || file.hunks.isEmpty)
        }
    }

    /// No selection or group-row styling: the header draws its own bar.
    private final class PlainRowView: NSTableRowView {
        override func drawBackground(in dirtyRect: NSRect) {}
        override func drawSelection(in dirtyRect: NSRect) {}
        override func drawSeparator(in dirtyRect: NSRect) {}
    }
}
