import Foundation

/// One styled span of agenda display text. Extends `TaskDisplaySegment`
/// with the emphasis, field, and tag kinds the agenda needs; code and
/// link behave exactly as `TaskDisplayText` parses them. `range` is a
/// `Character`-offset range into `CaptureAgendaInlineText.text`.
public struct CaptureAgendaInlineSegment: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case plain
        case code
        case link
        case strong
        case emphasis
        case field
        case tag
    }

    /// What a segment is to a TODO that Bob marked.
    public enum Todo: Equatable, Sendable {
        case header(faded: Bool)
        case body(faded: Bool)
    }

    public let kind: Kind
    public let range: Range<Int>
    /// Nil outside every marked TODO.
    public let todo: Todo?

    public init(kind: Kind, range: Range<Int>, todo: Todo? = nil) {
        self.kind = kind
        self.range = range
        self.todo = todo
    }
}

/// Parses agenda display text for inline styling: code spans, wikilink
/// display text, icon links such as Keep `[💡](url)` and Calendar
/// `[📅](url)`/`[📹](url)`/`[📍](url)`, `**strong**`, `*`/`_`
/// emphasis, dimmed `[key:: value]` fields, and `#tags` become styled
/// segments with their delimiters dropped or kept per kind, and
/// everything else stays literal plain text. A trailing `^block-id` is
/// hidden. Unmatched delimiters remain unchanged. Segments tile `text`
/// exactly, as `TaskDisplayText` guarantees for its own callers (whose
/// behavior is unchanged).
///
/// `marks` are Bob's TODO marks on the source. Each segment keeps its kind
/// and also says whether it is a TODO's header or body. Without marks nothing
/// changes; a mark that does not fit the source is dropped.
public struct CaptureAgendaInlineText: Equatable, Sendable {
    public let text: String
    public let segments: [CaptureAgendaInlineSegment]

    public init(parsing source: String, marks: [CaptureTodoMark] = []) {
        // Hiding a block ID only cuts the end, so an index into `chars` is
        // also a character offset in `source`.
        let chars = Array(Self.stripTrailingBlockID(source))
        let todos = Self.todoCharacters(marks, in: source)
        var text = ""
        var length = 0
        var segments: [CaptureAgendaInlineSegment] = []
        // Appends one contiguous slice of the source, split where a TODO
        // starts or ends, and merges into the trailing segment when nothing
        // about it differs, so segments tile `text` exactly.
        func append(_ slice: Range<Int>, kind: CaptureAgendaInlineSegment.Kind) {
            var from = slice.lowerBound
            while from < slice.upperBound {
                let todo = todos?[from]
                var end = todos == nil ? slice.upperBound : from + 1
                while end < slice.upperBound, todos?[end] == todo {
                    end += 1
                }
                let start = length
                text += String(chars[from..<end])
                length = text.count
                if let last = segments.last, last.kind == kind, last.todo == todo,
                    last.range.upperBound == start
                {
                    segments[segments.count - 1] = CaptureAgendaInlineSegment(
                        kind: kind, range: last.range.lowerBound..<length, todo: todo)
                } else {
                    segments.append(
                        CaptureAgendaInlineSegment(kind: kind, range: start..<length, todo: todo))
                }
                from = end
            }
        }

        var index = 0
        while index < chars.count {
            if chars[index] == "`" {
                index = Self.parseCode(chars: chars, from: index, append: append)
            } else if Self.startsWith(chars, index, "[[") {
                index = Self.parseLink(chars: chars, from: index, append: append)
            } else if Self.startsWith(chars, index, "**") {
                index = Self.parseStrong(chars: chars, from: index, append: append)
            } else if chars[index] == "*" {
                index = Self.parseStarEmphasis(chars: chars, from: index, append: append)
            } else if chars[index] == "_" {
                index = Self.parseUnderscoreEmphasis(chars: chars, from: index, append: append)
            } else if chars[index] == "[" {
                index = Self.parseIconLinkOrField(
                    chars: chars,
                    from: index,
                    append: append
                )
            } else if chars[index] == "#" {
                index = Self.parseTag(chars: chars, from: index, append: append)
            } else {
                append(index..<index + 1, kind: .plain)
                index += 1
            }
        }
        self.text = text
        self.segments = segments
    }

