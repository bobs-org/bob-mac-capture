import Foundation

/// Bob's byte offset and the exact structural bytes outside one recipe line.
public struct SasePayloadSource: Codable, Equatable, Sendable {
    public let lineStart: Int
    public let structuralPrefix: String
    public let lineEnding: String
    /// Draft byte offsets of the marker that opened this recipe: `%sase:` on
    /// a tail, the whole opener line on a fence. Grammar 54 always sends
    /// them; an older Bob omits both.
    public let markerStart: Int?
    public let markerEnd: Int?

    public init(
        lineStart: Int,
        structuralPrefix: String,
        lineEnding: String,
        markerStart: Int? = nil,
        markerEnd: Int? = nil
    ) {
        self.lineStart = lineStart
        self.structuralPrefix = structuralPrefix
        self.lineEnding = lineEnding
        self.markerStart = markerStart
        self.markerEnd = markerEnd
    }

    private enum CodingKeys: String, CodingKey {
        case lineStart = "line_start"
        case structuralPrefix = "structural_prefix"
        case lineEnding = "line_ending"
        case markerStart = "marker_start"
        case markerEnd = "marker_end"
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

    /// The machine Bob read on the marker. The range covers the name alone,
    /// so a fence opener's `@` stays with the marker.
    public struct Machine: Equatable, Sendable {
        public let name: String
        public let hue: PomodoroHomeHue?
        public let draftRange: NSRange
    }

    /// Bob numbers items from one and omits the array for a single item.
    public let itemIndex: Int
    public let lines: [Line]
    public let text: String
    /// UTF-16 range of the marker including a glued machine name and Bob's
    /// optional separating space.
    public let tailMarkerRange: NSRange?
    /// The machine named on this recipe's marker; nil means the default.
    public let machine: Machine?

    public var isTail: Bool { tailMarkerRange != nil }
    public var isEmptyTail: Bool { isTail && text.isEmpty }

