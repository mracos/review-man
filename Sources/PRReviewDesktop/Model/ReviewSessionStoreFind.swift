import Foundation
import PRReviewKit

/// One occurrence of the find query: a code line and the UTF-16 range in it.
public struct DiffFindMatch: Equatable {
    public let rowID: DiffRowID
    public let range: Range<Int>
}

/// Matches for `query` in the file at `path`, and that file's row order.
struct FindCache {
    let query: String
    let path: String
    let matches: [DiffFindMatch]
    let rowIndexes: [DiffRowID: Int]

    /// The search itself; pure, so a large file can be searched off the main
    /// actor.
    static func compute(query: String, file: DiffFile, rows: [DiffDisplayRow]) -> FindCache {
        let matches = rows.flatMap { row -> [DiffFindMatch] in
            guard case .line(let hunk, let index) = row.row,
                  let content = file.line(at: hunk, index)?.content else { return [] }
            let code = content as NSString
            var matches: [DiffFindMatch] = []
            var searchRange = NSRange(location: 0, length: code.length)
            while true {
                let found = code.range(of: query, options: .caseInsensitive, range: searchRange)
                guard found.location != NSNotFound, found.length > 0 else { break }
                matches.append(DiffFindMatch(rowID: row.id, range: found.location..<NSMaxRange(found)))
                searchRange = NSRange(location: NSMaxRange(found), length: code.length - NSMaxRange(found))
            }
            return matches
        }
        return FindCache(
            query: query,
            path: file.path,
            matches: matches,
            rowIndexes: Dictionary(rows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        )
    }
}

/// Find in the open file's code, case-insensitive. The current match becomes
/// the selected line (so the diff scrolls to it) and the diff's selected text.
public extension ReviewSessionStore {

    /// Files longer than this are searched after a short pause in typing and
    /// off the main actor, so each keystroke does not stall the window.
    static let backgroundFindLineCount = 2000

    func beginFind() {
        isFinding = true
    }

    func endFind() {
        findTask?.cancel()
        isFinding = false
        findMatch = nil
    }

    /// Jumps to the first match at or after the selected line, right away
    /// for a small file and once the search finishes for a large one.
    func setFindQuery(_ query: String) {
        findQuery = query
        findTask?.cancel()
        if let results = findResults {
            jumpToFirstMatch(in: results)
            return
        }
        findMatch = nil
        guard !query.isEmpty, let file = selectedFile, let review else { return }
        let rows = review.diffRows(for: file)
        findTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            let results = await Task.detached(priority: .userInitiated) {
                FindCache.compute(query: query, file: file, rows: rows)
            }.value
            guard let self, !Task.isCancelled, self.findQuery == query, self.selectedFile?.path == file.path else { return }
            self.findCache = results
            self.jumpToFirstMatch(in: results)
        }
    }

    private func jumpToFirstMatch(in results: FindCache) {
        guard !results.matches.isEmpty else {
            findMatch = nil
            return
        }
        let from = selection.rowID.flatMap { results.rowIndexes[$0] } ?? 0
        show(results.matches.first { (results.rowIndexes[$0.rowID] ?? 0) >= from } ?? results.matches[0])
    }

    func findNext() { stepFind(1) }

    func findPrevious() { stepFind(-1) }

    /// 1-based index of the current match and how many there are; nil while
    /// a large file is still being searched.
    var findMatchPosition: (index: Int, count: Int)? {
        guard isFinding, !findQuery.isEmpty, let results = findResults else { return nil }
        return ((findMatch.flatMap(results.matches.firstIndex(of:)) ?? -1) + 1, results.matches.count)
    }

    var findMatches: [DiffFindMatch] {
        findResults?.matches ?? []
    }

    /// The current query's results: cached, or computed here for a small
    /// file; a large file's come from the background search.
    private var findResults: FindCache? {
        guard !findQuery.isEmpty, let file = selectedFile, let review else { return nil }
        if let findCache, findCache.query == findQuery, findCache.path == file.path { return findCache }
        guard file.lineCount <= Self.backgroundFindLineCount else { return nil }
        let results = FindCache.compute(query: findQuery, file: file, rows: review.diffRows(for: file))
        findCache = results
        return results
    }

    private func stepFind(_ delta: Int) {
        let matches = findMatches
        guard !matches.isEmpty else { return }
        guard let current = findMatch.flatMap(matches.firstIndex(of:)) else {
            show(matches[delta > 0 ? 0 : matches.count - 1])
            return
        }
        show(matches[(current + delta + matches.count) % matches.count])
    }

    private func show(_ match: DiffFindMatch) {
        findMatch = match
        selection.rowID = match.rowID
    }
}
