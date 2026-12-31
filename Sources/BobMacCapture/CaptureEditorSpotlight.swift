import CaptureCore
import SwiftUI

/// Control-G lights one capture by quieting the ink of the others. It only changes
/// attributes, and it remembers the ink it replaced, so it can give the colors back
/// without another parse.
struct CaptureEditorSpotlight {
    private struct Ink {
        let range: Range<Int>
        let foreground: Color?
        let background: Color?
    }

    /// The secondary label color stays readable in light, dark, and Increase Contrast.
    static let dimmedInk = Color(nsColor: .secondaryLabelColor)

    let draft: String
    /// UTF-8 offsets, like every range from Bob.
    let lit: Range<Int>
    private let replaced: [Ink]

    init(painting text: inout AttributedString, draft: String, lit: Range<Int>) {
        self.draft = draft
        self.lit = lit
        var inks: [Ink] = []
        var start = 0
        for run in text.runs {
            let length = text.unicodeScalars[run.range].reduce(0) { $0 + UTF8.width($1) }
            let end = start + length
            defer { start = end }
            let ink = run.swiftUI.foregroundColor
            // An overlay draws an emoji where the draft's own glyph is hidden.
            guard ink != Color.clear else { continue }
            let before = start..<max(start, min(end, lit.lowerBound))
            let after = min(end, max(start, lit.upperBound))..<end
            for range in [before, after] where !range.isEmpty {
                inks.append(
                    Ink(range: range, foreground: ink, background: run.swiftUI.backgroundColor))
            }
        }
        replaced = inks
        for ink in inks {
            guard let range = Self.range(ink.range, of: draft, in: text) else { continue }
            text[range].swiftUI.foregroundColor = Self.dimmedInk
            text[range].swiftUI.backgroundColor = nil
        }
    }

    func erase(from text: inout AttributedString) {
        for ink in replaced {
            guard let range = Self.range(ink.range, of: draft, in: text) else { continue }
            text[range].swiftUI.foregroundColor = ink.foreground
            text[range].swiftUI.backgroundColor = ink.background
        }
    }

    private static func range(
        _ range: Range<Int>, of draft: String, in text: AttributedString
    ) -> Range<AttributedString.Index>? {
        guard
            let characters = stringRange(
                in: draft, start: range.lowerBound, end: range.upperBound),
            let lower = AttributedString.Index(characters.lowerBound, within: text),
            let upper = AttributedString.Index(characters.upperBound, within: text),
            lower < upper
        else {
            return nil
        }
        return lower..<upper
    }
}
