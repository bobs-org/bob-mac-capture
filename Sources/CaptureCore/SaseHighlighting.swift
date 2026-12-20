import Foundation

extension SasePayload {
    /// Split a diagnostic at line boundaries to leave structural prefixes and
    /// CRLF alone. Preserve point diagnostics for the caret hint.
    public func draftRanges(for range: SaseLspRange) -> [NSRange] {
        guard range.start.line <= range.end.line,
            let start = draftUTF16(
                at: .init(line: range.start.line, character: range.start.character)),
            let end = draftUTF16(at: .init(line: range.end.line, character: range.end.character)),
            start <= end
        else { return [] }
        return (range.start.line...range.end.line).map { index in
            let line = lines[index].draftRange
            let lower = max(start, line.location)
            return NSRange(location: lower, length: min(end, NSMaxRange(line)) - lower)
        }
    }
}

/// Keep paint in the dedented document's coordinate space, independent of
/// where Bob puts the header and line prefixes on the next parse.
public struct SaseTokenOverlay: Sendable {
    private var spans: [(range: NSRange, token: SaseLspToken)] = []

    public init(tokens: [SaseLspToken], in payload: SasePayload) {
        var offset = 0
        let starts = payload.lines.map { line in
            defer { offset += line.draftRange.length + 1 }
            return offset
        }
        for token in tokens {
            let range = token.range
            guard range.start.line == range.end.line,
                let valid = payload.draftRanges(for: range).first, valid.length > 0
            else { continue }
            let start = starts[range.start.line] + range.start.character
            spans.append((NSRange(location: start, length: valid.length), token))
        }
    }

    /// Preserve the unchanged prefix and suffix through each consecutive edit.
    /// Bob's tint shows through where an edit invalidated a token.
    public mutating func shift(from old: String, to new: String) {
        let before = Array(old.utf16)
        let after = Array(new.utf16)
        let limit = min(before.count, after.count)
        var prefix = 0
        while prefix < limit, before[prefix] == after[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < limit - prefix,
            before[before.count - suffix - 1] == after[after.count - suffix - 1]
        {
            suffix += 1
        }
        spans = spans.compactMap { span in
            if NSMaxRange(span.range) <= prefix { return span }
            guard span.range.location >= before.count - suffix else { return nil }
            var range = span.range
            range.location += after.count - before.count
            return (range, span.token)
        }
    }

    /// Delta-decoded tokens and Bob's lines are both in document order.
    public func draftTokens(in payload: SasePayload) -> [(NSRange, SaseLspToken)] {
        var line = 0
        var offset = 0
        return spans.compactMap { span in
            while line < payload.lines.count,
                span.range.location > offset + payload.lines[line].draftRange.length
            {
                offset += payload.lines[line].draftRange.length + 1
                line += 1
            }
            guard
                let start = payload.draftUTF16(
                    at: .init(
                        line: line, character: span.range.location - offset)),
                let end = payload.draftUTF16(
                    at: .init(
                        line: line, character: NSMaxRange(span.range) - offset))
            else { return nil }
            return (NSRange(location: start, length: end - start), span.token)
        }
    }
}
