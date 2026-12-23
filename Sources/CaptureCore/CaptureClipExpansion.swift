import Foundation

/// Bob's answer to a `%c*` that was just typed or picked from the menu.
///
/// Bob reads the clipboard, decides between bullets and a saved clip, and
/// writes the edit. This value only checks that the reply belongs to the star
/// that asked. Offsets are UTF-8, like Bob's.
public struct CaptureClipExpansion: Equatable {
    public static let rule = "expand_clip"
    /// Clipboard history alone can take Bob 1.5 seconds.
    public static let deadline: TimeInterval = 2

    /// One edit for Bob's whole change. It can end well past the star, because
    /// new bullets follow the ones the line already has.
    public let edit: CaptureRewriteEdit
    public let cursorUTF8: Int

    public init?(response: CaptureRewriteResponse, draft: String, caretUTF8: Int) {
        guard response.ok, response.changed, response.rule == Self.rule,
            response.input.utf8.elementsEqual(draft.utf8),
            let edit = response.coveringEdit(in: draft),
            edit.range.start < caretUTF8, caretUTF8 <= edit.range.end,
            let cursor = response.cursor,
            stringRange(in: response.text, start: cursor, end: cursor) != nil
        else { return nil }
        self.edit = edit
        cursorUTF8 = cursor
    }

    /// Whether a `*` typed at the caret would finish a whole `%c[N][!]*`. Bob
    /// alone decides whether the line takes a clip; this only keeps other stars
    /// from asking it.
    public static func starFinishesToken(in text: String, caretUTF8: Int) -> Bool {
        guard let caret = stringRange(in: text, start: caretUTF8, end: caretUTF8)?.lowerBound,
            text[caret...].first?.isWhitespace ?? true
        else { return false }
        let line = text[..<caret]
        let start = line.lastIndex(where: \.isWhitespace).map(line.index(after:))
        let token = line[(start ?? line.startIndex)...]
        guard token.hasPrefix("%c") else { return false }
        let count = token.dropFirst(2)
        return (count.last == "!" ? count.dropLast() : count)
            .allSatisfy { $0.isASCII && $0.isNumber }
    }
}
