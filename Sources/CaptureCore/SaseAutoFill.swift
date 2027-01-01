import Foundation

/// Bob's optional second edit after `%sase:` (grammar 69): the word `auto`,
/// which lets Bob pick the machine. It follows the `%o:a` lead and the `%sa`
/// rewrite. Bob authors every byte and offset.
public struct CaptureSaseFill: Codable, Equatable, Sendable {
    /// UTF-8 offsets in the draft with the earlier edit applied.
    public let insertAt: Int
    public let text: String
    public let cursorAfter: Int
    /// On an existing task, what must be proven about its stored recipe.
    public let requires: CaptureExpansionLead.Requirement?

    public init(
        insertAt: Int, text: String, cursorAfter: Int,
        requires: CaptureExpansionLead.Requirement? = nil
    ) {
        self.insertAt = insertAt
        self.text = text
        self.cursorAfter = cursorAfter
        self.requires = requires
    }

    private enum CodingKeys: String, CodingKey {
        case insertAt = "insert_at"
        case text
        case cursorAfter = "cursor_after"
        case requires
    }
}

/// Bob's `auto` while the user has not moved on from it: `%sase:auto ▏`.
///
/// This value checks Bob's fill against the draft, then reconciles keys that
/// were already in the typing stream: the one Space the fill wrote, and the
/// rest of the word that triggered it (`gent` or `se:`). Every other letter is
/// recipe text and types normally. Offsets are UTF-8, like Bob's.
public struct SaseAutoFill: Equatable, Sendable {
    public typealias Edit = SaseDirectiveExpansion.Edit

    /// What came before the fill, which decides how the word can go on.
    public enum Trigger: Equatable, Sendable {
        /// `%o:a`, with the letters of Bob's tag still untyped (`gent`).
        case tag(rest: String)
        /// `%sa`. Finishing `se:` asks for the menu, and `se!` clears.
        case shortcut(SaseDirectiveExpansion)
    }

    public enum KeyAction: Equatable, Sendable {
        /// Not ours. The key takes its normal path.
        case passThrough
        /// The Space, or the tag's last letter, is already behind the caret.
        case consume(next: SaseAutoFill)
        /// The next letter of the trigger's word. The editor inserts it;
        /// `next` applies once the draft shows it.
        case extendSpelling(next: SaseAutoFill)
        /// Recipe text. It must not reach the capture alias lanes.
        case insertPayload(scope: SasePayloadInputScope)
        /// The tag's word is complete, so its letters go and `auto` stays.
        case finishTag(Edit, next: SaseAutoFill)
        /// `%sase:` was typed in full: take `auto` back and open the menu.
        case chooseMachine(Edit, next: SaseDirectiveExpansion)
        /// `%sase!` was typed in full.
        case clearRecipe(Edit)
    }

    /// The draft and caret before the fill, which Backspace returns to.
    public let baseDraft: String
    public let baseCaretUTF8: Int
    /// The bytes Bob wrote.
    public let inserted: CaptureRange
    public let text: String
    /// True when the target's stored recipe must be proven absent first.
    public let requiresAbsentRecipe: Bool
    /// The editor must show exactly this for the next key to count.
    public let draft: String
    public let caretUTF8: Int
    /// Where Bob left the caret: behind the fill's Space, or an older one.
    private let restUTF8: Int
    /// What the user may still type of the trigger's word, and has typed.
    private let pending: String
    private let spelled: String
    private let spaceTaken: Bool

    /// Nil unless Bob's fill is one word for the empty machine slot at
    /// `caretUTF8`, followed by exactly one Space: its own or an older one.
    public init?(fill: CaptureSaseFill, draft: String, caretUTF8: Int) {
        let required = fill.requires?.existingSaseBlock
        let bytes = Array(draft.utf8)
        let word = fill.text.hasSuffix(" ") ? fill.text.dropLast() : fill.text[...]
        guard fill.insertAt == caretUTF8, (0...bytes.count).contains(caretUTF8),
            fill.requires == nil || required == "absent",
            bytes.prefix(caretUTF8).suffix(6).elementsEqual("%sase:".utf8),
            !word.isEmpty, word.utf8.allSatisfy({ (0x21...0x7E).contains($0) }),
            let index = stringRange(in: draft, start: caretUTF8, end: caretUTF8)
        else { return nil }
        let hasOlderSpace = caretUTF8 < bytes.count && bytes[caretUTF8] == UInt8(ascii: " ")
        let end = caretUTF8 + fill.text.utf8.count
        let rest = end + (hasOlderSpace ? 1 : 0)
        guard hasOlderSpace != fill.text.hasSuffix(" "), fill.cursorAfter == rest else {
            return nil
        }
        self.init(
            baseDraft: draft, baseCaretUTF8: caretUTF8,
            inserted: CaptureRange(start: caretUTF8, end: end), text: fill.text,
            requiresAbsentRecipe: required == "absent",
            draft: draft.replacingCharacters(in: index, with: fill.text), caretUTF8: rest,
            restUTF8: rest, pending: "", spelled: "", spaceTaken: false)
    }

