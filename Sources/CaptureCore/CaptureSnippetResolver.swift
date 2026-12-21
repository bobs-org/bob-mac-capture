import Foundation

/// One local typing snippet: a trigger sequence typed immediately before the
/// caret, and the replacement text that should take its place.
public struct CaptureSnippet: Equatable, Sendable {
    public let trigger: String
    public let replacement: String

    public init(trigger: String, replacement: String) {
        self.trigger = trigger
        self.replacement = replacement
    }
}

/// A deterministic single-point source edit that replaces a caret-adjacent
/// snippet trigger with its replacement text, plus the resulting selection
/// (first tabstop, or `exitUTF16` when the plan has no stops).
public struct CaptureSnippetEdit: Equatable, Sendable {
    public let replacementRange: NSRange
    public let replacementText: String
    public let resultingSelection: NSRange
    public let entry: SnipstopExportEntry?
    public let stopsUTF16: [SnipstopPlannedStop]
    public let exitUTF16: Int

    public init(
        replacementRange: NSRange,
        replacementText: String,
        resultingSelection: NSRange,
        entry: SnipstopExportEntry? = nil,
        stopsUTF16: [SnipstopPlannedStop] = [],
        exitUTF16: Int = 0
    ) {
        self.replacementRange = replacementRange
        self.replacementText = replacementText
        self.resultingSelection = resultingSelection
        self.entry = entry
        self.stopsUTF16 = stopsUTF16
        self.exitUTF16 = exitUTF16
    }
}

/// Resolves a caret-adjacent snippet trigger to a deterministic edit. Pure and
/// side-effect free: callers are responsible for applying the returned edit.
public enum CaptureSnippetResolver {
    /// Requires a collapsed caret. Looks up the longest catalog trigger
    /// immediately before the caret in `snapshot`, then applies the prose-safe
    /// guard (including an optional current-draft `parse`).
    public static func resolve(
        in text: String,
        selectedRange: NSRange,
        snapshot: SnipstopCatalogSnapshot,
        parse: CaptureParseResponse?,
        projectLabel: String? = nil,
        projectLabelForEntry: ((SnipstopExportEntry) -> String?)? = nil
    ) -> CaptureSnippetEdit? {
        let ns = text as NSString
        guard selectedRange.length == 0,
            selectedRange.location >= 0,
            selectedRange.location <= ns.length
        else {
            return nil
        }
        guard snapshot.tabMode != .off else {
            return nil
        }
        let maxLen = min(snapshot.maxTriggerUTF16Length, selectedRange.location)
        guard maxLen > 0 else {
            return nil
        }
        for length in stride(from: maxLen, through: 1, by: -1) {
            let triggerRange = NSRange(
                location: selectedRange.location - length, length: length)
            let slice = ns.substring(with: triggerRange)
            let entry: SnipstopExportEntry?
            if let word = snapshot.wordEntriesByTrigger[slice] {
                entry = word
            } else if let suffix = snapshot.suffixEntries.first(where: { $0.trigger == slice }) {
                entry = suffix
            } else {
                continue
            }
            guard let entry else {
                continue
            }
            guard
                CaptureSnippetProseGuard.allows(
                    text: text, triggerRange: triggerRange, entry: entry, parse: parse)
            else {
                continue
            }
            guard entry.directTab else {
                return nil
            }
            let payload = parse.flatMap { parse in
                parse.input == text
                    ? SasePayload.containing(draftRange: triggerRange, in: parse) : nil
            }
            if let payload, payload.isTail, containsNewline(entry.text) {
                continue
            }
            return edit(
                entry: entry,
                replacing: triggerRange,
                payload: payload,
                projectLabel: entry.text.contains("#{project}")
                    ? projectLabelForEntry?(entry) ?? projectLabel : projectLabel
            )
        }
        return nil
    }

