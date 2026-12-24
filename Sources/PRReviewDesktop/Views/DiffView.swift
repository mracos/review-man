import SwiftUI
import PRReviewKit

/// The available presentations for a textual file diff.
public enum DiffPresentation: String, CaseIterable, Identifiable {
    case unified
    case sideBySide

    public var id: Self { self }

    public var title: String {
        switch self {
        case .unified: return "Unified"
        case .sideBySide: return "Side by Side"
        }
    }
}

/// The diff pane for one file: the AppKit diff surface, or an empty state for
/// binary, too-large and unchanged files.
public struct DiffView: View {
    @ObservedObject public var store: ReviewSessionStore
    public let file: DiffFile
    @Binding public var presentation: DiffPresentation
    @AppStorage(DiffTextSize.key) private var diffFontSize = Double(DiffTextSize.defaultSize)
    @AppStorage(DiffLineWrapping.key) private var wrapsLines = false

    public init(store: ReviewSessionStore, file: DiffFile, presentation: Binding<DiffPresentation>) {
        self.store = store
        self.file = file
        _presentation = presentation
    }

    public var body: some View {
        content.environment(\.diffFontSize, CGFloat(diffFontSize))
    }

    @ViewBuilder
    private var content: some View {
        if file.isBinary {
            EmptyStateView(
                icon: "doc.zipper",
                title: "Binary file",
                message: "\(file.path) cannot be displayed as a diff."
            )
            .accessibilityIdentifier("binary-file-state")
        } else if file.tooLarge {
            EmptyStateView(
                icon: "exclamationmark.triangle",
                title: "Diff too large",
                message: "\(file.path) exceeded the fetch limit and its patch is unavailable."
            )
            .accessibilityIdentifier("too-large-file-state")
        } else if file.hunks.isEmpty {
            EmptyStateView(
                icon: "doc",
                title: "No changes in this file",
                message: "\(file.path) has no textual changes to display."
            )
            .accessibilityIdentifier("empty-file-state")
        } else {
            AppKitDiffSurfaceView(
                store: store, file: file, fontSize: CGFloat(diffFontSize),
                sideBySide: presentation == .sideBySide, wrapsLines: wrapsLines
            )
            .accessibilityIdentifier("diff-pane-appkit-surface")
            .onAppear { diffDidAppear() }
            .onDisappear { store.performance.diffDidDisappear(path: file.path) }
        }
    }

    private func diffDidAppear() {
        store.performance.diffDidAppear(
            path: file.path,
            lineCount: file.lineCount,
            rowCount: displayRows().count,
            hunkCount: file.hunks.count
        )
    }

    private func displayRows() -> [DiffDisplayRow] {
        if file.isBinary || file.tooLarge { return [] }
        guard let review = store.review else { return [] }
        return review.diffRows(for: file)
    }
}

/// Empty / binary / too-large detail state.
public struct EmptyStateView: View {
    public let icon: String
    public let title: String
    public let message: String

    public init(icon: String, title: String, message: String) {
        self.icon = icon
        self.title = title
        self.message = message
    }

    public var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            if !message.isEmpty {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("diff-empty-state")
    }
}
