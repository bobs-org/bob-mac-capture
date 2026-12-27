import Foundation

/// Where the app asks `bob capture-complete` about the token under the caret.
/// Every answer comes from Bob's spans, ranges, and needs, never from the
/// draft's characters.
public enum CaptureCompletionCursor {
    /// True when the caret sits right after a separator whose block ID is still
    /// empty (`@file^`, `@file:`, or ` ^` on a project-note bullet). Bob marks
    /// that separator with a one-byte `interactive_placeholder` and names the
    /// need on the caret's item, even when another need of the draft ranks
    /// higher. One byte earlier the token is the note name, so only the caret
    /// asks for the ID.
    public static func asksAtCaret(in parse: CaptureParseResponse, caretUTF8: Int) -> Bool {
        let isAfterSeparator = parse.spans.contains {
            $0.kind == placeholderKind && $0.start == caretUTF8 - 1 && $0.end == caretUTF8
        }
        guard isAfterSeparator else { return false }
        let needs: [String]
        if parse.items.isEmpty {
            needs = parse.needs
        } else {
            needs =
                parse.items.first {
                    $0.range.start < caretUTF8 && caretUTF8 <= $0.range.end
                }?.needs ?? []
        }
        return needs.contains("block_id") || needs.contains("pomodoro_id")
    }

    /// Byte offset where Bob answers the unfiltered pool for the caret's token,
    /// so the picker filters it locally, or nil to ask at the caret. The token
    /// is the last placeholder that contains the caret. `^` pools live one byte
    /// after its start and `((` pools two.
    public static func tokenStart(
        in parse: CaptureParseResponse,
        caretUTF8: Int,
        need: CapturePickerNeed?
    ) -> Int? {
        guard let need, need.usesTokenStartPool,
            !asksAtCaret(in: parse, caretUTF8: caretUTF8)
        else {
            return nil
        }
        let starts = parse.spans.lazy.filter {
            $0.kind == placeholderKind && $0.start <= caretUTF8 && caretUTF8 <= $0.end
        }.map(\.start)
        guard let start = starts.max() else { return nil }
        switch need {
        case .wikilinkTask: return min(start + 2, caretUTF8)
        case .activeTask: return min(start + 1, caretUTF8)
        default: return start
        }
    }

    private static let placeholderKind = "interactive_placeholder"
}
