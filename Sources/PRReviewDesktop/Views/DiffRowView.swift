import SwiftUI
import PRReviewKit

/// A comment thread or draft card the diff surface floats over its row, with
/// the inline editor below a draft being edited.
public struct DiffRowView: View {
    @ObservedObject public var store: ReviewSessionStore
    public let file: DiffFile
    public let displayRow: DiffDisplayRow

    public init(store: ReviewSessionStore, file: DiffFile, displayRow: DiffDisplayRow) {
        self.store = store
        self.file = file
        self.displayRow = displayRow
    }

    public var body: some View {
        VStack(spacing: 0) {
            rowContent
            if let editor = store.draftEditor, isEditorForThisRow {
                DraftEditorView(store: store, editor: editor)
                    .padding(.leading, gutterOffset)
            }
        }
    }

    /// Editing an existing draft expands its card.
    private var isEditorForThisRow: Bool {
        guard let editor = store.draftEditor, let draftID = editor.draftID,
              case .draft(let id) = displayRow.row else { return false }
        return id == draftID
    }

    private var gutterOffset: CGFloat { 150 }

    @ViewBuilder
    private var rowContent: some View {
        switch displayRow.row {
        case .thread(let threadID):
            if let thread = store.review?.threadByID[threadID] {
                ThreadCardView(store: store, thread: thread)
            } else {
                EmptyView()
            }
        case .draft(let draftID):
            if let draft = store.review?.draftByID[draftID] {
                draftCard(draft)
            } else {
                EmptyView()
            }
        case .hunkHeader, .line, .outdatedHeader, .orphanedHeader, .empty:
            EmptyView()
        }
    }

    private func draftCard(_ draft: DraftComment) -> some View {
        HStack(alignment: .top, spacing: 6) {
            RoundedRectangle(cornerRadius: 1)
                .fill(draft.isOrphaned ? SwiftUI.Color.orange : SwiftUI.Color.purple)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(draft.isOrphaned ? "You · orphaned draft · \(draft.path):\(draft.line)" : "You · draft \(draft.side == "LEFT" ? "(left)" : "")")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(draft.isOrphaned ? SwiftUI.Color.orange : SwiftUI.Color.purple)
                Text(draft.body)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                HStack(spacing: 10) {
                    Button("Edit") { store.editDraft(draft) }
                        .font(.caption2)
                        .accessibilityIdentifier("draft-edit-button-\(draft.id.uuidString)")
                    Button("Delete") { store.deleteDraft(draft) }
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("draft-delete-button-\(draft.id.uuidString)")
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu {
            Button("Edit") { store.editDraft(draft) }
            Button("Delete") { store.deleteDraft(draft) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("draft-card-\(draft.id.uuidString)")
    }
}
