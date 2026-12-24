import AppKit
import PRReviewKit

/// Geometry constants for the custom AppKit diff renderer.
/// Normal code rows have a fixed height; comment and status rows have larger
/// fixed estimates until the interaction phase adds measured overlays.
public struct AppKitDiffLayoutMetrics: Equatable {
    public static let `default` = AppKitDiffLayoutMetrics()

    public let lineHeight: CGFloat
    public let hunkHeight: CGFloat
    public let commentHeight: CGFloat
    public let statusHeight: CGFloat
    public let characterWidth: CGFloat
    public let minimumContentWidth: CGFloat
    /// Point size of the monospaced code font every other metric is sized for.
    public let fontSize: CGFloat
    /// Long lines wrap to the pane's width instead of scrolling sideways.
    public let wrapsLines: Bool

    /// Metrics for a code font size, scaling every row height and the
    /// character width; 12 pt gives exactly the defaults.
    public static func forFontSize(_ size: CGFloat, wrapsLines: Bool = false) -> AppKitDiffLayoutMetrics {
        let scale = size / 12
        return AppKitDiffLayoutMetrics(
            lineHeight: (18 * scale).rounded(),
            hunkHeight: (24 * scale).rounded(),
            commentHeight: (38 * scale).rounded(),
            statusHeight: (24 * scale).rounded(),
            characterWidth: 7.2 * scale,
            fontSize: size,
            wrapsLines: wrapsLines
        )
    }

    public init(
        lineHeight: CGFloat = 18,
        hunkHeight: CGFloat = 24,
        commentHeight: CGFloat = 38,
        statusHeight: CGFloat = 24,
        characterWidth: CGFloat = 7.2,
        minimumContentWidth: CGFloat = 900,
        fontSize: CGFloat = 12,
        wrapsLines: Bool = false
    ) {
        self.lineHeight = lineHeight
        self.hunkHeight = hunkHeight
        self.commentHeight = commentHeight
        self.statusHeight = statusHeight
        self.characterWidth = characterWidth
        self.minimumContentWidth = minimumContentWidth
        self.fontSize = fontSize
        self.wrapsLines = wrapsLines
    }

    func unifiedGutterWidth(digits: Int) -> CGFloat {
        CGFloat(digits * 2 + 3) * characterWidth + 14
    }

    func sideBySideGutterWidth(digits: Int) -> CGFloat {
        CGFloat(digits + 2) * characterWidth + 10
    }

    /// The columns a wrapped line gets in a pane this wide: what is left of a
    /// unified row, or of one side by side half, after its gutter and the
    /// 8 pt margins around the code, in the font's real character width.
    func wrap(digits: Int, sideBySide: Bool, viewportWidth: CGFloat) -> DiffLineWrap? {
        guard wrapsLines, viewportWidth > 0 else { return nil }
        let advance = NSAttributedString(
            string: "0",
            attributes: [.font: MonospacedFont.font(ofSize: fontSize, weight: .regular)]
        ).size().width
        let available = sideBySide
            ? (viewportWidth / 2).rounded(.down) - sideBySideGutterWidth(digits: digits) - 16
            : viewportWidth - unifiedGutterWidth(digits: digits) - 16
        return DiffLineWrap(columns: max(16, Int(available / max(1, advance))))
    }

    public func height(for row: Row) -> CGFloat {
        switch row {
        case .hunkHeader: return hunkHeight
        case .line: return lineHeight
        case .thread, .draft: return commentHeight
        case .outdatedHeader, .orphanedHeader, .empty: return statusHeight
        }
    }

    public func contentWidth(file: DiffFile, rows: [DiffDisplayRow]) -> CGFloat {
        let maximumCharacters = file.hunks.reduce(0) { current, hunk in
            max(current, hunk.lines.reduce(0) { max($0, $1.content.count) })
        }
        let gutterWidth = unifiedGutterWidth(digits: file.gutterDigits)
        let codeWidth = CGFloat(maximumCharacters) * characterWidth + 24
        let attachedRowWidth: CGFloat = rows.contains { displayRow in
            switch displayRow.row {
            case .thread, .draft: return true
            default: return false
            }
        } ? 240 : 0
        return max(minimumContentWidth, gutterWidth + codeWidth, attachedRowWidth)
    }
}

/// Immutable row geometry for one file. The index is authoritative for
/// drawing and scrolling; row lookup uses binary search over cumulative Y
/// offsets rather than scanning from the top of a large file.
public struct AppKitDiffLayout {
    public struct PositionedRow {
        public let row: DiffDisplayRow
        public let originY: CGFloat
        public let height: CGFloat

