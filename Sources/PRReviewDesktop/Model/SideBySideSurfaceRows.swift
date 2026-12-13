import Foundation
import PRReviewKit

/// The side-by-side diff as rows the AppKit surface can lay out: each pair of
/// old and new lines is one row, keyed by one of its lines (the anchor), and
/// the other line's ID resolves to that row too.
struct SideBySideSurfaceRows {
    struct Pair: Equatable {
        let hunk: Int
        let old: Int?
        let new: Int?
        let oldID: DiffRowID?
        let newID: DiffRowID?
    }

    let rows: [DiffDisplayRow]
    let pairs: [DiffRowID: Pair]
    /// The non-anchor line's ID to its row's anchor.
    let aliases: [DiffRowID: DiffRowID]

    init(file: DiffFile, displayRows: [DiffDisplayRow]) {
        var lineIDs: [String: DiffDisplayRow] = [:]
        var hunkRows: [Int: DiffDisplayRow] = [:]
        for row in displayRows {
            switch row.row {
            case .line(let hunk, let index): lineIDs["\(hunk):\(index)"] = row
            case .hunkHeader(let hunk): hunkRows[hunk] = row
            default: break
            }
        }
        var rows: [DiffDisplayRow] = []
        var pairs: [DiffRowID: Pair] = [:]
        var aliases: [DiffRowID: DiffRowID] = [:]
        for row in SideBySideDiffLayout.rows(file: file, displayRows: displayRows) {
            switch row {
            case .hunk(let hunk):
                if let header = hunkRows[hunk] { rows.append(header) }
            case .supplementary(let displayRow):
                rows.append(displayRow)
            case .lines(let hunk, let old, let new):
                let oldRow = old.flatMap { lineIDs["\(hunk):\($0)"] }
                let newRow = new.flatMap { lineIDs["\(hunk):\($0)"] }
                guard let anchor = newRow ?? oldRow else { continue }
                rows.append(anchor)
                pairs[anchor.id] = Pair(hunk: hunk, old: old, new: new, oldID: oldRow?.id, newID: newRow?.id)
                if let oldRow, oldRow.id != anchor.id { aliases[oldRow.id] = anchor.id }
            }
        }
        self.rows = rows
        self.pairs = pairs
        self.aliases = aliases
    }

    /// The side-by-side height without building the rows: each run of
    /// removals and additions takes as many rows as its longer side.
    static func contentHeight(file: DiffFile, displayRows: [DiffDisplayRow], metrics: AppKitDiffLayoutMetrics) -> CGFloat {
        var height: CGFloat = 0
        for row in displayRows {
            if case .line = row.row { continue }
            height += metrics.height(for: row.row)
        }
        for hunk in file.hunks {
            var removed = 0, added = 0
            for line in hunk.lines {
                switch line.kind {
                case .removed: removed += 1
                case .added: added += 1
                case .context:
                    height += CGFloat(max(removed, added) + 1) * metrics.lineHeight
                    removed = 0
                    added = 0
                }
            }
            height += CGFloat(max(removed, added)) * metrics.lineHeight
        }
        return height
    }
}
