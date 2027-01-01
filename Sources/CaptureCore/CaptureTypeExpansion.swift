import Foundation

/// The completion contexts where Bob may offer `auto_apply`: three type
/// fields, a scoped `@<digit>` route menu, the `%o:` TAGS menu, and the
/// `%sase:` MACHINE menu. The Mac
/// gates its zero-debounce analysis on Bob's own context, never on draft
/// syntax.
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

    /// A Bob-scoped `@<digit>` route menu (grammar 46): Bob's `route`
    /// context together with its `route_scope` header. A bare `route`
    /// response never expands.
    public static func isRouteScope(_ response: CaptureCompletionResponse) -> Bool {
        response.context == "route"
            && response.routeScope != nil
            && CaptureGrammarGate.supportsRouteScopes(response.grammar)
    }

    /// Bob's `task_tag` context (grammar 50): the `%o:` TAGS menu. Bob proves
    /// a unique tag over its whole catalog; the Mac never matches names.
    public static func isTaskTag(_ response: CaptureCompletionResponse) -> Bool {
        response.context == "task_tag"
            && CaptureGrammarGate.supportsTaskTags(response.grammar)
    }

    /// Bob's `sase_machine` context (grammar 54): the `%sase:` MACHINE menu.
    public static func isSaseMachine(_ response: CaptureCompletionResponse) -> Bool {
        response.context == "sase_machine"
            && CaptureGrammarGate.supportsSaseMachines(response.grammar)
    }

    /// True when `response` answers a context where Bob may offer
    /// `auto_apply`: one of the type fields above, a scoped route menu, the
    /// TAGS menu, or the MACHINE menu.
    public static func admits(_ response: CaptureCompletionResponse) -> Bool {
        contains(response.context) || isRouteScope(response) || isTaskTag(response)
            || isSaseMachine(response)
    }
}

/// Timing for keys pressed on an armed unique-prefix expansion.
public enum TypeExpansionTiming {
    /// A Return this soon after expansion acts as Tab instead of submitting.
    public static let returnGrace: TimeInterval = 0.35
}

/// One Bob-proved unique-prefix expansion (a type field, or a scoped route
/// row under Bob's word-boundary rule), resolved against the exact draft
/// the response describes. Bob authors every byte: the row's `replacement`
/// and `cursor_after` or `continuation` cursor, and the peel text and caret.
/// This type only checks that those offsets land on UTF-8 boundaries of the
/// drafts they name and converts them to the UTF-16 ranges a native
/// `NSTextView` edit needs.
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
    /// Bob's `route_scope` header for a scoped route expansion (`@1z`);
    /// nil for the type fields.
    public let routeScope: CaptureCompletionRouteScope?
    /// Bob's continuation for an expanded scoped route row: an album's
    /// `dir/` opens its record menu and a prose `stem#` its section menu.
    /// Nil when the row ends the destination (a notebook) and for types.
    public let continuation: CaptureRecordContinuation?
    /// Letters the keys typed right after the expansion may absorb: Bob's
    /// `overtype` on `=`/`x=` names, on a `%o:` tag, on a machine name (whose
    /// overtype ends in the Space the row wrote), and on a scoped route row
    /// with no continuation. Empty otherwise, because a row that opens a
    /// menu hands the next letters to that menu's filter.
    public let absorbableOvertype: String
    /// Bob's follow-up edit on the TAGS menu, checked against
    /// `expandedDraft`: ` %sase:` after `%o:agent`.
    public let expansionLead: CaptureExpansionLeadPlan?

    /// Returns nil unless `response` carries an `auto_apply` whose row and
    /// offsets are valid for `draft`, and applying the row changes `draft`.
    public static func make(
        draft: String,
        response: CaptureCompletionResponse
    ) -> CaptureTypeExpansionPlan? {
        guard let autoApply = response.autoApply,
              let context = response.context,
              CaptureTypeExpansionContext.admits(response),
              response.candidates.indices.contains(autoApply.index)
        else {
            return nil
        }
        let row = response.candidates[autoApply.index]
        // Scoped route rows have no lead; an album or prose row carries
        // Bob's continuation, whose cursor Bob authored like `cursor_after`.
        let scoped = CaptureTypeExpansionContext.isRouteScope(response)
        let routeScope = scoped ? response.routeScope : nil
        let continuation = scoped ? row.recordContinuation : nil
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
        let caret = continuation?.cursor ?? row.cursorAfter ?? appliedEnd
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
            lead: routeScope == nil ? row.lead : nil,
            overtype: autoApply.overtype,
            routeScope: routeScope,
            continuation: continuation,
            absorbableOvertype: absorbableOvertype(
                context: context,
                routeScope: routeScope,
                continuation: continuation,
                overtype: autoApply.overtype
            ),
            expansionLead: context == "task_tag"
                ? autoApply.lead.flatMap {
                    CaptureExpansionLeadPlan.make(
                        draft: expanded, lead: $0, expectedInsertAt: caret)
                }
                : nil
        )
    }

    /// Only a row that leaves the caret in plain text absorbs Bob's
    /// `overtype`: a Pomodoro name, a `%o:` tag (letters and `_` alike, never
    /// a trailing Space), or a scoped route row with no continuation. Bob
    /// decides which rows send `overtype`; this keeps a continuation's menu
    /// filter from ever losing typed letters.
    private static func absorbableOvertype(
        context: String,
        routeScope: CaptureCompletionRouteScope?,
        continuation: CaptureRecordContinuation?,
        overtype: String?
    ) -> String {
        if CaptureTypeExpansionContext.isPomodoroName(context) || context == "task_tag"
            || context == "sase_machine"
        {
            return overtype ?? ""
        }
        if routeScope != nil, continuation == nil {
            return overtype ?? ""
        }
        return ""
    }
}