        public var id: DiffRowID { row.id }
        public var maxY: CGFloat { originY + height }
    }

    public let metrics: AppKitDiffLayoutMetrics
    public let rows: [PositionedRow]
    public let contentWidth: CGFloat
    public let contentHeight: CGFloat

    private let indexByID: [DiffRowID: Int]

    public init(
        file: DiffFile,
        rows: [DiffDisplayRow],
        metrics: AppKitDiffLayoutMetrics = .default,
        lineHeights: [DiffRowID: CGFloat] = [:],
        rowHeightOverrides: [DiffRowID: CGFloat] = [:]
    ) {
        self.metrics = metrics
        contentWidth = metrics.contentWidth(file: file, rows: rows)

        var positioned: [PositionedRow] = []
        positioned.reserveCapacity(rows.count)
        var indexByID: [DiffRowID: Int] = [:]
        indexByID.reserveCapacity(rows.count)
        var originY: CGFloat = 0
        for (index, row) in rows.enumerated() {
            let height = max(1, rowHeightOverrides[row.id] ?? lineHeights[row.id] ?? metrics.height(for: row.row))
            positioned.append(PositionedRow(row: row, originY: originY, height: height))
            indexByID[row.id] = index
            originY += height
        }
        self.rows = positioned
        contentHeight = originY
        self.indexByID = indexByID
    }

    /// Returns the row containing the given document-space Y coordinate.
    public func row(atY y: CGFloat) -> PositionedRow? {
        guard y >= 0, y < contentHeight else { return nil }
        let index = firstRowIndex(whoseMaxYIsGreaterThan: y)
        guard rows.indices.contains(index) else { return nil }
        return rows[index]
    }

    public func rowIndex(for id: DiffRowID) -> Int? {
        indexByID[id]
    }

    public func row(for id: DiffRowID) -> PositionedRow? {
        guard let index = indexByID[id] else { return nil }
        return rows[index]
    }

    public func frame(for id: DiffRowID) -> CGRect? {
        guard let row = row(for: id) else { return nil }
        return CGRect(x: 0, y: row.originY, width: contentWidth, height: row.height)
    }

    /// Returns the rows intersecting a visible rectangle, with optional
    /// document-space overscan on both sides.
    public func visibleRange(in rect: CGRect, overscan: CGFloat = 0) -> Range<Int> {
        guard !rows.isEmpty, contentHeight > 0 else { return 0..<0 }
        let padding = max(0, overscan)
        let lowerY = max(0, rect.minY - padding)
        let upperY = min(contentHeight, rect.maxY + padding)
        guard upperY > lowerY else { return 0..<0 }

        let start = firstRowIndex(whoseMaxYIsGreaterThan: lowerY)
        let end = firstRowIndex(whoseOriginYIsAtLeast: upperY)
        let boundedStart = min(start, rows.count)
        let boundedEnd = min(max(end, boundedStart + 1), rows.count)
        return boundedStart..<boundedEnd
    }

    /// Calculates a document-space vertical origin for a row. `alignment` is
    /// 0 for top, 0.5 for center and 1 for bottom alignment.
    public func scrollOrigin(
        for id: DiffRowID,
        viewportHeight: CGFloat,
        alignment: CGFloat = 0.5
    ) -> CGFloat? {
        guard let row = row(for: id) else { return nil }
        let clampedAlignment = min(max(alignment, 0), 1)
        let desired = row.originY - max(0, viewportHeight - row.height) * clampedAlignment
        let maximumOrigin = max(0, contentHeight - max(0, viewportHeight))
        return min(max(0, desired), maximumOrigin)
    }

    private func firstRowIndex(whoseMaxYIsGreaterThan y: CGFloat) -> Int {
        var lowerBound = 0
        var upperBound = rows.count
        while lowerBound < upperBound {
            let middle = (lowerBound + upperBound) / 2
            if rows[middle].maxY <= y {
                lowerBound = middle + 1
            } else {
                upperBound = middle
            }
        }
        return lowerBound
    }

    private func firstRowIndex(whoseOriginYIsAtLeast y: CGFloat) -> Int {
        var lowerBound = 0
        var upperBound = rows.count
        while lowerBound < upperBound {
            let middle = (lowerBound + upperBound) / 2
            if rows[middle].originY < y {
                lowerBound = middle + 1
            } else {
                upperBound = middle
            }
        }
        return lowerBound
    }
}

