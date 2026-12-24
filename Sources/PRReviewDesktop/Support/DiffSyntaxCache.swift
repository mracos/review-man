import Foundation
import PRReviewKit
import PRReviewSyntax

/// Tree-sitter highlighting per file, worked out off the main actor. A big
/// file takes a few hundred milliseconds, so a surface draws in base colors
/// first and gets called back once its file is ready.
@MainActor
public final class DiffSyntaxCache {
    private struct Entry {
        let file: DiffFile
        let syntax: FileSyntax?
    }

    private var entries: [String: Entry] = [:]
    /// Least recently used first.
    private var order: [String] = []
    private var pending: [String: (file: DiffFile, callbacks: [(FileSyntax?) -> Void])] = [:]
    private let capacity: Int

    public init(capacity: Int = 200) {
        self.capacity = capacity
    }

    /// The file's syntax when it is ready. Otherwise nil, and `onReady` runs
    /// on the main actor once it is. A file whose hunks changed since (hidden
    /// lines expanded) is worked out again.
    public func syntax(for file: DiffFile, onReady: @escaping (FileSyntax?) -> Void) -> FileSyntax? {
        let path = file.path
        if let entry = entries[path], entry.file == file {
            touch(path)
            return entry.syntax
        }
        if let waiting = pending[path], waiting.file == file {
            pending[path]?.callbacks.append(onReady)
            return nil
        }
        pending[path] = (file, [onReady])
        Task.detached(priority: .userInitiated) { [weak self] in
            let syntax = SyntaxHighlighter.highlight(file)
            await self?.finish(path: path, file: file, syntax: syntax)
        }
        return nil
    }

    private func finish(path: String, file: DiffFile, syntax: FileSyntax?) {
        guard let waiting = pending[path], waiting.file == file else { return }
        pending[path] = nil
        entries[path] = Entry(file: file, syntax: syntax)
        touch(path)
        while order.count > capacity {
            entries[order.removeFirst()] = nil
        }
        for callback in waiting.callbacks { callback(syntax) }
    }

    private func touch(_ path: String) {
        order.removeAll { $0 == path }
        order.append(path)
    }

    public func removeAll() {
        entries.removeAll()
        order.removeAll()
        pending.removeAll()
    }
}