    /// Replaces each complete icon link with its bare icon and
    /// leaves every other character unchanged, including code spans
    /// and wikilink aliases, which stay opaque. Used for accessibility
    /// labels and one-row summaries so truncation cannot cut a URL.
    public static func projectingIconLinks(_ source: String) -> String {
        let chars = Array(source)
        var text = ""
        var index = 0
        while index < chars.count {
            if chars[index] == "`" {
                if let close = chars[(index + 1)...].firstIndex(of: "`"), close > index + 1 {
                    text += String(chars[index...close])
                    index = close + 1
                } else {
                    text.append("`")
                    index += 1
                }
            } else if startsWith(chars, index, "[[") {
                var cursor = index + 2
                var closed: Int?
                while cursor + 1 < chars.count {
                    if chars[cursor] == "]", chars[cursor + 1] == "]" {
                        closed = cursor + 1
                        break
                    }
                    cursor += 1
                }
                if let closed {
                    text += String(chars[index...closed])
                    index = closed + 1
                } else {
                    text += "[["
                    index += 2
                }
            } else if let iconLink = iconLinkEnd(chars: chars, from: index) {
                text += iconLink.icon
                index = iconLink.end
            } else {
                text.append(chars[index])
                index += 1
            }
        }
        return text
    }

    // MARK: - TODO marks

    /// Which TODO part, if any, each character of `source` belongs to. Nil
    /// without marks. A mark whose header does not fall on whole characters of
    /// `source` is dropped, and so is such a part of a body.
    private static func todoCharacters(
        _ marks: [CaptureTodoMark], in source: String
    ) -> [CaptureAgendaInlineSegment.Todo?]? {
        guard !marks.isEmpty else {
            return nil
        }
        var offsets: [Int: Int] = [:]
        var bytes = 0
        var count = 0
        for character in source {
            offsets[bytes] = count
            bytes += character.utf8.count
            count += 1
        }
        offsets[bytes] = count
        func characters(_ range: Range<Int>) -> Range<Int>? {
            guard let from = offsets[range.lowerBound], let to = offsets[range.upperBound] else {
                return nil
            }
            return from..<to
        }
        var todos: [CaptureAgendaInlineSegment.Todo?] = Array(repeating: nil, count: count)
        for mark in marks {
            guard let header = characters(mark.header) else {
                continue
            }
            for body in mark.bodies.compactMap(characters) {
                for index in body {
                    todos[index] = .body(faded: mark.faded)
                }
            }
            for index in header {
                todos[index] = .header(faded: mark.faded)
            }
        }
        return todos
    }

    // MARK: - Block IDs

    /// Hides one trailing `^block-id` token (`"Title ^abc123"` parses
    /// as `"Title"`). Only the last token is stripped, and only when
    /// display text remains before it.
    static func stripTrailingBlockID(_ source: String) -> String {
        var end = source.endIndex
        while end > source.startIndex, source[source.index(before: end)].isWhitespace {
            end = source.index(before: end)
        }
        let trimmed = String(source[source.startIndex..<end])
        guard let caret = trimmed.lastIndex(of: "^") else {
            return source
        }
        let after = trimmed[trimmed.index(after: caret)...]
        let valid = after.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        guard !after.isEmpty, valid else {
            return source
        }
        let before = trimmed[trimmed.startIndex..<caret]
        guard before.hasSuffix(" "), before.dropLast().contains(where: { !$0.isWhitespace }) else {
            return source
        }
        return String(before.dropLast())
    }

    // MARK: - Scanners

    static func startsWith(_ chars: [Character], _ index: Int, _ token: String) -> Bool {
        let tokenChars = Array(token)
        guard index + tokenChars.count <= chars.count else {
            return false
        }
        return zip(chars[index...], tokenChars).allSatisfy { $0 == $1 }
    }

    /// Code spans behave exactly as in `TaskDisplayText`: a matched pair
    /// hides its backticks, an empty pair stays literal, and an unmatched
    /// backtick stays literal while later pairs still parse.
    static func parseCode(
        chars: [Character],
        from index: Int,
        append: (Range<Int>, CaptureAgendaInlineSegment.Kind) -> Void
    ) -> Int {
        let close = chars[(index + 1)...].firstIndex(of: "`")
        if let close, close > index + 1 {
            append(index + 1..<close, .code)
            return close + 1
        } else if close == nil {
            append(index..<index + 1, .plain)
            return index + 1
        } else {
            append(index..<index + 2, .plain)
            return index + 2
        }
    }

