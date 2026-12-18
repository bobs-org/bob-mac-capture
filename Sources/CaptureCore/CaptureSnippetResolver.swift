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
        parse: CaptureParseResponse?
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
            guard entry.directTab else {
                return nil
            }
            guard
                CaptureSnippetProseGuard.allows(
                    text: text, triggerRange: triggerRange, entry: entry, parse: parse)
            else {
                return nil
            }
            return makeEdit(triggerRange: triggerRange, entry: entry)
        }
        return nil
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

    private static func makeEdit(
        triggerRange: NSRange, entry: SnipstopExportEntry
    ) -> CaptureSnippetEdit {
        let selection: NSRange
        if let first = entry.stopsUTF16.first {
            selection = NSRange(
                location: triggerRange.location + first.location,
                length: first.length
            )
        } else {
            selection = NSRange(
                location: triggerRange.location + entry.exitUTF16,
                length: 0
            )
        }
        return CaptureSnippetEdit(
            replacementRange: triggerRange,
            replacementText: entry.text,
            resultingSelection: selection,
            entry: entry,
            stopsUTF16: entry.stopsUTF16,
            exitUTF16: entry.exitUTF16
        )
    }
}