    /// The same fill, ready for the rest of the word that triggered it.
    public func following(_ trigger: Trigger) -> Self {
        switch trigger {
        case .tag(let rest): with(pending: rest)
        case .shortcut: with(pending: "se")
        }
    }

    public var isUntouched: Bool { spelled.isEmpty }

    public func matches(draft: String, caretUTF8: Int?) -> Bool {
        caretUTF8 == self.caretUTF8 && draft.utf8.elementsEqual(self.draft.utf8)
    }

    /// `typed` is one physical key with no command modifier, pressed while the
    /// editor shows `draft` with the caret at `caretUTF8`.
    public func action(typed: String, trigger: Trigger) -> KeyAction {
        guard SaseDirectiveExpansion.isText(typed) else { return .passThrough }
        if typed == " ", spelled.isEmpty, !spaceTaken {
            return .consume(next: with(pending: "", spaceTaken: true))
        }
        if case .shortcut(let expansion) = trigger, spelled == "se" {
            if typed == ":", let next = expansion.withFullSpelling,
                let edit = replacing(from: inserted.start, with: olderSpace, caret: 0)
            {
                return .chooseMachine(edit, next: next)
            }
            if typed == "!",
                let edit = replacing(
                    from: expansion.markerSuffixStart, with: "se!" + olderSpace, caret: 3)
            {
                return .clearRecipe(edit)
            }
        }
        // Bob's own letters only: `G` starts a recipe, not the tag's `gent`.
        if !pending.isEmpty, pending.hasPrefix(typed) {
            if case .tag = trigger, pending == typed, spelled.isEmpty {
                // The arm took the earlier letters before the fill landed.
                return .consume(next: with(pending: ""))
            }
            if case .tag = trigger, pending == typed,
                let edit = replacing(from: restUTF8, with: "", caret: 0)
            {
                return .finishTag(edit, next: with(pending: ""))
            }
            if let draft = replacing(from: caretUTF8, with: typed, caret: 1)?.draft {
                return .extendSpelling(
                    next: with(
                        draft: draft, caretUTF8: caretUTF8 + typed.utf8.count,
                        pending: String(pending.dropFirst()), spelled: spelled + typed))
            }
        }
        return SasePayloadInputScope(draft: draft, start: restUTF8, end: caretUTF8)
            .map(KeyAction.insertPayload) ?? .passThrough
    }

    /// The Space the user already had, which every edit leaves in place.
    private var olderSpace: String { restUTF8 > inserted.end ? " " : "" }

    /// Replaces everything from `start` to the caret, whose new place is
    /// `caret` bytes past `start`.
    private func replacing(from start: Int, with replacement: String, caret: Int) -> Edit? {
        guard let range = stringRange(in: draft, start: start, end: caretUTF8) else { return nil }
        return Edit(
            range: CaptureRange(start: start, end: caretUTF8), replacement: replacement,
            draft: draft.replacingCharacters(in: range, with: replacement),
            caretUTF8: start + caret)
    }

    private init(
        baseDraft: String, baseCaretUTF8: Int, inserted: CaptureRange, text: String,
        requiresAbsentRecipe: Bool, draft: String, caretUTF8: Int, restUTF8: Int,
        pending: String, spelled: String, spaceTaken: Bool
    ) {
        self.baseDraft = baseDraft
        self.baseCaretUTF8 = baseCaretUTF8
        self.inserted = inserted
        self.text = text
        self.requiresAbsentRecipe = requiresAbsentRecipe
        self.draft = draft
        self.caretUTF8 = caretUTF8
        self.restUTF8 = restUTF8
        self.pending = pending
        self.spelled = spelled
        self.spaceTaken = spaceTaken
    }

    /// With no draft given, the fill as Bob left it.
    private func with(
        draft: String? = nil, caretUTF8: Int? = nil, pending: String, spelled: String = "",
        spaceTaken: Bool? = nil
    ) -> Self {
        let untouched =
            stringRange(in: baseDraft, start: baseCaretUTF8, end: baseCaretUTF8)
            .map { baseDraft.replacingCharacters(in: $0, with: text) } ?? baseDraft
        return Self(
            baseDraft: baseDraft, baseCaretUTF8: baseCaretUTF8, inserted: inserted, text: text,
            requiresAbsentRecipe: requiresAbsentRecipe, draft: draft ?? untouched,
            caretUTF8: caretUTF8 ?? restUTF8, restUTF8: restUTF8, pending: pending,
            spelled: spelled, spaceTaken: spaceTaken ?? self.spaceTaken)
    }
}
