import Foundation

/// Two-layer prose-safe gate for direct-`Tab` snippet expansion.
///
/// Layer A is a synchronous lexical veto (boundaries, `--` shift protection,
/// code spans, wiki-links, syntax-sigil tokens). Layer B is the authoritative
/// `bob capture-parse` UTF-8→UTF-16 semantic-span veto when the parse still
/// describes the current draft.
public enum CaptureSnippetProseGuard {
    /// Returns whether `entry` may expand at `triggerRange` in `text`.
    public static func allows(
        text: String,
        triggerRange: NSRange,
        entry: SnipstopExportEntry,
        parse: CaptureParseResponse?
    ) -> Bool {
        let ns = text as NSString
        guard triggerRange.location >= 0,
            NSMaxRange(triggerRange) <= ns.length
        else {
            return false
        }
        let inSasePayload =
            parse.flatMap { parse in
                parse.input == text
                    ? SasePayload.containing(draftRange: triggerRange, in: parse) : nil
            } != nil
        guard
            layerAAllows(
                ns: ns, triggerRange: triggerRange, entry: entry,
                inSasePayload: inSasePayload)
        else {
            return false
        }
        return layerBAllows(
            text: text, triggerRange: triggerRange, parse: parse,
            inSasePayload: inSasePayload)
    }

    private static func layerAAllows(
        ns: NSString,
        triggerRange: NSRange,
        entry: SnipstopExportEntry,
        inSasePayload: Bool
    ) -> Bool {
        let left = scalarBefore(ns, utf16Offset: triggerRange.location)
        let right = scalarAt(ns, utf16Offset: NSMaxRange(triggerRange))
        switch entry.match {
        case .word:
            if !wordLeftBoundaryAllows(left, prefix: ns.substring(to: triggerRange.location)) {
                return false
            }
            if !wordRightBoundaryAllows(right) {
                return false
            }
        case .suffix:
            if left == Unicode.Scalar("-") {
                return false
            }
            if let right, right == Unicode.Scalar("-") || isASCIIDigit(right) {
                return false
            }
            if isStandaloneShiftLine(ns: ns, triggerRange: triggerRange) {
                return false
            }
        }
        if !inSasePayload && isInsideCode(ns: ns, triggerRange: triggerRange) {
            return false
        }
        if isInsideLink(ns: ns, triggerRange: triggerRange, open: "[[", close: "]]")
            || isInsideLink(ns: ns, triggerRange: triggerRange, open: "((", close: "))")
        {
            return false
        }
        if !inSasePayload && isSyntaxSigilToken(ns: ns, triggerRange: triggerRange) {
            return false
        }
        return true
    }

    private static func layerBAllows(
        text: String,
        triggerRange: NSRange,
        parse: CaptureParseResponse?,
        inSasePayload: Bool
    ) -> Bool {
        guard let parse, parse.input == text else {
            return true
        }
        if parse.mode == "pomodoro_shift" || parse.pomodoroShift != nil {
            return false
        }
        for span in parse.spans {
            guard let range = utf16Range(in: text, start: span.start, end: span.end)
            else {
                continue
            }
            let category = captureSemanticCategory(forSpan: span, mode: parse.mode)
            if category == .saseBlockPayload {
                if rangesOverlap(range, triggerRange) && !inSasePayload { return false }
                continue
            }
            if category != .neutral && rangesOverlap(range, triggerRange) {
                return false
            }
        }
        let items: [(range: CaptureRange, mode: String)]
        if parse.items.isEmpty {
            items = [
                (CaptureRange(start: 0, end: text.utf8.count), parse.mode)
            ]
        } else {
            items = parse.items.map { ($0.range, $0.mode) }
        }
        for item in items where item.mode == "pomodoro_shift" {
            guard
                let range = utf16Range(
                    in: text, start: item.range.start, end: item.range.end)
            else {
                continue
            }
            if rangesOverlap(range, triggerRange) {
                return false
            }
        }
        return true
    }

    private static func wordLeftBoundaryAllows(
        _ scalar: Unicode.Scalar?, prefix: String
    ) -> Bool {
        guard let scalar else {
            return true
        }
        if CharacterSet.whitespacesAndNewlines.contains(scalar) {
            return true
        }
        if scalar == "(" || scalar == "\"" || scalar == "'"
            || scalar == "\u{2014}" || scalar == "\u{2013}"
        {
            return true
        }
        if scalar == "[" {
            return prefix.unicodeScalars.dropLast().last != "["
        }
        return false
    }

    private static func wordRightBoundaryAllows(_ scalar: Unicode.Scalar?) -> Bool {
        guard let scalar else {
            return true
        }
        if CharacterSet.whitespacesAndNewlines.contains(scalar) {
            return true
        }
        if scalar == "_" || CharacterSet.letters.contains(scalar)
            || CharacterSet.decimalDigits.contains(scalar)
        {
            return false
        }
        return true
    }