/// Bob's `auto_apply.lead`, resolved against the draft the expanded row
/// left. Applying it is one native insertion with its own undo step.
public struct CaptureExpansionLeadPlan: Equatable, Sendable {
    public let insertion: String
    /// The caret position the insertion replaces, UTF-16.
    public let insertionUTF16: NSRange
    /// The draft with the lead in place, and Bob's caret in it.
    public let draft: String
    public let caretUTF8: Int
    public let caretUTF16: Int
    /// What Backspace or Escape removes from `draft`: the whole insertion,
    /// its separating space included.
    public let removalUTF16: NSRange
    /// True when the target's stored recipe must be proven absent first.
    public let requiresAbsentRecipe: Bool
    /// Bob's `auto` after the lead, as one more undo step. Nil opens the
    /// MACHINE menu instead.
    public let fill: SaseAutoFill?
    public let footerHint: String?

    /// Nil when Bob's offsets or insertion bytes do not fit `draft`, or when
    /// Bob states a requirement this build does not know how to check.
    /// Accepts either the legacy `" %sase:"` or one line ending (`\n`, `\r\n`,
    /// or `\r`), spaces/tabs indentation, and `"%sase:"` at the tag's caret.
    public static func make(
        draft: String,
        lead: CaptureExpansionLead,
        expectedInsertAt: Int? = nil
    ) -> Self? {
        let required = lead.requires?.existingSaseBlock
        guard Self.isValidInsertion(lead.insertion),
            expectedInsertAt == nil || lead.insertAt == expectedInsertAt,
            required == nil || required == "absent",
            lead.requires == nil || required != nil,
            lead.cursorAfter == lead.insertAt + lead.insertion.utf8.count,
            let index = stringRange(in: draft, start: lead.insertAt, end: lead.insertAt),
            let insertionUTF16 = utf16Range(
                in: draft, start: lead.insertAt, end: lead.insertAt)
        else { return nil }
        var expanded = draft
        expanded.replaceSubrange(index, with: lead.insertion)
        guard
            let removal = utf16Range(
                in: expanded, start: lead.insertAt, end: lead.cursorAfter)
        else { return nil }
        // The lead's own requirement covers its fill, so a fill may not ask more.
        let fill = lead.fill.flatMap {
            SaseAutoFill(fill: $0, draft: expanded, caretUTF8: lead.cursorAfter)
        }
        return Self(
            insertion: lead.insertion,
            insertionUTF16: insertionUTF16,
            draft: expanded,
            caretUTF8: lead.cursorAfter,
            caretUTF16: NSMaxRange(removal),
            removalUTF16: removal,
            requiresAbsentRecipe: required == "absent",
            fill: fill?.requiresAbsentRecipe == true && required == nil ? nil : fill,
            footerHint: lead.footerHint
        )
    }

    /// Checks Bob's lead insertion in UTF-8 bytes because Swift treats `\r\n` as
    /// one `Character`. Accepts legacy `" %sase:"`, or exactly one line ending
    /// (`\n`, `\r\n`, or `\r`), spaces/tabs indentation, and `"%sase:"`.
    private static func isValidInsertion(_ insertion: String) -> Bool {
        let bytes = Array(insertion.utf8)
        let legacy = Array(" %sase:".utf8)
        if bytes == legacy { return true }
        var index = 0
        guard index < bytes.count else { return false }
        if bytes[index] == UInt8(ascii: "\r") {
            index += 1
            if index < bytes.count, bytes[index] == UInt8(ascii: "\n") {
                index += 1
            }
        } else if bytes[index] == UInt8(ascii: "\n") {
            index += 1
        } else {
            return false
        }
        while index < bytes.count,
            bytes[index] == UInt8(ascii: " ") || bytes[index] == UInt8(ascii: "\t")
        {
            index += 1
        }
        let marker = Array("%sase:".utf8)
        return bytes.count == index + marker.count && bytes[index...].elementsEqual(marker)
    }
}
