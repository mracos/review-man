import SwiftUI
import PRReviewKit

/// An inline thread card: active (accent), resolved (dimmed), or outdated
/// (under the outdated header). Reply and resolve controls (Phase 6).
public struct ThreadCardView: View {
    @ObservedObject public var store: ReviewSessionStore
    public let thread: PRThread

    public init(store: ReviewSessionStore, thread: PRThread) {
        self.store = store
        self.thread = thread
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(accentColor)
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 3) {
                    let root = thread.rootComment
                    Text("\(root?.author ?? "?") · \(root.map { timeAgo($0.createdAt) } ?? "")\(thread.isResolved ? " · resolved" : "")")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(thread.isResolved ? .secondary : .primary)
                    ForEach(Array(thread.comments.enumerated()), id: \.offset) { _, comment in
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(comment.author) · \(timeAgo(comment.createdAt))")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            Text(comment.body)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(4)
                        }
                    }
                    if !thread.isOutdated {
                        HStack(spacing: 10) {
                            Button("Reply") { store.beginReply(threadID: thread.id) }
                                .font(.caption2)
                                .accessibilityIdentifier("thread-reply-button-\(thread.id)")
                            Button(thread.isResolved ? "Unresolve" : "Resolve") {
                                store.toggleResolved(threadID: thread.id)
                            }
                            .font(.caption2)
                            .accessibilityIdentifier("thread-resolve-button-\(thread.id)")
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            if store.replyEditors[thread.id] != nil {
                ReplyEditorView(store: store, threadID: thread.id)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu {
            if !thread.isOutdated {
                Button("Reply") { store.beginReply(threadID: thread.id) }
                Button(thread.isResolved ? "Unresolve" : "Resolve") {
                    store.toggleResolved(threadID: thread.id)
                }
            }
            if !thread.comments.isEmpty {
                Divider()
                ForEach(distinctAuthors, id: \.self) { author in
                    Button("Hide comments by \(author)") {
                        store.hideReviewer(author)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("thread-card-\(thread.id)")
    }

    /// Every distinct author in the thread, alphabetized: hiding follows any
    /// participant, so each gets a hide action in the context menu.
    private var distinctAuthors: [String] {
        Array(Set(thread.comments.map(\.author)))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var accentColor: SwiftUI.Color {
        thread.isResolved ? .gray : (thread.isOutdated ? .secondary : .purple)
    }

    /// Cached formatter: `RelativeDateTimeFormatter` construction is expensive,
    /// and thread cards render one relative timestamp per comment.
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    private func timeAgo(_ date: Date) -> String {
        Self.relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}

/// Inline reply editor for one thread. The text lives in local `@State` so
/// keystrokes never publish the session store; it is committed to the store
/// only when Send/Retry is pressed (and the store retains the body across a
/// failed send so retry keeps the text).
private struct ReplyEditorView: View {
    @ObservedObject public var store: ReviewSessionStore
    public let threadID: String

    @State private var text: String = ""

    public init(store: ReviewSessionStore, threadID: String) {
        self.store = store
        self.threadID = threadID
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextEditor(text: $text)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 48)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.gray.opacity(0.3)))
                .accessibilityIdentifier("reply-editor-\(threadID)")
            HStack(spacing: 8) {
                if retryFailed {
                    Label("Failed — Retry keeps your text", systemImage: "exclamationmark.triangle")
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
                Spacer()
                if retryFailed {
                    Button("Edit") {
                        var e = store.replyEditors[threadID]
                        e?.retryFailed = false
                        store.replyEditors[threadID] = e
                    }
                    .font(.caption2)
                }
                Button(retryFailed ? "Retry" : "Send") {
                    commitText()
                    store.sendReply(threadID: threadID)
                }
                .buttonStyle(.borderedProminent)
                .font(.caption2)
                .accessibilityIdentifier("reply-send-button-\(threadID)")
                Button("Cancel") { store.cancelReply(threadID: threadID) }
                    .font(.caption2)
            }
        }
        .padding(.leading, 9)
        .onAppear {
            // Fresh editor: seed from the store's (empty) body. On a failed
            // send the editor never disappears, so @State keeps the typed text.
            if text.isEmpty {
                text = store.replyEditors[threadID]?.body ?? ""
            }
        }
    }

    private var retryFailed: Bool {
        store.replyEditors[threadID]?.retryFailed ?? false
    }

    private func commitText() {
        var editor = store.replyEditors[threadID]
        editor?.body = text
        store.replyEditors[threadID] = editor
    }
}
