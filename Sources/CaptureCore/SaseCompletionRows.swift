import Foundation

/// The token a session or an Escape belongs to. Edits inside a token keep its
/// start, so equal places mean the caret has not left it.
public struct SaseCompletionTokenPlace: Equatable, Sendable {
    public let item: Int
    public let line: Int
    public let start: Int

    /// Nil where the caret touches no token.
    public init?(in payload: SasePayload, at position: SasePayload.Position) {
        guard let before = payload.lineText(before: position) else { return nil }
        let token = SaseCompletionRules.token(in: before)
        guard !token.isEmpty else { return nil }
        item = payload.itemIndex
        line = position.line
        start = position.character - token.utf16.count
    }
}

extension SasePayload {
    /// The payload line up to the caret, or nil off a scalar boundary.
    public func lineText(before position: Position) -> String? {
        text(line: position.line, from: 0, to: position.character)
    }

    func text(line: Int, from start: Int, to end: Int) -> String? {
        guard start <= end, draftUTF16(at: .init(line: line, character: start)) != nil,
            draftUTF16(at: .init(line: line, character: end)) != nil
        else { return nil }
        return (lines[line].text as NSString).substring(
            with: NSRange(location: start, length: end - start))
    }
}

/// One selectable row at the live caret.
public struct SaseCompletionRow: Sendable {
    public let item: SaseLspCompletionItem
    /// Live text from the row's edit start to the caret.
    public let typed: String
    /// Live text the row would replace, including a suffix after the caret.
    public let live: String

    public var identity: SaseCompletionIdentity { .init(item) }

    public var selection: SaseCompletionRules.Selection {
        .init(
            live: live, template: item.insertionTemplate, isSnippet: item.insertTextFormat == 2,
            hasAdditionalEdits: !item.additionalTextEdits.isEmpty)
    }

    /// `labelDetails.description`, else the LSP kind. Empty for unknown kinds.
    public var kindLabel: String {
        if let description = item.labelDescription, !description.isEmpty { return description }
        return item.kind.flatMap { Self.kinds[$0]?.label } ?? ""
    }

    public var content: CompletionRowContent {
        let kind = kindLabel
        let detail = item.detail.flatMap { $0.isEmpty ? nil : $0 }
        return CompletionRowContent(
            category: .saseBlockPayload,
            symbolName: item.kind.flatMap { Self.kinds[$0]?.symbol }
                ?? "chevron.left.forwardslash.chevron.right",
            contextLabel: kind,
            primaryText: item.label,
            primaryMatchRange: SaseCompletionText.emphasis(of: typed, in: item.label),
            secondaryText: detail,
            badges: [],
            accessibilityLabel: [item.label, kind, detail ?? ""].filter { !$0.isEmpty }
                .joined(separator: ", "),
            accessibilityHint: "Insert this SASE completion"
        )
    }

    /// LSP CompletionItemKind values the server sends.
    private static let kinds: [Int: (label: String, symbol: String)] = [
        1: ("text", "textformat"),
        3: ("function", "function"),
        5: ("field", "character.cursor.ibeam"),
        6: ("variable", "character.cursor.ibeam"),
        7: ("class", "square.stack"),
        9: ("module", "shippingbox"),
        12: ("value", "equal.circle"),
        14: ("keyword", "percent"),
        15: ("snippet", "curlybraces"),
        17: ("file", "doc.text"),
        18: ("reference", "link"),
        19: ("folder", "folder"),
        20: ("option", "list.bullet"),
        23: ("event", "bolt"),
        24: ("operator", "plus.forwardslash.minus"),
    ]
}

/// One reply with the exact text it answered. The rows may outlive that text
/// for display inside the same token. Their edits may not.
public struct SaseCompletionReply: Sendable {
    public let snapshot: SaseCompletionSnapshot
    /// Usable rows in server order.
    public let items: [SaseLspCompletionItem]
    private let payload: SasePayload

    public init(
        snapshot: SaseCompletionSnapshot, payload: SasePayload, items: [SaseLspCompletionItem]
    ) {
        self.snapshot = snapshot
        self.payload = payload
        self.items = SaseCompletion.fresh(items, in: payload, at: snapshot.input.position)
    }