    /// Wikilinks behave exactly as in `TaskDisplayText`: the alias after
    /// the last `|` shows link-tinted, and an unclosed `[[` stays literal.
    static func parseLink(
        chars: [Character],
        from index: Int,
        append: (Range<Int>, CaptureAgendaInlineSegment.Kind) -> Void
    ) -> Int {
        var cursor = index + 2
        while cursor + 1 < chars.count {
            if chars[cursor] == "]", chars[cursor + 1] == "]" {
                // The alias after the last `|`, else the whole target.
                let pipe = chars[(index + 2)..<cursor].lastIndex(of: "|")
                append((pipe.map { $0 + 1 } ?? index + 2)..<cursor, .link)
                return cursor + 2
            }
            cursor += 1
        }
        append(index..<index + 2, .plain)
        return index + 2
    }

    /// `**strong**`: both delimiters need a non-space on the inner side,
    /// and the content is non-empty. Unmatched `**` leaves its first `*`
    /// literal so a later single `*` can still open emphasis.
    static func parseStrong(
        chars: [Character],
        from index: Int,
        append: (Range<Int>, CaptureAgendaInlineSegment.Kind) -> Void
    ) -> Int {
        guard index + 2 < chars.count, !chars[index + 2].isWhitespace else {
            append(index..<index + 1, .plain)
            return index + 1
        }
        var cursor = index + 2
        while cursor + 1 < chars.count {
            if chars[cursor] == "*", chars[cursor + 1] == "*" {
                if chars[cursor - 1].isWhitespace {
                    cursor += 1
                    continue
                }
                append(index + 2..<cursor, .strong)
                return cursor + 2
            }
            cursor += 1
        }
        append(index..<index + 1, .plain)
        return index + 1
    }

    /// `*emphasis*`: the opener needs a non-space after it, the closer a
    /// non-space before it, and neither side may touch another `*` (that
    /// is `**` territory). Unmatched `*` stays literal.
    static func parseStarEmphasis(
        chars: [Character],
        from index: Int,
        append: (Range<Int>, CaptureAgendaInlineSegment.Kind) -> Void
    ) -> Int {
        guard index + 1 < chars.count, !chars[index + 1].isWhitespace else {
            append(index..<index + 1, .plain)
            return index + 1
        }
        guard chars[index + 1] != "*" else {
            append(index..<index + 1, .plain)
            return index + 1
        }
        var cursor = index + 1
        while cursor < chars.count {
            if chars[cursor] == "*" {
                let nextIsStar = cursor + 1 < chars.count && chars[cursor + 1] == "*"
                let prevIsStar = chars[cursor - 1] == "*"
                if !nextIsStar, !prevIsStar, !chars[cursor - 1].isWhitespace {
                    append(index + 1..<cursor, .emphasis)
                    return cursor + 1
                }
            }
            cursor += 1
        }
        append(index..<index + 1, .plain)
        return index + 1
    }

    /// `_emphasis_`: like `*` but with word boundaries, so `snake_case`
    /// stays literal. The opener needs a boundary before it and a
    /// non-space after it; the closer needs a non-space before it and a
    /// boundary after it.
    static func parseUnderscoreEmphasis(
        chars: [Character],
        from index: Int,
        append: (Range<Int>, CaptureAgendaInlineSegment.Kind) -> Void
    ) -> Int {
        let prevIsBoundary = index == 0 || isBoundary(chars[index - 1])
        let nextOK = index + 1 < chars.count && !chars[index + 1].isWhitespace
        let nextIsUnderscore = index + 1 < chars.count && chars[index + 1] == "_"
        guard prevIsBoundary, nextOK, !nextIsUnderscore else {
            append(index..<index + 1, .plain)
            return index + 1
        }
        var cursor = index + 1
        while cursor < chars.count {
            if chars[cursor] == "_" {
                let beforeOK = !chars[cursor - 1].isWhitespace && chars[cursor - 1] != "_"
                let afterIsBoundary = cursor + 1 >= chars.count || isBoundary(chars[cursor + 1])
                if beforeOK, afterIsBoundary {
                    append(index + 1..<cursor, .emphasis)
                    return cursor + 1
                }
            }
            cursor += 1
        }
        append(index..<index + 1, .plain)
        return index + 1
    }

