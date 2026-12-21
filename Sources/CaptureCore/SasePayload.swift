import Foundation

/// Bob's byte offset and the exact structural bytes outside one recipe line.
public struct SasePayloadSource: Codable, Equatable, Sendable {
    public let lineStart: Int
    public let structuralPrefix: String
    public let lineEnding: String

    public init(lineStart: Int, structuralPrefix: String, lineEnding: String) {
        self.lineStart = lineStart
        self.structuralPrefix = structuralPrefix
        self.lineEnding = lineEnding
    }

    private enum CodingKeys: String, CodingKey {
        case lineStart = "line_start"
        case structuralPrefix = "structural_prefix"
        case lineEnding = "line_ending"
    }
}

/// One virtual document per recipe-bearing item. Only Bob's payload spans
/// contribute text. Prefixes, delimiters and original line endings stay in
/// the draft, including when a blank body line contributes just a caret.
public struct SasePayload: Equatable, Sendable {
    public struct Position: Equatable, Sendable {
        public let line: Int
        public let character: Int

        public init(line: Int, character: Int) {
            self.line = line
            self.character = character
        }
    }

    public struct Line: Equatable, Sendable {
        public let text: String
        public let source: SasePayloadSource
        public let draftRange: NSRange

        fileprivate func accepts(_ column: Int) -> Bool {
            guard (0...draftRange.length).contains(column) else { return false }
            let index = text.utf16.index(text.utf16.startIndex, offsetBy: column)
            return index.samePosition(in: text.unicodeScalars) != nil
        }
    }

    /// Bob numbers items from one and omits the array for a single item.
    public let itemIndex: Int
    public let lines: [Line]
    public let text: String
    /// UTF-16 range of the marker including Bob's optional separating space.
    public let tailMarkerRange: NSRange?

    public var isTail: Bool { tailMarkerRange != nil }
    public var isEmptyTail: Bool { isTail && text.isEmpty }

    public static func all(in parse: CaptureParseResponse) -> [Self] {
        guard CaptureGrammarGate.supportsSaseBlocks(parse.grammar),
            parse.spans.contains(where: { $0.kind == "sase_block_payload" }),
            let validated = validatedSpanRanges(in: parse.input, spans: parse.spans)
        else { return [] }

        var remaining = validated.filter { $0.span.kind == "sase_block_payload" }[...]
        if parse.items.isEmpty {
            guard let recipe = Self(itemIndex: 1, draft: parse.input, spans: remaining) else {
                return []
            }
            return [recipe]
        }

        // Both arrays are in draft order. Include a zero-width tail at item.end.
        var result: [Self] = []
        for item in parse.items {
            let spans = remaining.prefix { $0.span.start <= item.range.end }
            remaining = remaining.dropFirst(spans.count)
            guard let first = spans.first, first.span.start >= item.range.start,
                let last = spans.last, last.span.end <= item.range.end,
                let recipe = Self(itemIndex: item.index, draft: parse.input, spans: spans)
            else { continue }
            result.append(recipe)
        }
        return result
    }

    /// Carets include the end of each half-open span so typing at EOL works.
    public static func at(caretUTF16: Int, in parse: CaptureParseResponse) -> Self? {
        all(in: parse).first { $0.position(atDraftUTF16: caretUTF16) != nil }
    }

    /// Returns the payload that wholly owns a one-line draft range. Snippet
    /// triggers must not cross a Bob structural prefix or payload boundary.
    public static func containing(
        draftRange: NSRange, in parse: CaptureParseResponse
    ) -> Self? {
        guard draftRange.location >= 0 else { return nil }
        return all(in: parse).first { $0.containsDraftRange(draftRange) }
    }

    public func containsDraftRange(_ range: NSRange) -> Bool {
        guard range.location >= 0 else { return false }
        let end = NSMaxRange(range)
        return lines.contains { line in
            range.location >= line.draftRange.location
                && end <= NSMaxRange(line.draftRange)
        }
    }

    public func position(atDraftUTF16 offset: Int) -> Position? {
        for (index, line) in lines.enumerated() {
            guard offset >= line.draftRange.location else { return nil }
            let column = offset - line.draftRange.location
            if line.accepts(column) {
                return Position(line: index, character: column)
            }
        }
        return nil
    }

    public func draftUTF16(at position: Position) -> Int? {
        guard lines.indices.contains(position.line) else { return nil }
        let line = lines[position.line]
        guard line.accepts(position.character) else { return nil }
        return line.draftRange.location + position.character
    }

    private init?(itemIndex: Int, draft: String, spans: ArraySlice<ValidatedCaptureSpan>) {
        guard !spans.isEmpty else { return nil }
        var lines: [Line] = []
        var marker: NSRange?
        var nextLineStart: Int?
        for item in spans {
            let span = item.span
            guard let source = span.sasePayloadSource,
                nextLineStart == nil || source.lineStart == nextLineStart,
                let header = stringRange(in: draft, start: source.lineStart, end: span.start)
            else { return nil }

            let before = draft[header].utf8
            let ending = source.lineEnding.utf8
            let after = draft.utf8[item.range.upperBound...]
            let lf = UInt8(ascii: "\n")
            guard source.lineStart == 0 || draft.utf8[..<header.lowerBound].last == lf,
                before.starts(with: source.structuralPrefix.utf8),
                !before.contains(lf), !draft[item.range].utf8.contains(lf),
                ["", "\n", "\r\n"].contains(source.lineEnding),
                ending.isEmpty ? after.isEmpty : after.starts(with: ending)
            else { return nil }

            let range = NSRange(item.range, in: draft)
            if before.count > source.structuralPrefix.utf8.count {
                // The only permitted tail check is the literal marker just
                // before Bob's span. Never search the header or parse the body.
                let expected = before.last == UInt8(ascii: " ") ? "%sase: " : "%sase:"
                guard spans.count == 1,
                    before.suffix(expected.utf8.count).elementsEqual(expected.utf8)
                else { return nil }
                let length = expected.utf16.count
                marker = NSRange(location: range.location - length, length: length)
            }
            lines.append(Line(text: String(draft[item.range]), source: source, draftRange: range))
            nextLineStart = span.end + ending.count
        }
        self.itemIndex = itemIndex
        self.lines = lines
        self.text = lines.map(\.text).joined(separator: "\n")
        self.tailMarkerRange = marker
    }
}