    /// Every fresh row at the caret this reply answered. After an edit in the
    /// same token, only the rows that still match it. Empty anywhere else.
    public func rows(in live: SasePayload, at caret: SasePayload.Position) -> [SaseCompletionRow] {
        let origin = snapshot.input.position
        guard live.itemIndex == payload.itemIndex, live.isTail == payload.isTail,
            live.lines.count == payload.lines.count, caret.line == origin.line,
            live.lines.indices.contains(caret.line),
            zip(live.lines, payload.lines).enumerated().allSatisfy({ index, pair in
                index == caret.line || pair.0.text.utf8.elementsEqual(pair.1.text.utf8)
            })
        else { return [] }

        let old = Array(payload.lines[origin.line].text.utf16)
        let new = Array(live.lines[caret.line].text.utf16)
        guard (0...old.count).contains(origin.character), (0...new.count).contains(caret.character),
            old[origin.character...].elementsEqual(new[caret.character...])
        else { return [] }
        let isFresh = origin == caret && old == new
        if !isFresh {
            guard let place = SaseCompletionTokenPlace(in: live, at: caret),
                place == SaseCompletionTokenPlace(in: payload, at: origin)
            else { return [] }
        }
        // An edit start survives only where the text before it is untouched.
        let kept = zip(old[..<origin.character], new[..<caret.character])
            .prefix { $0 == $1 }.count

        // Rows share a handful of ranges, so read each piece of text once.
        var texts: [NSRange: (typed: String, live: String)?] = [:]
        return items.compactMap { item in
            let range = item.textEdit?.range ?? .init(start: origin.lsp, end: origin.lsp)
            let start = range.start.character
            guard start <= kept else { return nil }
            let end = range.end.character + caret.character - origin.character
            let key = NSRange(location: start, length: end - start)
            if texts[key] == nil {
                let typed = live.text(line: caret.line, from: start, to: caret.character)
                let replaced = live.text(line: caret.line, from: start, to: end)
                texts[key] = .some(typed.flatMap { typed in replaced.map { (typed, $0) } })
            }
            guard let text = texts[key] ?? nil,
                isFresh || SaseCompletionText.matches(item, typed: text.typed)
            else { return nil }
            return SaseCompletionRow(item: item, typed: text.typed, live: text.live)
        }
    }
}

extension SasePayload.Position {
    var lsp: SaseLspPosition { .init(line: line, character: character) }
}

enum SaseCompletionText {
    private static let sigils = Set("#%@+!/")

    /// Case-insensitive prefix after ignoring a leading sigil on either side.
    static func matches(_ item: SaseLspCompletionItem, typed: String) -> Bool {
        let query = body(typed)
        if query.isEmpty { return true }
        return [item.filterText, item.label].contains { candidate in
            candidate.map { prefixCount(of: query, in: body($0)) != nil } ?? false
        }
    }

    static func isExact(_ item: SaseLspCompletionItem, typed: String) -> Bool {
        let query = body(typed)
        guard !query.isEmpty else { return false }
        return [item.filterText, item.label].contains { candidate in
            candidate.map { body($0).compare(query, options: .caseInsensitive) == .orderedSame }
                ?? false
        }
    }

    /// Character range of the typed letters inside the shown label.
    static func emphasis(of typed: String, in label: String) -> Range<Int>? {
        guard !typed.isEmpty else { return nil }
        if let count = prefixCount(of: typed[...], in: label[...]) { return 0..<count }
        let query = body(typed)
        let text = body(label)
        guard !query.isEmpty, let count = prefixCount(of: query, in: text) else { return nil }
        let offset = label.count - text.count
        return offset..<(offset + count)
    }

    private static func body(_ text: String) -> Substring {
        guard let first = text.first, sigils.contains(first) else { return text[...] }
        return text.dropFirst()
    }

    /// Characters of `text` that `query` covers from its start. Almost every
    /// label is ASCII, and one list can hold well over a thousand rows.
    private static func prefixCount(of query: Substring, in text: Substring) -> Int? {
        var bytes = text.utf8.makeIterator()
        var count = 0
        for byte in query.utf8 {
            guard byte < 0x80, let other = bytes.next(), other < 0x80 else {
                return text.range(of: query, options: [.caseInsensitive, .anchored]).map {
                    text.distance(from: text.startIndex, to: $0.upperBound)
                }
            }
            guard lowercased(byte) == lowercased(other) else { return nil }
            count += 1
        }
        return count
    }

    private static func lowercased(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) ? byte | 0x20 : byte
    }
}
