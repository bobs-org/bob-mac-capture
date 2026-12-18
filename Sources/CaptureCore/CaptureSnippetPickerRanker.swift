import Foundation

/// Match tier for one `Ctrl-G S` picker row.
public enum CaptureSnippetPickerMatch: Sendable, Equatable {
    case exact
    case prefix
    case body
}

/// One canonical row in the `Ctrl-G S` snippet picker: the canonical entry
/// plus its capitalized alias variant (when the catalog defines one) for
/// preview and insertion.
public struct CaptureSnippetPickerRankedRow: Sendable, Equatable {
    public let entry: SnipstopExportEntry
    public let capitalizedTrigger: String?
    public let capitalizedText: String?
    public let capitalizedEntry: SnipstopExportEntry?
    public let match: CaptureSnippetPickerMatch?

    public init(
        entry: SnipstopExportEntry,
        capitalizedTrigger: String? = nil,
        capitalizedText: String? = nil,
        capitalizedEntry: SnipstopExportEntry? = nil,
        match: CaptureSnippetPickerMatch? = nil
    ) {
        self.entry = entry
        self.capitalizedTrigger = capitalizedTrigger
        self.capitalizedText = capitalizedText
        self.capitalizedEntry = capitalizedEntry
        self.match = match
    }

    /// The entry to preview and insert for `query`: the capitalized variant
    /// when the query begins with uppercase matching the alias, else the
    /// canonical entry.
    public func displayEntry(for query: String) -> SnipstopExportEntry {
        guard let capitalizedEntry,
            let first = query.first,
            first.isUppercase
        else {
            return entry
        }
        return capitalizedEntry
    }

    /// The trigger to display for `query`, following `displayEntry`.
    public func displayTrigger(for query: String) -> String {
        displayEntry(for: query).trigger
    }
}

/// Pure-Swift ranker for the `Ctrl-G S` snippet picker card. Groups entries
/// by `canonical`, ranks strictly by exact trigger, then prefix, then
/// body/description substring, with deterministic alphabetical tie-breaking.
/// An empty query returns every canonical entry sorted alphabetically.
public enum CaptureSnippetPickerRanker: Sendable {
    public static func rank(
        entries: [SnipstopExportEntry], query: String
    ) -> [CaptureSnippetPickerRankedRow] {
        let rows = canonicalRows(entries: entries)
        let folded = query.lowercased()
        guard !folded.isEmpty else {
            return rows.sorted { $0.entry.canonical < $1.entry.canonical }
                .map { row in
                    CaptureSnippetPickerRankedRow(
                        entry: row.entry,
                        capitalizedTrigger: row.capitalizedTrigger,
                        capitalizedText: row.capitalizedText,
                        capitalizedEntry: row.capitalizedEntry,
                        match: nil
                    )
                }
        }
        var exact: [CanonicalRow] = []
        var prefix: [CanonicalRow] = []
        var body: [CanonicalRow] = []
        for row in rows {
            let tier = tierForRow(row, foldedQuery: folded)
            switch tier {
            case .exact:
                exact.append(row)
            case .prefix:
                prefix.append(row)
            case .body:
                body.append(row)
            case nil:
                continue
            }
        }
        var ranked: [CaptureSnippetPickerRankedRow] = []
        for (tier, group) in [
            (CaptureSnippetPickerMatch.exact, exact),
            (.prefix, prefix),
            (.body, body),
        ] as [(CaptureSnippetPickerMatch, [CanonicalRow])] {
            for row in group.sorted(by: { $0.entry.canonical < $1.entry.canonical }) {
                ranked.append(
                    CaptureSnippetPickerRankedRow(
                        entry: row.entry,
                        capitalizedTrigger: row.capitalizedTrigger,
                        capitalizedText: row.capitalizedText,
                        capitalizedEntry: row.capitalizedEntry,
                        match: tier
                    ))
            }
        }
        return ranked
    }

    private struct CanonicalRow {
        let entry: SnipstopExportEntry
        let aliases: [SnipstopExportEntry]
        let capitalizedTrigger: String?
        let capitalizedText: String?
        let capitalizedEntry: SnipstopExportEntry?
    }

    private static func canonicalRows(
        entries: [SnipstopExportEntry]
    ) -> [CanonicalRow] {
        var grouped: [String: [SnipstopExportEntry]] = [:]
        for entry in entries {
            grouped[entry.canonical, default: []].append(entry)
        }
        return grouped.map { canonical, spellings in
            let sorted = spellings.sorted { $0.trigger < $1.trigger }
            let canonicalEntry =
                sorted.first { $0.trigger == canonical } ?? sorted[0]
            let others = sorted.filter { $0.trigger != canonicalEntry.trigger }
            let capitalized = others.first {
                $0.trigger.lowercased() == canonical.lowercased()
                    && $0.trigger.first?.isUppercase == true
            }
            return CanonicalRow(
                entry: canonicalEntry,
                aliases: others,
                capitalizedTrigger: capitalized?.trigger,
                capitalizedText: capitalized?.text,
                capitalizedEntry: capitalized
            )
        }
    }

    private static func tierForRow(
        _ row: CanonicalRow, foldedQuery: String
    ) -> CaptureSnippetPickerMatch? {
        let triggers = ([row.entry] + row.aliases).map { $0.trigger.lowercased() }
        if triggers.contains(foldedQuery) {
            return .exact
        }
        if triggers.contains(where: { $0.hasPrefix(foldedQuery) }) {
            return .prefix
        }
        let haystacks = ([row.entry] + row.aliases).flatMap { entry in
            [entry.text.lowercased(), entry.description?.lowercased() ?? ""]
        }
        if haystacks.contains(where: { $0.contains(foldedQuery) }) {
            return .body
        }
        return nil
    }
}
