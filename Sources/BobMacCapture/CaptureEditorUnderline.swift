import SwiftUI

/// Every underline the draft editor can show. Nothing else may write or clear
/// one.
///
/// `TextEditor` draws only SwiftUI's `Text.LineStyle`. It drops AppKit's
/// `NSUnderlineStyle` before the line reaches the text view, and a plain
/// `underlineStyle` can name either type, so this always names SwiftUI's.
enum CaptureEditorUnderline {
    /// Text in a category that is always underlined, such as a link.
    case link
    /// Every name or reference tied to the one the caret is on.
    case draftLinkEndpoint
    /// A notebook section that the capture will create.
    case newSection
    /// A theme or type name that is not in Bob's configuration.
    case unconfiguredTheme
    case templateError
    case recipeError
    case recipeWarning
    /// A word that may be a typo. No other line is red and dotted.
    case misspelling

    var style: Text.LineStyle {
        switch self {
        case .link, .draftLinkEndpoint:
            Text.LineStyle(pattern: .solid)
        case .newSection:
            Text.LineStyle(pattern: .dot, color: Color(nsColor: .systemPurple).opacity(0.5))
        case .unconfiguredTheme:
            Text.LineStyle(pattern: .dash, color: Color(nsColor: .systemOrange).opacity(0.7))
        case .templateError:
            Text.LineStyle(pattern: .solid, color: Color(nsColor: .systemRed))
        case .recipeError:
            Text.LineStyle(pattern: .dashDot, color: Color(nsColor: .systemRed))
        case .recipeWarning:
            Text.LineStyle(pattern: .dashDot, color: Color(nsColor: .systemOrange))
        case .misspelling:
            Text.LineStyle(pattern: .dot, color: Color(nsColor: .systemRed))
        }
    }

    /// Replaces any underline already on `range`.
    func paint(_ text: inout AttributedString, in range: Range<AttributedString.Index>) {
        text[range].swiftUI.underlineStyle = style
    }

    /// Takes this line off wherever it is drawn and leaves the others.
    func erase(from text: inout AttributedString) {
        let drawn = text.runs.filter { $0.swiftUI.underlineStyle == style }.map(\.range)
        for range in drawn {
            Self.clear(&text, in: range)
        }
    }

    static func clear(_ text: inout AttributedString) {
        text.swiftUI.underlineStyle = nil
    }

    static func clear(_ text: inout AttributedString, in range: Range<AttributedString.Index>) {
        text[range].swiftUI.underlineStyle = nil
    }
}
