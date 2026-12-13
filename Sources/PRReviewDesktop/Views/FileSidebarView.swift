import Foundation
import SwiftUI
import PRReviewKit

/// Collapsible file sidebar: native search, a folder tree, status letters, ±
/// counts, comment badges, binary/too-large markers, and viewed checkmarks.
public struct FileSidebarView: View {
    @ObservedObject public var store: ReviewSessionStore
    @Binding public var showCanvas: Bool
    @Binding public var focusSearch: Bool

    private static let canvasSelection = "__change_canvas__"
    /// Folder paths explicitly collapsed by the reviewer. All folders start
    /// expanded so a small PR remains as scannable as the previous flat list.
    @State private var collapsedFolderPaths: Set<String> = []
    /// The first result is a non-navigating visual target for an active file
    /// filter. It helps reviewers locate the best match without opening it.
    @State private var highlightedSearchPath: String?

    private enum SidebarFocusTarget: Hashable {
        case filter
        case fileList
    }

    @FocusState private var focusedControl: SidebarFocusTarget?

    public init(
        store: ReviewSessionStore,
        showCanvas: Binding<Bool>,
        focusSearch: Binding<Bool>
    ) {
        self.store = store
        self._showCanvas = showCanvas
        self._focusSearch = focusSearch
    }