    /// Builds an insertion for the picker or direct-Tab path. The SASE
    /// payload controls tail/fence eligibility, indentation, and project
    /// binding; an unbound `#{project}` entry is quarantined.
    public static func edit(
        entry: SnipstopExportEntry,
        replacing range: NSRange,
        payload: SasePayload? = nil,
        projectLabel: String? = nil
    ) -> CaptureSnippetEdit? {
        var text = entry.text
        var stops = entry.stopsUTF16
        var exit = entry.exitUTF16
        if text.contains("#{project}") {
            guard let projectLabel,
                let resolved = replacingProject(
                    in: text, stops: stops, exit: exit,
                    with: projectLabel)
            else { return nil }
            text = resolved.text
            stops = resolved.stops
            exit = resolved.exit
        }

        if let payload {
            guard payload.containsDraftRange(range) else { return nil }
            if payload.isTail && containsNewline(text) { return nil }
            if !payload.isTail,
                let prefix = payload.lines.first?.source.structuralPrefix,
                !prefix.isEmpty, containsNewline(text)
            {
                let before = text
                text = SnipstopExpansionPlanner.reindent(
                    before, structuralPrefix: prefix)
                stops = stops.map { stop in
                    let start =
                        stop.location + newlineCount(before, beforeUTF16: stop.location)
                        * prefix.utf16.count
                    let endOffset = stop.location + stop.length
                    let end =
                        endOffset + newlineCount(before, beforeUTF16: endOffset)
                        * prefix.utf16.count
                    return SnipstopPlannedStop(
                        index: stop.index, location: start, length: end - start)
                }
                exit += newlineCount(before, beforeUTF16: exit) * prefix.utf16.count
            }
        }

        let selection: NSRange
        if let first = stops.first {
            selection = NSRange(location: range.location + first.location, length: first.length)
        } else {
            selection = NSRange(location: range.location + exit, length: 0)
        }
        return CaptureSnippetEdit(
            replacementRange: range,
            replacementText: text,
            resultingSelection: selection,
            entry: entry,
            stopsUTF16: stops,
            exitUTF16: exit
        )
    }

    /// Backward-compatible `--` → `—` lookup against the built-in fallback
    /// snapshot, with no capture-parse veto.
    public static func resolve(
        in text: NSString,
        selectedRange: NSRange
    ) -> CaptureSnippetEdit? {
        resolve(
            in: text as String,
            selectedRange: selectedRange,
            snapshot: .fallback,
            parse: nil
        )
    }

    private static func replacingProject(
        in text: String,
        stops: [SnipstopPlannedStop],
        exit: Int,
        with project: String
    ) -> (text: String, stops: [SnipstopPlannedStop], exit: Int)? {
        let ns = text as NSString
        let token = "#{project}"
        var ranges: [NSRange] = []
        var cursor = 0
        while cursor < ns.length {
            let found = ns.range(
                of: token, options: [],
                range: NSRange(
                    location: cursor, length: ns.length - cursor))
            if found.location == NSNotFound { break }
            ranges.append(found)
            cursor = NSMaxRange(found)
        }
        guard !ranges.isEmpty else { return (text, stops, exit) }

        func mapped(_ offset: Int) -> Int? {
            var delta = 0
            for range in ranges {
                if offset <= range.location { break }
                if offset < NSMaxRange(range) { return nil }
                delta += project.utf16.count - range.length
            }
            return offset + delta
        }

        let transformedStops = stops.compactMap { stop -> SnipstopPlannedStop? in
            guard let start = mapped(stop.location),
                let end = mapped(stop.location + stop.length)
            else { return nil }
            return SnipstopPlannedStop(
                index: stop.index, location: start, length: end - start)
        }
        guard transformedStops.count == stops.count, let transformedExit = mapped(exit) else {
            return nil
        }
        var result = text
        for range in ranges.reversed() {
            result = (result as NSString).replacingCharacters(in: range, with: project)
        }
        return (result, transformedStops, transformedExit)
    }

    private static func containsNewline(_ text: String) -> Bool {
        text.contains("\n") || text.contains("\r")
    }

    private static func newlineCount(_ text: String, beforeUTF16 offset: Int) -> Int {
        let ns = text as NSString
        let safeOffset = min(max(0, offset), ns.length)
        return ns.substring(to: safeOffset).reduce(into: 0) { count, character in
            if character == "\n" { count += 1 }
        }
    }
}
