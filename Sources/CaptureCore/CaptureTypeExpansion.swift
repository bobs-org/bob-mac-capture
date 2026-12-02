import Foundation

/// The completion contexts where Bob may offer `auto_apply`. The Mac gates
/// its zero-debounce analysis on Bob's own context, never on draft syntax.
public enum CaptureTypeExpansionContext {
    public static let all: Set<String> = [
        "task_type",
        "pomodoro_start_name",
        "pomodoro_past_name",
    ]

    public static func contains(_ context: String?) -> Bool {
        context.map(all.contains) ?? false
    }

    /// Pomodoro name contexts absorb remaining slug letters after expansion.
    public static func isPomodoroName(_ context: String) -> Bool {
        context == "pomodoro_start_name" || context == "pomodoro_past_name"
    }
}

/// Timing for keys pressed on an armed unique-prefix expansion.
public enum TypeExpansionTiming {
    /// A Return this soon after expansion acts as Tab instead of submitting.
    public static let returnGrace: TimeInterval = 0.35
}

/// One Bob-proved unique-prefix expansion, resolved against the exact draft
/// the response describes. Bob authors every byte: the row's `replacement`
/// and `cursor_after`, and the peel text and caret. This type only checks
/// that those offsets land on UTF-8 boundaries of the drafts they name and
/// converts them to the UTF-16 ranges a native `NSTextView` edit needs.
public struct CaptureTypeExpansionPlan: Equatable, Sendable {
    /// The typed draft the response describes.
    public let literalDraft: String
    /// Bob's replacement range in `literalDraft`, UTF-8 and UTF-16.
    public let replacement: CaptureRange
    public let replacementUTF16: NSRange
    /// Bob's request caret in `literalDraft`, UTF-8 and UTF-16.
    public let literalCaretUTF8: Int
    public let literalCaretUTF16: Int
    /// The applied row's replacement text.
    public let replacementText: String
    /// `literalDraft` with the row applied, and its caret.
    public let expandedDraft: String
    public let caretUTF8: Int
    public let caretUTF16: Int
    /// The applied span `[replacement.start, replacement.start + row.len)`
    /// of `expandedDraft` that Backspace replaces with `peelText`.
    public let appliedSpanUTF16: NSRange
    public let peelText: String
    /// `expandedDraft` with the applied span peeled, and its caret.
    public let peeledDraft: String
    public let peelCaretUTF8: Int
    public let peelCaretUTF16: Int
    /// The applied row, its context, and Bob's remaining selector slug.
    public let index: Int
    public let context: String
    public let lead: CaptureTaskTypeLead?
    public let overtype: String?

    /// Returns nil unless `response` carries an `auto_apply` whose row and
    /// offsets are valid for `draft`, and applying the row changes `draft`.
    public static func make(
        draft: String,
        response: CaptureCompletionResponse
    ) -> CaptureTypeExpansionPlan? {
        guard let autoApply = response.autoApply,
              let context = response.context,
              CaptureTypeExpansionContext.contains(context),
              response.candidates.indices.contains(autoApply.index)
        else {
            return nil
        }
        let row = response.candidates[autoApply.index]
        let replacement = response.replacement
        guard replacement.start <= replacement.end,
              let literalRange = stringRange(in: draft, byteRange: replacement),
              let replacementUTF16 = utf16Range(in: draft, byteRange: replacement),
              let literalCaretUTF16 = utf16Range(
                  in: draft, start: response.cursor, end: response.cursor
              )?.location
        else {
            return nil
        }

        var expanded = draft
        expanded.replaceSubrange(literalRange, with: row.replacement)
        guard expanded != draft else {
            return nil
        }
        let appliedEnd = replacement.start + row.replacement.utf8.count
        let caret = row.cursorAfter ?? appliedEnd
        guard let caretUTF16 = utf16Range(in: expanded, start: caret, end: caret)?.location,
              let appliedRange = stringRange(
                  in: expanded, start: replacement.start, end: appliedEnd),
              let appliedSpanUTF16 = utf16Range(
                  in: expanded, start: replacement.start, end: appliedEnd)
        else {
            return nil
        }

        var peeled = expanded
        peeled.replaceSubrange(appliedRange, with: autoApply.peel.text)
        let peelCaret = autoApply.peel.cursorAfter
        guard peeled != expanded,
              let peelCaretUTF16 = utf16Range(
                  in: peeled, start: peelCaret, end: peelCaret)?.location
        else {
            return nil
        }

        return CaptureTypeExpansionPlan(
            literalDraft: draft,
            replacement: replacement,
            replacementUTF16: replacementUTF16,
            literalCaretUTF8: response.cursor,
            literalCaretUTF16: literalCaretUTF16,
            replacementText: row.replacement,
            expandedDraft: expanded,
            caretUTF8: caret,
            caretUTF16: caretUTF16,
            appliedSpanUTF16: appliedSpanUTF16,
            peelText: autoApply.peel.text,
            peeledDraft: peeled,
            peelCaretUTF8: peelCaret,
            peelCaretUTF16: peelCaretUTF16,
            index: autoApply.index,
            context: context,
            lead: row.lead,
            overtype: autoApply.overtype
        )
    }
}