    /// A complete icon link `[📅](destination)` or
    /// `[📅](destination "title")` becomes one link-tinted icon. The
    /// destination is nonempty and stops at Markdown delimiters or
    /// whitespace. Tooltip and closing `)` are consumed together.
    /// Malformed or text-labeled links remain verbatim via `parseField`.
    static func parseIconLinkOrField(
        chars: [Character],
        from index: Int,
        append: (Range<Int>, CaptureAgendaInlineSegment.Kind) -> Void
    ) -> Int {
        if let iconLink = iconLinkEnd(chars: chars, from: index) {
            append(index + 1..<index + 2, .link)
            return iconLink.end
        }
        return parseField(chars: chars, from: index, append: append)
    }

    /// A grapheme is an icon when Unicode marks it emoji-presentation,
    /// or it is an emoji scalar above U+238C (including variation
    /// selectors and keycaps). This excludes ASCII symbols and text
    /// presentation emoji such as ©, ®, and ™.
    static func isIconLabel(_ char: Character) -> Bool {
        let scalars = Array(char.unicodeScalars)
        guard let first = scalars.first else {
            return false
        }
        return first.properties.isEmojiPresentation
            || (first.properties.isEmoji && (scalars.count > 1 || first.value > 0x238C))
    }

    /// Returns the icon and index after a complete icon link, or `nil`
    /// when the label, destination, title, or closing delimiter is invalid.
    static func iconLinkEnd(chars: [Character], from index: Int) -> (icon: String, end: Int)? {
        guard index + 3 < chars.count, chars[index] == "[",
            isIconLabel(chars[index + 1]), chars[index + 2] == "]",
            chars[index + 3] == "("
        else {
            return nil
        }
        let icon = String(chars[index + 1])
        var cursor = index + 4
        let destStart = cursor
        while cursor < chars.count {
            let char = chars[cursor]
            if char == ")" || char == "(" || char == "\"" || char == "<" || char == ">"
                || char.isWhitespace
            {
                break
            }
            cursor += 1
        }
        guard cursor > destStart else {
            return nil
        }
        if cursor < chars.count, chars[cursor] == ")" {
            return (icon, cursor + 1)
        }
        guard cursor < chars.count, chars[cursor] == " " else {
            return nil
        }
        cursor += 1
        guard cursor < chars.count, chars[cursor] == "\"" else {
            return nil
        }
        cursor += 1
        while cursor < chars.count, chars[cursor] != "\"" {
            cursor += 1
        }
        guard cursor < chars.count, chars[cursor] == "\"" else {
            return nil
        }
        cursor += 1
        guard cursor < chars.count, chars[cursor] == ")" else {
            return nil
        }
        return (icon, cursor + 1)
    }

    /// `[key:: value]` fields: the whole bracketed span (brackets kept)
    /// becomes one dimmed segment. A `[` without a `::` before its `]`
    /// stays literal.
    static func parseField(
        chars: [Character],
        from index: Int,
        append: (Range<Int>, CaptureAgendaInlineSegment.Kind) -> Void
    ) -> Int {
        guard let close = chars[(index + 1)...].firstIndex(of: "]") else {
            append(index..<index + 1, .plain)
            return index + 1
        }
        let inner = String(chars[(index + 1)..<close])
        guard inner.contains("::") else {
            append(index..<index + 1, .plain)
            return index + 1
        }
        append(index..<close + 1, .field)
        return close + 1
    }

    /// `#tag`: `#` at a word start followed by tag characters
    /// (letters, numbers, `_`, `/`, `-`). A bare `#` stays literal.
    static func parseTag(
        chars: [Character],
        from index: Int,
        append: (Range<Int>, CaptureAgendaInlineSegment.Kind) -> Void
    ) -> Int {
        let prev = index == 0 ? nil : chars[index - 1]
        let prevOK = prev == nil || prev?.isWhitespace == true || "([<'\"".contains(prev ?? "x")
        guard prevOK else {
            append(index..<index + 1, .plain)
            return index + 1
        }
        var cursor = index + 1
        while cursor < chars.count, isTagCharacter(chars[cursor]) {
            cursor += 1
        }
        guard cursor > index + 1 else {
            append(index..<index + 1, .plain)
            return index + 1
        }
        append(index..<cursor, .tag)
        return cursor
    }

    static func isBoundary(_ char: Character) -> Bool {
        char.isWhitespace || "([{<'\".,;:!?—–-()]}>".contains(char)
    }

    static func isTagCharacter(_ char: Character) -> Bool {
        char.isLetter || char.isNumber || char == "_" || char == "/" || char == "-"
    }
}