/// Immutable input handed to either AppKit prototype. Keeping the file,
/// display rows and geometry together prevents the two renderers from
/// calculating different positions for the same diff.
public struct AppKitDiffRenderSnapshot {
    public let file: DiffFile
    /// The rows as laid out: in side by side, one per pair of lines.
    public let rows: [DiffDisplayRow]
    /// The rows as handed in, to tell whether the diff changed.
    public let sourceRows: [DiffDisplayRow]
    public let layout: AppKitDiffLayout
    let sideBySide: SideBySideSurfaceRows?
    /// Set when lines wrap; the pane width it was worked out for decides it.
    let wrap: DiffLineWrap?
    /// Wrapped code rows' heights: one line height per visual line.
    private let lineHeights: [DiffRowID: CGFloat]

    public init(
        file: DiffFile,
        rows: [DiffDisplayRow],
        metrics: AppKitDiffLayoutMetrics = .default,
        rowHeightOverrides: [DiffRowID: CGFloat] = [:],
        sideBySide: Bool = false,
        viewportWidth: CGFloat = 0
    ) {
        let pairs = sideBySide ? SideBySideSurfaceRows(file: file, displayRows: rows) : nil
        let wrap = metrics.wrap(digits: file.gutterDigits, sideBySide: sideBySide, viewportWidth: viewportWidth)
        self.init(
            file: file,
            sourceRows: rows,
            sideBySide: pairs,
            wrap: wrap,
            lineHeights: wrap.map { Self.lineHeights(file: file, rows: pairs?.rows ?? rows, pairs: pairs, wrap: $0, metrics: metrics) } ?? [:],
            metrics: metrics,
            rowHeightOverrides: rowHeightOverrides
        )
    }

    private init(
        file: DiffFile,
        sourceRows: [DiffDisplayRow],
        sideBySide: SideBySideSurfaceRows?,
        wrap: DiffLineWrap?,
        lineHeights: [DiffRowID: CGFloat],
        metrics: AppKitDiffLayoutMetrics,
        rowHeightOverrides: [DiffRowID: CGFloat]
    ) {
        self.file = file
        self.sourceRows = sourceRows
        self.sideBySide = sideBySide
        self.wrap = wrap
        self.lineHeights = lineHeights
        rows = sideBySide?.rows ?? sourceRows
        layout = AppKitDiffLayout(
            file: file,
            rows: rows,
            metrics: metrics,
            lineHeights: lineHeights,
            rowHeightOverrides: rowHeightOverrides
        )
    }

    /// Only lines that wrap get an entry; a side by side row is as tall as
    /// the longer of its two lines.
    private static func lineHeights(
        file: DiffFile,
        rows: [DiffDisplayRow],
        pairs: SideBySideSurfaceRows?,
        wrap: DiffLineWrap,
        metrics: AppKitDiffLayoutMetrics
    ) -> [DiffRowID: CGFloat] {
        func visualLines(_ hunk: Int, _ index: Int?) -> Int {
            guard let index, let line = file.line(at: hunk, index) else { return 1 }
            return wrap.starts(in: line.content).count
        }
        var heights: [DiffRowID: CGFloat] = [:]
        for row in rows {
            guard case .line(let hunk, let index) = row.row else { continue }
            let count = pairs?.pairs[row.id].map { max(visualLines($0.hunk, $0.old), visualLines($0.hunk, $0.new)) }
                ?? visualLines(hunk, index)
            if count > 1 { heights[row.id] = CGFloat(count) * metrics.lineHeight }
        }
        return heights
    }

    /// The height of a row before any comment editor under it.
    func baseHeight(of id: DiffRowID, row: Row) -> CGFloat {
        lineHeights[id] ?? layout.metrics.height(for: row)
    }

    public var isSideBySide: Bool { sideBySide != nil }

    /// The laid-out row an ID lives in; in side by side the old line of a
    /// pair shares its partner's row.
    public func anchorID(for id: DiffRowID) -> DiffRowID {
        sideBySide?.aliases[id] ?? id
    }

    public func rowIndex(for id: DiffRowID) -> Int? {
        layout.rowIndex(for: anchorID(for: id))
    }

    public func applyingRowHeightOverrides(_ overrides: [DiffRowID: CGFloat]) -> AppKitDiffRenderSnapshot {
        AppKitDiffRenderSnapshot(
            file: file,
            sourceRows: sourceRows,
            sideBySide: sideBySide,
            wrap: wrap,
            lineHeights: lineHeights,
            metrics: layout.metrics,
            rowHeightOverrides: overrides
        )
    }
}
