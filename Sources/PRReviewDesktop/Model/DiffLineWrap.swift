import Foundation

/// Soft wrap for the diff surface at a fixed column count, in the UTF-16
/// units selection and find offsets use. A visual line ends after the last
/// space in its second half when there is one, so words stay whole, and
/// never inside an emoji or other composed character.
struct DiffLineWrap: Equatable {
    let columns: Int

    init(columns: Int) {
        self.columns = max(1, columns)
    }

    /// Where each visual line of `content` starts; the first is always 0.
    func starts(in content: String) -> [Int] {
        let text = content as NSString
        guard text.length > columns else { return [0] }
        var starts = [0]
        var start = 0
        while text.length - start > columns {
            var end = start + columns
            let space = text.rangeOfCharacter(
                from: .whitespaces,
                options: .backwards,
                range: NSRange(location: start + columns / 2, length: end - start - columns / 2)
            )
            if space.location != NSNotFound {
                end = space.location + 1
            } else {
                let composed = text.rangeOfComposedCharacterSequence(at: end)
                if composed.location > start, composed.location < end { end = composed.location }
            }
            starts.append(end)
            start = end
        }
        return starts
    }

    /// The index of the visual line holding `offset`.
    func visualLine(containing offset: Int, starts: [Int]) -> Int {
        (starts.lastIndex { $0 <= offset }) ?? 0
    }
}
