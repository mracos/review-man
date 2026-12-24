import Foundation
import PRReviewKit
import SwiftTreeSitter

public enum SyntaxKind: UInt8, Sendable {
    case keyword = 1, string, comment, number, constant, type, function, property, directive
}

/// One colored run inside a diff line, in UTF-16 offsets so it goes straight
/// into an `NSAttributedString`.
public struct SyntaxSpan: Equatable, Sendable {
    public var range: NSRange
    public var kind: SyntaxKind

    public init(range: NSRange, kind: SyntaxKind) {
        self.range = range
        self.kind = kind
    }
}

/// Spans for every line of a diff file, indexed like `DiffFile.hunks[h].lines[l]`.
public struct FileSyntax: Sendable {
    let lines: [[[SyntaxSpan]]]

    public func spans(hunk: Int, line: Int) -> [SyntaxSpan] {
        guard lines.indices.contains(hunk), lines[hunk].indices.contains(line) else { return [] }
        return lines[hunk][line]
    }
}

public enum SyntaxHighlighter {
    /// Parses each side of the diff as one text (old: context and removed
    /// lines, new: context and added lines, hunks one after another) and
    /// splits the highlight captures back into lines. Context lines take
    /// the new side's spans. Nil when no grammar matches the path.
    public static func highlight(_ file: DiffFile) -> FileSyntax? {
        guard let language = SyntaxLanguage(path: file.path), let query = QueryStore.shared.query(for: language) else {
            return nil
        }
        var lines = file.hunks.map { hunk in [[SyntaxSpan]](repeating: [], count: hunk.lines.count) }
        for side in [Side.old, .new] {
            let text = SideText(file: file, side: side)
            guard !text.slots.isEmpty else { continue }
            let kinds = paint(text.string, language: language, query: query)
            for slot in text.slots {
                lines[slot.hunk][slot.line] = spans(kinds, from: slot.offset, length: slot.length)
            }
        }
        return FileSyntax(lines: lines)
    }

    private enum Side { case old, new }

    private struct SideText {
        struct Slot { let hunk: Int; let line: Int; let offset: Int; let length: Int }
        var string = ""
        var slots: [Slot] = []

        init(file: DiffFile, side: Side) {
            var offset = 0
            for (hunkIndex, hunk) in file.hunks.enumerated() {
                for (lineIndex, line) in hunk.lines.enumerated() {
                    switch (side, line.kind) {
                    case (.old, .added), (.new, .removed): continue
                    default: break
                    }
                    let length = line.content.utf16.count
                    slots.append(Slot(hunk: hunkIndex, line: lineIndex, offset: offset, length: length))
                    string += line.content
                    string += "\n"
                    offset += length + 1
                }
            }
        }
    }

    /// One kind per UTF-16 unit. Wider captures paint first so the nodes
    /// inside them win; for the same range the later pattern wins, since the
    /// upstream queries list the generic `(identifier) @variable` first.
    private static func paint(_ text: String, language: SyntaxLanguage, query: Query) -> [UInt8] {
        let parser = Parser()
        guard (try? parser.setLanguage(Language(language: language.grammar))) != nil,
              let tree = parser.parse(text)
        else { return [] }

        var captures: [(range: NSRange, pattern: Int, kind: SyntaxKind?)] = []
        let matches = query.execute(in: tree).resolve(with: Predicate.Context(string: text))
        for match in matches {
            for capture in match.captures {
                guard let name = capture.name else { continue }
                let kind = kind(forCapture: name)
                guard kind != nil || clearsColor(name) else { continue }
                captures.append((capture.range, capture.patternIndex, kind))
            }
        }
        captures.sort {
            if $0.range.length != $1.range.length { return $0.range.length > $1.range.length }
            return $0.pattern < $1.pattern
        }

        var kinds = [UInt8](repeating: 0, count: text.utf16.count)
        for capture in captures {
            let lower = max(0, capture.range.location)
            let upper = min(kinds.count, capture.range.location + capture.range.length)
            guard lower < upper else { continue }
            let value = capture.kind?.rawValue ?? 0
            for index in lower..<upper { kinds[index] = value }
        }
        return kinds
    }

    private static func spans(_ kinds: [UInt8], from offset: Int, length: Int) -> [SyntaxSpan] {
        guard offset + length <= kinds.count else { return [] }
        var result: [SyntaxSpan] = []
        var index = 0
        while index < length {
            let value = kinds[offset + index]
            var end = index + 1
            while end < length, kinds[offset + end] == value { end += 1 }
            if let kind = SyntaxKind(rawValue: value) {
                result.append(SyntaxSpan(range: NSRange(location: index, length: end - index), kind: kind))
            }
            index = end
        }
        return result
    }

    /// Uncolored captures that still paint, so a plain node inside a colored
    /// one (an interpolation inside a string) clears it. Anything else
    /// without a color, such as Neovim's `@spell`, is ignored.
    static func clearsColor(_ name: String) -> Bool {
        let head = name.prefix { $0 != "." }
        return head == "variable" || head == "punctuation" || head == "operator" || head == "embedded"
    }

    /// Maps a capture name (`keyword.import`, `type.builtin`, `variable.member`)
    /// to a color, or nil for one drawn in the line's base color.
    static func kind(forCapture name: String) -> SyntaxKind? {
        let parts = name.split(separator: ".")
        guard let head = parts.first else { return nil }
        switch head {
        case "keyword", "conditional", "repeat", "include", "exception", "storageclass":
            return parts.count > 1 && parts[1] == "directive" ? .directive : .keyword
        case "string", "character", "escape", "regexp":
            return .string
        case "comment":
            return .comment
        case "number", "float":
            return .number
        case "boolean", "constant":
            return .constant
        case "type", "constructor", "module", "namespace", "tag":
            return .type
        case "function", "method":
            return .function
        case "property", "field", "attribute", "label":
            return .property
        case "preproc", "define":
            return .directive
        case "variable":
            if parts.count > 1 {
                if parts[1] == "member" { return .property }
                if parts[1] == "builtin" { return .keyword }
            }
            return nil
        case "markup", "text":
            guard parts.count > 1 else { return nil }
            switch parts[1] {
            case "heading", "title", "strong": return .keyword
            case "raw", "literal": return .string
            case "link", "uri", "reference": return .function
            default: return nil
            }
        default:
            return nil
        }
    }
}

/// Compiled highlight queries, one per language, built on first use. A
/// `Query` is immutable once compiled; every `execute` gets its own cursor.
final class QueryStore: @unchecked Sendable {
    static let shared = QueryStore()

    private let lock = NSLock()
    private var queries: [SyntaxLanguage: Query] = [:]
    private var failed: Set<SyntaxLanguage> = []

    func query(for language: SyntaxLanguage) -> Query? {
        lock.lock()
        defer { lock.unlock() }
        if let query = queries[language] { return query }
        if failed.contains(language) { return nil }
        guard let text = SyntaxResources.queryText(for: language),
              let query = try? Query(language: Language(language: language.grammar), data: Data(text.utf8))
        else {
            failed.insert(language)
            AppLog.error("syntax", "No highlight query for \(language)")
            return nil
        }
        queries[language] = query
        return query
    }
}
