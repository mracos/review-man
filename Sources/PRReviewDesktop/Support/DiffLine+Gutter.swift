import Foundation
import PRReviewKit

extension DiffLine {
    /// Old and new line numbers padded to the file's digit width, then the sign.
    func gutterText(digits: Int) -> String {
        func pad(_ n: Int?) -> String {
            guard let n else { return String(repeating: " ", count: digits) }
            return String(format: "%\(digits)d", n)
        }
        let sign: Character
        switch kind {
        case .added: sign = "+"
        case .removed: sign = "-"
        case .context: sign = " "
        }
        return "\(pad(oldLine)) \(pad(newLine)) \(sign)"
    }
}