    public static func all(in parse: CaptureParseResponse) -> [Self] {
        guard CaptureGrammarGate.supportsSaseBlocks(parse.grammar),
            parse.spans.contains(where: { $0.kind == "sase_block_payload" }),
            let validated = validatedSpanRanges(in: parse.input, spans: parse.spans)
        else { return [] }

        var remaining = validated.filter { $0.span.kind == "sase_block_payload" }[...]
        let supportsMachines = CaptureGrammarGate.supportsSaseMachines(parse.grammar)
        let machines =
            supportsMachines ? validated.filter { $0.span.kind == "sase_machine" } : []
        func recipe(_ index: Int, _ spans: ArraySlice<ValidatedCaptureSpan>) -> Self? {
            Self(
                itemIndex: index, draft: parse.input, spans: spans, machines: machines,
                usesMarkerOffsets: supportsMachines)
        }
        if parse.items.isEmpty {
            guard let recipe = recipe(1, remaining) else {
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
                let recipe = recipe(item.index, spans)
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

    private init?(
        itemIndex: Int,
        draft: String,
        spans: ArraySlice<ValidatedCaptureSpan>,
        machines: [ValidatedCaptureSpan],
        usesMarkerOffsets: Bool
    ) {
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
            let cr = UInt8(ascii: "\r")
            let isBreak: (UInt8) -> Bool = { $0 == lf || $0 == cr }
            let previousByte = source.lineStart == 0 ? nil : draft.utf8[..<header.lowerBound].last
            let splitsCRLF = previousByte == cr && draft.utf8[header.lowerBound...].first == lf
            let validLineStart =
                source.lineStart == 0 || (previousByte.map(isBreak) == true && !splitsCRLF)
            let validEnding =
                ending.isEmpty
                ? after.isEmpty
                : after.starts(with: ending)
                    && !(source.lineEnding == "\r" && after.dropFirst().first == lf)
            guard validLineStart,
                before.starts(with: source.structuralPrefix.utf8),
                !before.contains(where: isBreak), !draft[item.range].utf8.contains(where: isBreak),
                ["", "\n", "\r\n", "\r"].contains(source.lineEnding),
                validEnding
            else { return nil }

            let range = NSRange(item.range, in: draft)
            if usesMarkerOffsets, let markerStart = source.markerStart,
                let markerEnd = source.markerEnd
            {
                // Bob's offsets say where the marker is: on the payload's own
                // line for a tail, on an earlier line for a fence.
                guard markerStart <= markerEnd, markerEnd <= span.start,
                    stringRange(in: draft, start: markerStart, end: markerEnd) != nil
                else { return nil }
                if markerStart >= source.lineStart {
                    guard spans.count == 1,
                        let tail = utf16Range(in: draft, start: markerStart, end: span.start)
                    else { return nil }
                    marker = tail
                } else if before.count > source.structuralPrefix.utf8.count {
                    return nil
                }
            } else if before.count > source.structuralPrefix.utf8.count {
                // Before grammar 54 the only permitted tail check is the
                // literal marker just before Bob's span. Never search the
                // header or parse the body.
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
        self.machine = Self.machine(in: draft, spans: spans, machines: machines)
    }

    /// The one `sase_machine` span between this recipe's marker and its first
    /// payload byte. A fence span carries the opener's `@`; a tail span is
    /// the bare name.
    private static func machine(
        in draft: String,
        spans: ArraySlice<ValidatedCaptureSpan>,
        machines: [ValidatedCaptureSpan]
    ) -> Machine? {
        guard let first = spans.first, let start = first.span.sasePayloadSource?.markerStart,
            let found = machines.first(where: {
                $0.span.start >= start && $0.span.end <= first.span.start
            })
        else { return nil }
        let token = draft[found.range]
        let name = token.first == "@" ? token.dropFirst() : token
        guard !name.isEmpty else { return nil }
        return Machine(
            name: String(name),
            hue: found.span.hue,
            draftRange: NSRange(name.startIndex..<name.endIndex, in: draft)
        )
    }
}

extension SasePayload {
    private init(_ old: Self, lines: [Line], shift: Int = 0) {
        func moved(_ range: NSRange) -> NSRange {
            NSRange(location: range.location + shift, length: range.length)
        }
        itemIndex = old.itemIndex
        self.lines = lines
        text = lines.map(\.text).joined(separator: "\n")
        tailMarkerRange = old.tailMarkerRange.map(moved)
        machine = old.machine.map {
            Machine(name: $0.name, hue: $0.hue, draftRange: moved($0.draftRange))
        }
    }

    /// Bob's payloads carried across one edit that ends at the caret, until Bob
    /// has read it. Nil unless the edit stays inside one payload line, since
    /// anything else may change what is a recipe at all.
    public static func projected(
        _ payloads: [Self], from old: String, to new: String, caretUTF16 caret: Int
    ) -> [Self]? {
        let before = Array(old.utf16)
        let after = Array(new.utf16)
        let end = before.count - (after.count - caret)
        guard (0...after.count).contains(caret), end >= 0,
            before[end...].elementsEqual(after[caret...])
        else { return nil }
        var start = zip(before[..<end], after[..<caret]).prefix { $0 == $1 }.count
        // Never cut a surrogate pair that two different scalars share half of.
        if start > 0, UTF16.isLeadSurrogate(after[start - 1]) { start -= 1 }

        let breaks: [UTF16.CodeUnit] = [0x0A, 0x0D]
        guard !before[start..<end].contains(where: breaks.contains),
            !after[start..<caret].contains(where: breaks.contains),
            let target = payloads.firstIndex(where: {
                $0.containsDraftRange(NSRange(location: start, length: end - start))
            }),
            let edited = payloads[target].lines.firstIndex(where: {
                $0.draftRange.location <= start && end <= NSMaxRange($0.draftRange)
            })
        else { return nil }
        let shift = after.count - before.count
        let byteShift = new.utf8.count - old.utf8.count

        func moved(_ line: Line, marker: Bool) -> Line {
            let source = line.source
            return Line(
                text: line.text,
                source: SasePayloadSource(
                    lineStart: source.lineStart + byteShift,
                    structuralPrefix: source.structuralPrefix, lineEnding: source.lineEnding,
                    markerStart: source.markerStart.map { marker ? $0 + byteShift : $0 },
                    markerEnd: source.markerEnd.map { marker ? $0 + byteShift : $0 }),
                draftRange: NSRange(
                    location: line.draftRange.location + shift, length: line.draftRange.length))
        }
        return payloads.enumerated().map { index, payload in
            if index < target { return payload }
            if index > target {
                return Self(
                    payload, lines: payload.lines.map { moved($0, marker: true) }, shift: shift)
            }
            let lines = payload.lines.enumerated().map { number, line in
                if number < edited { return line }
                if number > edited { return moved(line, marker: false) }
                let range = NSRange(
                    location: line.draftRange.location, length: line.draftRange.length + shift)
                let units = after[range.location..<NSMaxRange(range)]
                return Line(
                    text: String(decoding: units, as: UTF16.self), source: line.source,
                    draftRange: range)
            }
            return Self(payload, lines: lines)
        }
    }
}

/// The place right after `%sase:` where a machine name goes, read from Bob's
/// spans. A caret here belongs to the MACHINE menu, not to the recipe, even
/// though an empty recipe can start at the same offset.
public enum SaseMachineSlot: Sendable {
    public static func contains(caretUTF16: Int, in parse: CaptureParseResponse) -> Bool {
        guard CaptureGrammarGate.supportsSaseMachines(parse.grammar),
            let caret = utf8Offset(in: parse.input, utf16Offset: caretUTF16)
        else { return false }
        return contains(caretUTF8: caret, in: parse)
    }

    public static func contains(caretUTF8 caret: Int, in parse: CaptureParseResponse) -> Bool {
        guard CaptureGrammarGate.supportsSaseMachines(parse.grammar) else { return false }
        for (index, span) in parse.spans.enumerated() {
            switch span.kind {
            case "sase_machine":
                // A fence opener's span starts at `@`, never glued to `%sase:`.
                guard index > 0, parse.spans[index - 1].kind == "directive",
                    parse.spans[index - 1].end == span.start
                else { continue }
                if (span.start...span.end).contains(caret) { return true }
            case "sase_block_payload":
                // An unnamed marker offers the menu at its colon unless the
                // recipe is glued to it (`%sase:#plan`).
                guard let source = span.sasePayloadSource,
                    let start = source.markerStart, let end = source.markerEnd,
                    start >= source.lineStart, caret == end,
                    span.start > end || span.start == span.end
                else { continue }
                return true
            default:
                continue
            }
        }
        return false
    }
}

/// The one-click fix Bob attaches to a refused `- %sase: …` bullet.
/// Nil unless the current parse carries an `invalid_sase_block` error with
/// a labeled rewrite, so unrelated diagnostics and older Bob stay plain text.
public enum CaptureSaseBlockRefusal: Sendable {
    public static let code = "invalid_sase_block"

    public static func rewrite(
        in parse: CaptureParseResponse?
    ) -> CaptureDiagnosticRewrite? {
        guard
            let rewrite = parse?.diagnostics.first(where: {
                $0.code == code && $0.severity == "error"
            })?.rewrite,
            !rewrite.label.isEmpty,
            rewrite.start <= rewrite.end
        else {
            return nil
        }
        return rewrite
    }
}
