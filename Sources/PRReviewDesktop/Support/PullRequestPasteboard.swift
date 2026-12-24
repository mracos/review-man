import AppKit
import PRReviewKit

/// The pull request in a selection the Services menu hands over. Text
/// selected in a browser, Slack or Mail carries a link's address only in its
/// HTML or RTF flavour, as an `href` or a `HYPERLINK` field, so those are
/// scanned raw after the visible text and a bare URL.
public enum PullRequestPasteboard {
    static let types: [NSPasteboard.PasteboardType] = [.string, .URL, .html, .rtf]

    public static func endpoint(in pasteboard: NSPasteboard) -> PREndpoint? {
        let texts = types.compactMap { type in
            pasteboard.data(forType: type).map { String(decoding: $0, as: UTF8.self) }
        }
        return PullRequestTextScanner.endpoint(inAnyOf: texts)
    }
}