    private static func isStandaloneShiftLine(ns: NSString, triggerRange: NSRange) -> Bool {
        let lineRange = ns.lineRange(for: NSRange(location: triggerRange.location, length: 0))
        let line = ns.substring(with: lineRange)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("--") else {
            return false
        }
        let rest = line.dropFirst(2)
        return rest.isEmpty || rest.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func isInsideCode(ns: NSString, triggerRange: NSRange) -> Bool {
        var inFence = false
        var loc = 0
        let caret = triggerRange.location
        while loc <= ns.length {
            let probe = min(loc, max(ns.length - 1, 0))
            let lineRange =
                ns.length == 0
                ? NSRange(location: 0, length: 0)
                : ns.lineRange(for: NSRange(location: probe, length: 0))
            let rawLine = ns.substring(with: lineRange)
            let line = rawLine.trimmingCharacters(in: .newlines)
            let isFence = line.trimmingCharacters(in: .whitespaces).hasPrefix("```")
            let lineStart = lineRange.location
            let lineEnd = NSMaxRange(lineRange)
            let onLine =
                caret >= lineStart && caret < lineEnd
                || (caret == ns.length && lineEnd == ns.length)
            if onLine {
                if inFence || isFence {
                    return true
                }
                return oddUnescapedTicks(
                    ns: ns, from: lineStart, to: caret)
            }
            if isFence {
                inFence.toggle()
            }
            let next = NSMaxRange(lineRange)
            if next <= loc {
                break
            }
            loc = next
        }
        return inFence
    }

    private static func oddUnescapedTicks(ns: NSString, from start: Int, to end: Int) -> Bool {
        var i = start
        var ticks = 0
        while i < end {
            if i + 2 < end, ns.substring(with: NSRange(location: i, length: 3)) == "```" {
                i += 3
                continue
            }
            if unit(ns, i) == "`" && !isEscaped(ns, at: i) {
                ticks += 1
            }
            i += 1
        }
        return ticks % 2 == 1
    }

    private static func isInsideLink(
        ns: NSString, triggerRange: NSRange, open: String, close: String
    ) -> Bool {
        let haystack = ns
        let openLen = (open as NSString).length
        let closeLen = (close as NSString).length
        var i = 0
        var openAt: Int?
        while i < haystack.length {
            if i + openLen <= haystack.length,
                haystack.substring(with: NSRange(location: i, length: openLen)) == open
            {
                if openAt == nil {
                    openAt = i
                }
                i += openLen
                continue
            }
            if let start = openAt,
                i + closeLen <= haystack.length,
                haystack.substring(with: NSRange(location: i, length: closeLen)) == close
            {
                let link = NSRange(location: start, length: i + closeLen - start)
                if rangesOverlap(link, triggerRange) {
                    return true
                }
                openAt = nil
                i += closeLen
                continue
            }
            i += 1
        }
        if let start = openAt, NSMaxRange(triggerRange) > start {
            return true
        }
        return false
    }

    private static func isSyntaxSigilToken(ns: NSString, triggerRange: NSRange) -> Bool {
        var start = triggerRange.location
        while start > 0 {
            let scalar = scalarBefore(ns, utf16Offset: start)
            if scalar == nil || CharacterSet.whitespacesAndNewlines.contains(scalar!) {
                break
            }
            start -= utf16Width(of: scalar!, endingAt: start, in: ns)
        }
        var end = NSMaxRange(triggerRange)
        while end < ns.length {
            guard let scalar = scalarAt(ns, utf16Offset: end) else {
                break
            }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                break
            }
            end += utf16Width(of: scalar, startingAt: end, in: ns)
        }
        guard end > start else {
            return false
        }
        let token = ns.substring(with: NSRange(location: start, length: end - start))
        if let first = token.unicodeScalars.first {
            switch first {
            case "@", "#", "%", "/", "^", "~", "&", "*", "=":
                return true
            default:
                break
            }
        }
        return token.contains("/") || token.contains("://")
    }

    private static func rangesOverlap(_ a: NSRange, _ b: NSRange) -> Bool {
        NSIntersectionRange(a, b).length > 0
            || (a.length == 0 && NSLocationInRange(a.location, b))
            || (b.length == 0 && NSLocationInRange(b.location, a))
    }

    private static func scalarBefore(_ ns: NSString, utf16Offset: Int) -> Unicode.Scalar? {
        guard utf16Offset > 0 else {
            return nil
        }
        let prefix = ns.substring(to: utf16Offset)
        return prefix.unicodeScalars.last
    }

    private static func scalarAt(_ ns: NSString, utf16Offset: Int) -> Unicode.Scalar? {
        guard utf16Offset < ns.length else {
            return nil
        }
        let suffix = ns.substring(from: utf16Offset)
        return suffix.unicodeScalars.first
    }

    private static func utf16Width(
        of scalar: Unicode.Scalar, startingAt offset: Int, in ns: NSString
    ) -> Int {
        let encoded = String(scalar).utf16.count
        return min(encoded, ns.length - offset)
    }

    private static func utf16Width(
        of scalar: Unicode.Scalar, endingAt offset: Int, in ns: NSString
    ) -> Int {
        let encoded = String(scalar).utf16.count
        return min(encoded, offset)
    }

    private static func isASCIIDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 0x30 && scalar.value <= 0x39
    }

    private static func unit(_ ns: NSString, _ index: Int) -> String {
        ns.substring(with: NSRange(location: index, length: 1))
    }

    private static func isEscaped(_ ns: NSString, at index: Int) -> Bool {
        var backslashes = 0
        var cursor = index
        while cursor > 0, unit(ns, cursor - 1) == "\\" {
            backslashes += 1
            cursor -= 1
        }
        return backslashes % 2 == 1
    }
}
