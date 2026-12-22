import Foundation

/// Bob's `%sa` expansion while the user has not moved on from it.
///
/// Bob decides where the shortcut applies and what it inserts. This value only
/// checks that reply against the draft, then reconciles keys already in the
/// typing stream: a full `%sase:` or `%sase!` spelling, or one Space that is
/// already there. Offsets are UTF-8, like Bob's. Text after the caret, such as
/// a note on the next line, is never touched.
public struct SaseDirectiveExpansion: Equatable, Sendable {
    /// A native edit and the draft and caret it leaves behind.
    public struct Edit: Equatable, Sendable {
        public let range: CaptureRange
        public let replacement: String
        public let draft: String
        public let caretUTF8: Int
    }

    public enum KeyAction: Equatable, Sendable {
        /// Not ours. The key takes its normal path and the expansion ends.
        case passThrough
        /// The next letter of the full spelling. The editor inserts it; `next`
        /// applies once the draft shows it.
        case extendSpelling(next: SaseDirectiveExpansion)
        /// The Space is already behind the caret.
        case consume
        /// The Space is already ahead of the caret, so the caret crosses it.
        case moveCaret(caretUTF8: Int)
        /// Recipe text. It must not reach the capture alias lanes.
        case insertPayload(scope: SasePayloadInputScope)
        /// The full spelling is proven. `next` is nil when nothing is left to
        /// reconcile.
        case reconcile(Edit, next: SaseDirectiveExpansion?)
    }

    public static let rule = "expand_sase_directive"
    private static let trigger = "%sa"

    /// The editor must show exactly this for the next key to count.
    public let draft: String
    public let caretUTF8: Int
    /// The bytes Bob inserted. A Space the user already had is not included.
    public let inserted: CaptureRange
    /// Where Bob left the caret: after `inserted`, or past that older Space.
    public let restUTF8: Int
    /// Bob stopped at the colon, so the next keys belong to its MACHINE menu.
    public let opensMachineMenu: Bool
    /// How much of `se:` the user has typed since the expansion.
    private let spelled: String

    /// Accepts Bob's reply only as one insertion right after `%sa` that
    /// produces exactly Bob's text and leaves one separator at most. At the end
    /// of the line that is `se: ` or `se:` with the caret after it. Before one
    /// older Space it is `se:` with the caret on either side of that Space.
    ///
    /// Bob decides whether the shortcut applies and whether the MACHINE menu
    /// follows. The caret and Bob's cursor can hold any integer, so neither
    /// takes part in arithmetic until it is known to be in range.
    public init?(response: CaptureRewriteResponse, draft: String, caretUTF8: Int) {
        guard response.ok, response.changed, response.rule == Self.rule,
            response.input.utf8.elementsEqual(draft.utf8),
            caretUTF8 >= Self.trigger.utf8.count,
            let trigger = stringRange(
                in: draft, start: caretUTF8 - Self.trigger.utf8.count, end: caretUTF8),
            draft[trigger].utf8.elementsEqual(Self.trigger.utf8),
            let hasOlderSpace = Self.olderSpace(at: caretUTF8, in: draft),
            response.edits.count == 1, let edit = response.edits.first,
            edit.range.start == caretUTF8, edit.range.end == caretUTF8,
            // Rebuilds Bob's text from the edit, byte for byte.
            response.coveringEdit(in: draft) == edit,
            let cursor = response.cursor
        else { return nil }

        let end = caretUTF8 + edit.replacement.utf8.count
        let opensMachineMenu: Bool
        switch (edit.replacement, hasOlderSpace) {
        case ("se: ", false) where cursor == end, ("se:", true) where cursor == end + 1:
            opensMachineMenu = false
        case ("se:", _) where cursor == end:
            opensMachineMenu = true
        default:
            return nil
        }
        self.init(
            draft: response.text, caretUTF8: cursor,
            inserted: CaptureRange(start: caretUTF8, end: end), restUTF8: cursor,
            opensMachineMenu: opensMachineMenu, spelled: "")
    }

    public func matches(draft: String, caretUTF8: Int?) -> Bool {
        caretUTF8 == self.caretUTF8 && draft.utf8.elementsEqual(self.draft.utf8)
    }

    /// `typed` is one physical key with no command modifier, pressed while the
    /// editor shows `draft` with the caret at `caretUTF8`.
    public func action(typed: String) -> KeyAction {
        switch (spelled, typed) {
        case ("", " "), ("se:", " "):
            guard opensMachineMenu else { return .consume }
            return Self.byte(at: caretUTF8, in: draft) == UInt8(ascii: " ")
                ? .moveCaret(caretUTF8: caretUTF8 + 1) : .passThrough
        case ("", "s"), ("s", "e"):
            guard let draft = replacing(caretUTF8, caretUTF8, with: typed) else {
                return .passThrough
            }
            return .extendSpelling(
                next: with(draft: draft, caretUTF8: caretUTF8 + 1, spelled: spelled + typed))
        case ("se", ":"):
            // Bob's colon and Space stay; the typed letters go.
            guard let draft = replacing(restUTF8, caretUTF8, with: "") else { return .passThrough }
            return .reconcile(
                Edit(
                    range: CaptureRange(start: restUTF8, end: caretUTF8), replacement: "",
                    draft: draft, caretUTF8: restUTF8),
                next: with(draft: draft, caretUTF8: restUTF8, spelled: "se:"))
        case ("se", "!"):
            // An explicit clear drops Bob's suffix but keeps the user's Space.
            let replacement = restUTF8 > inserted.end ? "se! " : "se!"
            guard let draft = replacing(inserted.start, caretUTF8, with: replacement) else {
                return .passThrough
            }
            return .reconcile(
                Edit(
                    range: CaptureRange(start: inserted.start, end: caretUTF8),
                    replacement: replacement, draft: draft, caretUTF8: inserted.start + 3),
                next: nil)
        default:
            guard !opensMachineMenu, Self.isText(typed),
                let scope = SasePayloadInputScope(
                    draft: draft, start: restUTF8, end: caretUTF8)
            else { return .passThrough }
            return .insertPayload(scope: scope)
        }
    }