    public var body: some View {
        let tree = FileSidebarTreeNode.build(from: store.filteredSidebarItems)
        let fileRows = FileSidebarTreeNode.visibleRows(of: tree, collapsed: collapsedFolderPaths)
        let menu = SidebarMenuContext(summary: store.sidebarSummary, shownFolderIDs: FileSidebarTreeNode.folderIDs(in: tree))

        VStack(spacing: 0) {
            fileFilter
            Divider()

            List(selection: Binding(
            get: { sidebarSelection },
            set: { selection in
                // `List` can invoke its selection binding while reconciling
                // its own view update. Publishing state synchronously here
                // causes SwiftUI's "Publishing changes from within view
                // updates" loop, especially when switching Canvas → file.
                // Defer the mutation one main-loop turn instead.
                DispatchQueue.main.async { applySidebarSelection(selection) }
            }
        )) {
            Section("Review") {
                Label {
                    HStack {
                        Text("Canvas")
                        Spacer()
                        Text("\(store.review?.files.count ?? 0)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                } icon: {
                    Image(systemName: "square.grid.3x3")
                }
                .tag(Self.canvasSelection)
                .listRowBackground(showCanvas ? Color.accentColor.opacity(0.12) : Color.clear)
                .accessibilityIdentifier("sidebar-change-canvas")
                .accessibilityLabel("Change canvas, \(store.review?.files.count ?? 0) files")
            }

            Section("Files") {
                if fileRows.isEmpty, store.hideViewedFiles, !store.isSidebarFiltered {
                    Label("Every file is viewed", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("sidebar-all-viewed")
                } else if fileRows.isEmpty, store.sidebarSearchIsInvalid {
                    Label("Not a valid regular expression", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("sidebar-invalid-regex")
                } else if fileRows.isEmpty {
                    Label("No matching files", systemImage: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("sidebar-no-file-matches")
                } else {
                    ForEach(fileRows) { row in
                        SidebarFileTreeRow(
                            store: store,
                            node: row.node,
                            depth: row.depth,
                            collapsedFolderPaths: $collapsedFolderPaths,
                            highlightedSearchPath: highlightedSearchPath,
                            menu: menu
                        )
                    }
                }
            }
            }
            .focusable()
            .focused($focusedControl, equals: .fileList)
            .onExitCommand { focusedControl = .filter }
            .accessibilityIdentifier("sidebar-file-list")
        }
        .onChange(of: store.sidebarSearch) { query in
            // Search results should never be hidden inside a folder that was
            // previously collapsed.
            let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedQuery.isEmpty {
                collapsedFolderPaths.removeAll()
                highlightedSearchPath = store.filteredSidebarItems.first?.path
            } else {
                highlightedSearchPath = nil
            }
        }
        .onChange(of: focusSearch) { shouldFocus in
            if shouldFocus { focusFileFilter() }
        }
        .onAppear { focusFileFilter() }
        .onReceive(NotificationCenter.default.publisher(for: .reviewCollapseAllFoldersRequest)) { note in
            guard targetsThisStore(note) else { return }
            collapsedFolderPaths = FileSidebarTreeNode.folderIDs(from: store.review?.sidebarItems ?? [])
        }
        .onReceive(NotificationCenter.default.publisher(for: .reviewExpandAllFoldersRequest)) { note in
            guard targetsThisStore(note) else { return }
            collapsedFolderPaths.removeAll()
        }
        .navigationTitle(showCanvas ? "Canvas" : "Files")
        .accessibilityIdentifier("file-sidebar")
    }

    /// Shift- and Command-click build a multi-selection that viewed marks act
    /// on; a single row focuses that file (or the canvas) as before.
    private var sidebarSelection: Set<String> {
        if store.selectedFilePaths.count > 1 { return store.selectedFilePaths }
        if showCanvas { return [Self.canvasSelection] }
        return store.selection.filePath.map { [$0] } ?? []
    }

    private func applySidebarSelection(_ selection: Set<String>) {
        // Folder rows can be selected too (with the keyboard or a click beside
        // the label); they are not files, so they never change the focus.
        let files = selection.filter { store.review?.fileIndexByPath[$0] != nil }
        if files.isEmpty, !selection.contains(Self.canvasSelection) {
            store.objectWillChange.send()
            return
        }
        if files.count > 1 {
            AppLog.info("selection", "Sidebar selected files count=\(files.count)")
            store.selectedFilePaths = files
        } else if let path = files.first {
            AppLog.info("selection", "Sidebar selected file path=\(path)")
            showCanvas = false
            store.select(filePath: path)
        } else if selection.contains(Self.canvasSelection) {
            store.selectedFilePaths = []
            guard !showCanvas else { return }
            AppLog.info("selection", "Sidebar selected change canvas")
            showCanvas = true
        }
    }

    private var fileFilter: some View {
        HStack(spacing: 7) {
            Menu {
                Picker("Match", selection: $store.sidebarSearchMode) {
                    ForEach(SidebarSearchMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: store.sidebarSearchMode.isRegex ? "text.magnifyingglass" : "magnifyingglass")
                    .foregroundStyle(store.sidebarSearchMode.isRegex ? Color.accentColor : .secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Match paths, or a regex on paths or changed lines")
            .accessibilityLabel("Filter by \(store.sidebarSearchMode.title)")
            .accessibilityIdentifier("sidebar-filter-mode")

            TextField(store.sidebarSearchMode.placeholder, text: $store.sidebarSearch)
                .textFieldStyle(.plain)
                .foregroundStyle(store.sidebarSearchIsInvalid ? Color.red : Color.primary)
                .focused($focusedControl, equals: .filter)
                .onSubmit { focusHighlightedFileList() }
                .accessibilityIdentifier("sidebar-file-filter")

            if !store.sidebarSearch.isEmpty {
                Button {
                    store.sidebarSearch = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear file filter")
            }

            Button {
                store.hideViewedFiles.toggle()
            } label: {
                Image(systemName: store.hideViewedFiles ? "eye.slash" : "eye")
                    .foregroundStyle(store.hideViewedFiles ? Color.accentColor : .secondary)
            }
            .buttonStyle(.borderless)
            .help(store.hideViewedFiles ? "Show viewed files" : "Hide viewed files")
            .accessibilityLabel(store.hideViewedFiles ? "Show viewed files" : "Hide viewed files")
            .accessibilityIdentifier("sidebar-hide-viewed")

            collapseAllButton

            StatusFilterMenu(store: store)

            BulkViewedMenu(store: store)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    /// Collapses every folder, or expands them all once everything is folded.
    private var collapseAllButton: some View {
        let all = store.sidebarSummary.allFolderIDs
        let allCollapsed = !all.isEmpty && all.isSubset(of: collapsedFolderPaths)
        return Button {
            collapsedFolderPaths = allCollapsed ? [] : all
        } label: {
            Image(systemName: allCollapsed ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .disabled(all.isEmpty)
        .help(allCollapsed ? "Expand all folders" : "Collapse all folders")
        .accessibilityLabel(allCollapsed ? "Expand all folders" : "Collapse all folders")
        .accessibilityIdentifier("sidebar-collapse-all")
    }

    private func focusFileFilter() {
        guard focusSearch else { return }
        // The sidebar can be constructed one layout pass after Cmd-F reveals
        // it, so defer setting focus until its native text field is attached.
        DispatchQueue.main.async {
            focusedControl = .filter
            focusSearch = false
        }
    }

    private func focusHighlightedFileList() {
        guard let path = highlightedSearchPath else { return }
        // List keyboard focus follows its selection. Select the filtered match
        // first so Return targets that row rather than the Canvas row.
        showCanvas = false
        store.select(filePath: path)
        focusedControl = .fileList
    }

    private func targetsThisStore(_ note: Notification) -> Bool {
        guard let target = note.object as? ReviewSessionStore else { return true }
        return target === store
    }
}

/// One row of the sidebar's folder tree, indented by its depth. Folders
/// toggle on click; their contents are separate rows (see `FileSidebarRow`).
private struct SidebarFileTreeRow: View {
    @ObservedObject var store: ReviewSessionStore
    let node: FileSidebarTreeNode
    let depth: Int
    @Binding var collapsedFolderPaths: Set<String>
    let highlightedSearchPath: String?
    let menu: SidebarMenuContext

    private static let indent: CGFloat = 14

    var body: some View {
        if let item = node.item {
            let isBestSearchMatch = item.path == highlightedSearchPath
            SidebarFileItemRow(store: store, item: item, displayName: node.name, counts: menu.counts)
                // Lines files up with their folder's name, past the chevron.
                .padding(.leading, CGFloat(depth) * Self.indent + (depth > 0 ? Self.indent : 0))
                .tag(item.path)
                .listRowBackground(isBestSearchMatch ? Color.accentColor.opacity(0.18) : Color.clear)
                .accessibilityIdentifier("sidebar-row-\(item.path)")
                .accessibilityHint(isBestSearchMatch ? "Best matching file for the active filter" : "")
        } else {
            HStack(spacing: 4) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(folderExpansion.wrappedValue ? 90 : 0))
                    .frame(width: 10)
                folderLabel
            }
            .padding(.leading, CGFloat(depth) * Self.indent)
            .contentShape(Rectangle())
            .onTapGesture(perform: toggleFolderExpansion)
            .contextMenu {
                let scope = BulkViewedScope.folder(node.path)
                let unviewed = menu.counts.unviewed(inFolder: node.path)
                if unviewed > 0 {
                    Button("Mark \(node.name) Viewed (\(unviewed))" as String) { store.setViewed(scope, viewed: true) }
                }
                if unviewed < node.fileCount {
                    Button("Mark \(node.name) Unviewed" as String) { store.setViewed(scope, viewed: false) }
                }
                Divider()
                Button(folderExpansion.wrappedValue ? "Collapse \(node.name)" : "Expand \(node.name)" as String) {
                    toggleFolderExpansion()
                }
                let siblings = FileSidebarTreeNode.siblingFolderIDs(of: node.path, among: menu.shownFolderIDs)
                if siblings.count > 1 {
                    Button("Collapse \(node.name) and Sibling Folders" as String) { collapsedFolderPaths.formUnion(siblings) }
                    Button("Expand \(node.name) and Sibling Folders" as String) { collapsedFolderPaths.subtract(siblings) }
                }
                Button("Collapse All Folders" as String) { collapsedFolderPaths = menu.allFolderIDs }
                Button("Expand All Folders" as String) { collapsedFolderPaths.removeAll() }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sidebar-folder-\(node.path)")
            .accessibilityLabel("\(node.name), folder, \(node.fileCount) \(node.fileCount == 1 ? "file" : "files")")
            .accessibilityValue(folderExpansion.wrappedValue ? "expanded" : "collapsed")
            .accessibilityAddTraits(.isButton)
        }
    }

    private var folderExpansion: Binding<Bool> {
        Binding(
            get: { !collapsedFolderPaths.contains(node.id) },
            set: { isExpanded in
                if isExpanded {
                    collapsedFolderPaths.remove(node.id)
                } else {
                    collapsedFolderPaths.insert(node.id)
                }
            }
        )
    }

    private var folderLabel: some View {
        Label {
            HStack {
                Text(node.name)
                    .fontWeight(.medium)
                Spacer(minLength: 4)
                Text("\(node.fileCount)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        } icon: {
            Image(systemName: folderExpansion.wrappedValue ? "folder.fill" : "folder")
                .foregroundStyle(.secondary)
        }
    }

    private func toggleFolderExpansion() {
        folderExpansion.wrappedValue.toggle()
    }
}

/// Preserves the metadata and context menu from the old flat row while the
/// tree supplies its concise, folder-relative display name.
private struct SidebarFileItemRow: View {
    @ObservedObject var store: ReviewSessionStore
    let item: FileSidebarItem
    let displayName: String
    let counts: SidebarViewedCounts

    var body: some View {
        HStack(spacing: 6) {
            Text(item.statusLetter)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(statusColor)
                .frame(width: 14)
                .accessibilityLabel("status \(item.statusLetter)")

            Text(title)
                .font(.system(size: 12, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)

            Spacer(minLength: 4)

            if item.isBinary {
                Text("B").font(.caption2).foregroundStyle(.secondary)
                    .accessibilityLabel("binary")
            }
            if item.tooLarge {
                Text("!").font(.caption2).foregroundStyle(.orange)
                    .accessibilityLabel("diff too large")
            }
            if item.threadCount > 0 {
                Text("● \(item.threadCount)")
                    .font(.caption2)
                    .foregroundStyle(.purple)
                    .accessibilityLabel("\(item.threadCount) comments")
            }
            if item.isViewed {
                Image(systemName: "checkmark")
                    .font(.caption2)
                    .foregroundStyle(.green)
                    .accessibilityLabel("viewed")
            }
            if let additions = item.additions, let deletions = item.deletions {
                Text(verbatim: "+\(additions) −\(deletions)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else {
                Text("--")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("counts unavailable")
            }
        }
        .padding(.vertical, 1)
        .contextMenu {
            let targets = store.viewedMenuTargets(for: item.path)
            if targets.count > 1 {
                let scope = BulkViewedScope.paths(targets)
                let unviewed = store.viewedChangeCount(scope, viewed: true)
                if unviewed > 0 {
                    Button("Mark \(unviewed) Selected Files Viewed" as String) { store.setViewed(scope, viewed: true) }
                }
                if unviewed < targets.count {
                    Button("Mark Selected Files Unviewed" as String) { store.setViewed(scope, viewed: false) }
                }
            } else {
                Button(item.isViewed ? "Mark Unviewed" : "Mark Viewed") {
                    store.toggleViewed(filePath: item.path)
                }
            }
            if let ext = BulkViewedScope.fileExtension(of: item.path) {
                let scope = BulkViewedScope.fileExtension(ext)
                let count = counts.unviewed(withExtension: ext)
                if count > 0 {
                    Button("Mark All .\(ext) Files Viewed (\(count))" as String) {
                        store.setViewed(scope, viewed: true)
                    }
                }
            }
            let sameChange = store.filesWithSameChange(as: item.path)
            if !sameChange.isEmpty {
                let unviewed = store.viewedChangeCount(.paths(sameChange), viewed: true)
                if sameChange.count > 1, unviewed > 0 {
                    Button("Mark \(unviewed) Files With the Same Change Viewed" as String) {
                        store.setViewed(.paths(sameChange), viewed: true)
                    }
                }
                Button("Mark Files With a Similar Change Viewed" as String) {
                    store.markSimilarChangeViewed(to: item.path)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.path), status \(item.statusLetter)\(item.threadCount > 0 ? ", \(item.threadCount) comments" : "")\(item.isViewed ? ", viewed" : "")")
    }

    private var title: String {
        guard let oldPath = item.oldPath, oldPath != item.path, item.statusLetter == "R" else {
            return displayName
        }
        let oldName = oldPath.split(separator: "/").last.map(String.init) ?? oldPath
        return oldName == displayName ? oldPath : "\(oldName) → \(displayName)"
    }

    private var statusColor: SwiftUI.Color {
        switch item.statusLetter {
        case "A": return .green
        case "D": return .red
        case "R": return .blue
        default: return .secondary
        }
    }
}

/// One sidebar row. The tree is shown as a flat list with indentation
/// rather than nested disclosure groups: SwiftUI's outline list can trip an
/// internal assertion and crash while collapsing nested folders.
struct FileSidebarRow: Identifiable {
    let node: FileSidebarTreeNode
    let depth: Int

    var id: String { node.id }
}

/// A lightweight, pure representation of the sidebar tree. Its builder runs
/// over the already filtered items, so each visible folder contains only the
/// matching files and exposes an accurate badge count.
/// Unviewed files per folder (at any depth) and per extension, counted in
/// one pass so row menus do not each scan every file of a big pull request.
struct SidebarViewedCounts {
    private var byFolder: [String: Int] = [:]
    private var byExtension: [String: Int] = [:]

    init(items: [FileSidebarItem]) {
        for item in items where !item.isViewed {
            FileSidebarTreeNode.forEachFolder(of: item.path) { byFolder[String($0), default: 0] += 1 }
            if let ext = BulkViewedScope.fileExtension(of: item.path) {
                byExtension[ext, default: 0] += 1
            }
        }
    }

    func unviewed(inFolder folder: String) -> Int { byFolder[folder] ?? 0 }

    func unviewed(withExtension ext: String) -> Int { byExtension[ext] ?? 0 }
}

/// Counts and folders over every file of the review, cached by the store.
struct SidebarSummary {
    let counts: SidebarViewedCounts
    let allFolderIDs: Set<String>

    init(items: [FileSidebarItem]) {
        counts = SidebarViewedCounts(items: items)
        allFolderIDs = FileSidebarTreeNode.folderIDs(from: items)
    }
}

/// What the row menus need, gathered once per sidebar render.
struct SidebarMenuContext {
    let counts: SidebarViewedCounts
    let allFolderIDs: Set<String>
    let shownFolderIDs: Set<String>

    init(summary: SidebarSummary, shownFolderIDs: Set<String>) {
        counts = summary.counts
        allFolderIDs = summary.allFolderIDs
        self.shownFolderIDs = shownFolderIDs
    }
}

struct FileSidebarTreeNode: Identifiable, Equatable {
    let id: String
    let path: String
    let name: String
    let item: FileSidebarItem?
    let children: [FileSidebarTreeNode]
    let fileCount: Int

    static func build(from items: [FileSidebarItem]) -> [FileSidebarTreeNode] {
        build(items.map { Entry(components: pathComponents($0.path), item: $0) }, depth: 0, folderPath: "")
    }

    /// The rows the sidebar shows, depth first, skipping what is inside a
    /// collapsed folder.
    static func visibleRows(of tree: [FileSidebarTreeNode], collapsed: Set<String>) -> [FileSidebarRow] {
        var rows: [FileSidebarRow] = []
        func walk(_ nodes: [FileSidebarTreeNode], depth: Int) {
            for node in nodes {
                rows.append(FileSidebarRow(node: node, depth: depth))
                if node.item == nil, !collapsed.contains(node.id) {
                    walk(node.children, depth: depth + 1)
                }
            }
        }
        walk(tree, depth: 0)
        return rows
    }

    /// File paths in the order the tree lists them: folders first, by name.
    static func orderedPaths(from items: [FileSidebarItem]) -> [String] {
        func walk(_ nodes: [FileSidebarTreeNode]) -> [String] {
            nodes.flatMap { $0.item.map { [$0.path] } ?? walk($0.children) }
        }
        return walk(build(from: items))
    }

    /// The folders sharing `folderPath`'s parent, the folder itself included,
    /// picked from an already collected set of folder IDs.
    static func siblingFolderIDs(of folderPath: String, among folderIDs: Set<String>) -> Set<String> {
        let parent = folderPath.split(separator: "/").dropLast()
        return folderIDs.filter { id in
            id.dropFirst("folder:".count).split(separator: "/").dropLast() == parent
        }
    }

    /// IDs for every folder in the complete (unfiltered) sidebar tree. The
    /// menu command uses these to make Collapse All deterministic even while
    /// a search result is narrowing the visible branches. Read straight off
    /// the paths: building the tree sorts every level, which is the slow part.
    static func folderIDs(from items: [FileSidebarItem]) -> Set<String> {
        var identifiers: Set<String> = []
        for item in items {
            forEachFolder(of: item.path) { identifiers.insert("folder:" + $0) }
        }
        return identifiers
    }

    /// Folder IDs of an already built tree, without rescanning the paths.
    static func folderIDs(in tree: [FileSidebarTreeNode]) -> Set<String> {
        var identifiers: Set<String> = []
        func collect(_ nodes: [FileSidebarTreeNode]) {
            for node in nodes where node.item == nil {
                identifiers.insert(node.id)
                collect(node.children)
            }
        }
        collect(tree)
        return identifiers
    }

    /// Calls `body` with each folder above `path`, outermost first, as a
    /// slice of the path itself (`a`, then `a/b` for `a/b/c.swift`).
    static func forEachFolder(of path: String, _ body: (Substring) -> Void) {
        var index = path.startIndex
        while let slash = path[index...].firstIndex(of: "/") {
            if slash > path.startIndex, path[path.index(before: slash)] != "/" {
                body(path[..<slash])
            }
            index = path.index(after: slash)
        }
    }

    /// A path split once, so deeper levels do not split it again.
    private struct Entry {
        let components: [String]
        let item: FileSidebarItem
    }

    private static func build(
        _ entries: [Entry],
        depth: Int,
        folderPath: String
    ) -> [FileSidebarTreeNode] {
        var folderGroups: [String: [Entry]] = [:]
        var fileEntries: [Entry] = []
        for entry in entries {
            if entry.components.count > depth + 1 {
                folderGroups[entry.components[depth], default: []].append(entry)
            } else {
                fileEntries.append(entry)
            }
        }

        let folders = folderGroups.keys
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { name in
                let descendants = folderGroups[name] ?? []
                let path = folderPath.isEmpty ? name : "\(folderPath)/\(name)"
                return FileSidebarTreeNode(
                    id: "folder:\(path)",
                    path: path,
                    name: name,
                    item: nil,
                    children: build(descendants, depth: depth + 1, folderPath: path),
                    fileCount: descendants.count
                )
            }

        let files = fileEntries
            .sorted { $0.item.path.localizedStandardCompare($1.item.path) == .orderedAscending }
            .map { entry in
                FileSidebarTreeNode(
                    id: "file:\(entry.item.path)",
                    path: entry.item.path,
                    name: entry.components.last ?? entry.item.path,
                    item: entry.item,
                    children: [],
                    fileCount: 1
                )
            }

        // Folders first mirrors Finder/Xcode source lists and makes the
        // hierarchy visually scannable before root-level files.
        return folders + files
    }

    private static func pathComponents(_ path: String) -> [String] {
        path.split(separator: "/").map(String.init)
    }
}

/// Entries that would change nothing are hidden.
private struct BulkViewedMenu: View {
    @ObservedObject var store: ReviewSessionStore

    var body: some View {
        Menu {
            let filtered = store.isSidebarFiltered ? BulkViewedScope.paths(store.filteredSidebarItems.map(\.path)) : nil
            if let filtered {
                entry("Files Matching Filter", filtered)
            }
            entry("All Files", .all)
            entry("Deleted Files", .deleted)
            entry("Renamed Without Changes", .pureRenames)
            Divider()
            if let filtered, store.viewedChangeCount(filtered, viewed: false) > 0 {
                Button("Unmark Files Matching Filter" as String) { store.setViewed(filtered, viewed: false) }
            }
            Button("Unmark All" as String) { store.setViewed(.all, viewed: false) }
                .disabled(store.viewedChangeCount(.all, viewed: false) == 0)
        } label: {
            Image(systemName: "checkmark.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Mark files viewed in bulk")
        .accessibilityIdentifier("sidebar-bulk-viewed")
    }

    @ViewBuilder
    private func entry(_ title: String, _ scope: BulkViewedScope) -> some View {
        let count = store.viewedChangeCount(scope, viewed: true)
        if count > 0 {
            Button("Mark \(title) Viewed (\(count))" as String) { store.setViewed(scope, viewed: true) }
        }
    }
}

/// Narrows the sidebar to added, modified, deleted or renamed files; with
/// the bulk viewed menu, that marks e.g. every deleted file in two clicks.
private struct StatusFilterMenu: View {
    @ObservedObject var store: ReviewSessionStore

    var body: some View {
        Menu {
            ForEach(FileStatus.allCases, id: \.self) { status in
                let count = store.review?.sidebarItems.filter { $0.statusLetter == status.letter }.count ?? 0
                Toggle("\(status.rawValue.capitalized) (\(count))" as String, isOn: Binding(
                    get: { store.statusFilter.contains(status) },
                    set: { on in
                        if on { store.statusFilter.insert(status) } else { store.statusFilter.remove(status) }
                    }
                ))
                .disabled(count == 0 && !store.statusFilter.contains(status))
            }
            Divider()
            Button("Show All Statuses" as String) { store.statusFilter = [] }
                .disabled(store.statusFilter.isEmpty)
        } label: {
            Image(systemName: store.statusFilter.isEmpty
                  ? "line.3.horizontal.decrease.circle"
                  : "line.3.horizontal.decrease.circle.fill")
                .foregroundStyle(store.statusFilter.isEmpty ? Color.secondary : Color.accentColor)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Show only added, modified, deleted or renamed files")
        .accessibilityIdentifier("sidebar-status-filter")
    }
}