    /// Backspace on the untouched expansion removes only Bob's bytes, which
    /// leaves `%sa` and any older Space as they were.
    public var backspaceEdit: Edit? {
        guard spelled.isEmpty, let draft = replacing(inserted.start, inserted.end, with: "")
        else { return nil }
        return Edit(range: inserted, replacement: "", draft: draft, caretUTF8: inserted.start)
    }

    private init(
        draft: String, caretUTF8: Int, inserted: CaptureRange, restUTF8: Int,
        opensMachineMenu: Bool, spelled: String
    ) {
        self.draft = draft
        self.caretUTF8 = caretUTF8
        self.inserted = inserted
        self.restUTF8 = restUTF8
        self.opensMachineMenu = opensMachineMenu
        self.spelled = spelled
    }

    private func with(draft: String, caretUTF8: Int, spelled: String) -> Self {
        Self(
            draft: draft, caretUTF8: caretUTF8, inserted: inserted, restUTF8: restUTF8,
            opensMachineMenu: opensMachineMenu, spelled: spelled)
    }

    private func replacing(_ start: Int, _ end: Int, with replacement: String) -> String? {
        guard let range = stringRange(in: draft, start: start, end: end) else { return nil }
        return draft.replacingCharacters(in: range, with: replacement)
    }

    private static func byte(at offset: Int, in text: String) -> UInt8? {
        text.utf8.dropFirst(offset).first
    }

    /// Whether one Space separates `offset` from the end of its line, or nil
    /// when anything else does.
    private static func olderSpace(at offset: Int, in text: String) -> Bool? {
        let rest = text.utf8.dropFirst(offset)
        if rest.first.map(isLineBreak) ?? true { return false }
        guard rest.first == UInt8(ascii: " "), rest.dropFirst().first.map(isLineBreak) ?? true
        else { return nil }
        return true
    }

    /// One character that inserts text, not a control or function key.
    private static func isText(_ typed: String) -> Bool {
        typed.count == 1
            && typed.unicodeScalars.allSatisfy {
                !CharacterSet.controlCharacters.contains($0)
                    && !(0xF700...0xF8FF).contains($0.value)
            }
    }
}

/// Where recipe text goes while Bob's parse is still on its way: between two
/// fixed pieces of the draft, on one physical line.
public struct SasePayloadInputScope: Equatable, Sendable {
    private let before: String
    private let after: String

    public init?(draft: String, start: Int, end: Int) {
        guard let range = stringRange(in: draft, start: start, end: end) else { return nil }
        before = String(draft[..<range.lowerBound])
        after = String(draft[range.upperBound...])
    }

    public func contains(caretUTF8: Int, in draft: String) -> Bool {
        let bytes = draft.utf8
        let start = before.utf8.count
        let end = bytes.count - after.utf8.count
        guard start <= caretUTF8, caretUTF8 <= end,
            bytes.starts(with: before.utf8),
            bytes.suffix(after.utf8.count).elementsEqual(after.utf8)
        else { return false }
        return !bytes.dropFirst(start).prefix(end - start).contains(where: isLineBreak)
    }
}

extension SasePayload {
    /// True when the caret is in recipe text, judged by Bob's last parse even
    /// if `draft` is a few keys ahead of it. Every byte that changed since then
    /// must lie on one line of one recipe. The machine slot is not recipe text.
    public static func ownsCaret(
        caretUTF8: Int, in draft: String, lastParse parse: CaptureParseResponse
    ) -> Bool {
        let old = parse.input.utf8
        let new = draft.utf8
        guard (0...new.count).contains(caretUTF8),
            parse.spans.contains(where: { $0.kind == "sase_block_payload" })
        else { return false }
        if old.elementsEqual(new) {
            guard !SaseMachineSlot.contains(caretUTF8: caretUTF8, in: parse),
                let caret = utf16Range(in: draft, start: caretUTF8, end: caretUTF8)
            else { return false }
            return at(caretUTF16: caret.location, in: parse) != nil
        }

        let start = zip(old, new).prefix { $0 == $1 }.count
        let kept = zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count
        let tail = min(kept, min(old.count, new.count) - start)
        let oldEnd = old.count - tail
        let newEnd = new.count - tail
        guard !SaseMachineSlot.contains(caretUTF8: start, in: parse),
            !new.dropFirst(start).prefix(newEnd - start).contains(where: isLineBreak)
        else { return false }
        for line in all(in: parse).flatMap(\.lines) {
            guard let lower = utf8Offset(in: parse.input, utf16Offset: line.draftRange.location),
                let upper = utf8Offset(
                    in: parse.input, utf16Offset: NSMaxRange(line.draftRange))
            else { continue }
            if lower <= start, oldEnd <= upper {
                return (lower...(upper + new.count - old.count)).contains(caretUTF8)
            }
        }
        return false
    }
}

private func isLineBreak(_ byte: UInt8) -> Bool {
    byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r")
}
