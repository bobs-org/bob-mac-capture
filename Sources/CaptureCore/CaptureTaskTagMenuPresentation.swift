import Foundation

/// Portable `%o:` TAGS menu (grammar 50). Bob owns the catalog, order,
/// ranking, summaries, descriptions, hues, accelerators, disabled reasons,
/// and every replacement; Swift only lays out the decoded fields. The app
/// never matches tag names itself: the only text work here is finding where
/// Bob's `accelerator` (or the typed query) begins in the displayed name so
/// the row can underline it.
public struct CaptureTaskTagMenuPresentation: Equatable, Sendable {
    public static let menuTitle = "TAGS"

    public let title: String
    /// Quiet header count, shown only when the rows outgrow the viewport.
    public let headerCaption: String?
    public let rows: [Row]
    /// Bob's description of the selected row (or its disabled reason), else
    /// the shared unselected hint.
    public let footer: String
    public let listAccessibilityLabel: String

    public struct Row: Equatable, Sendable {
        /// Displayed `#name`: Bob's canonical `tag`.
        public let tag: String
        public let name: String
        /// Bob's disabled reason on a refused row, else its one-line summary.
        public let secondaryText: String?
        public let description: String?
        public let hue: PomodoroHomeHue?
        /// A configured personal tag (`origin: config`), not a built-in.
        public let isPersonal: Bool
        /// Character ranges within `tag` (the `#` is offset 0).
        public let queryMatchRange: Range<Int>?
        public let acceleratorRange: Range<Int>?
        public let isDisabled: Bool
        public let accessibilityLabel: String
    }

    /// Nil unless `response` is Bob's grammar-50 `task_tag` context, so an
    /// older Bob keeps its generic list.
    public init?(response: CaptureCompletionResponse, selectedIndex: Int?) {
        guard CaptureTypeExpansionContext.isTaskTag(response) else {
            return nil
        }
        let query = response.query ?? ""
        title = Self.menuTitle
        rows = response.candidates.map { Self.row(for: $0, query: query) }
        let count = rows.count
        headerCaption =
            CaptureTaskTagMenuLayout.scrolls(rowCount: count)
            ? "\(count) tags" : nil
        if let selectedIndex, response.candidates.indices.contains(selectedIndex) {
            let selected = response.candidates[selectedIndex]
            footer =
                nonEmpty(selected.disabledReason) ?? nonEmpty(selected.description)
                ?? nonEmpty(selected.summary) ?? CaptureCompletionMenu.unselectedFooterHint
        } else {
            footer = CaptureCompletionMenu.unselectedFooterHint
        }
        listAccessibilityLabel = "Tag suggestions, \(count) result\(count == 1 ? "" : "s")"
    }

    /// `#name` for a row: Bob's canonical `tag`, else its `name` behind `#`.
    public static func displayTag(for candidate: CaptureCompletionCandidate) -> String {
        if let tag = nonEmpty(candidate.tag) {
            return tag
        }
        let name = displayName(for: candidate)
        return name.hasPrefix("#") ? name : "#" + name
    }

    /// The bare name: Bob's `name`, else its `tag` without the `#`.
    public static func displayName(for candidate: CaptureCompletionCandidate) -> String {
        if let name = nonEmpty(candidate.name) {
            return name
        }
        if let tag = nonEmpty(candidate.tag) {
            return tag.hasPrefix("#") ? String(tag.dropFirst()) : tag
        }
        return candidate.replacement
    }

    /// Where Bob's `accelerator` (the claimed letter or the shortest proving
    /// query) begins in the displayed `#name`: the name start, or else the
    /// first `_`/`-`/`/` segment that starts with it, ignoring case. A lone
    /// letter that starts no segment falls back to its first occurrence.
    public static func displayKeyRange(
        for candidate: CaptureCompletionCandidate,
        key: String?
    ) -> Range<Int>? {
        let name = displayName(for: candidate)
        let range =
            taskTagSegmentRange(in: name, key: key)
            ?? (key?.count == 1 ? completionAcceleratorRange(in: name, accelerator: key) : nil)
        return range.map { shiftedPastHash($0, candidate: candidate) }
    }

    /// The typed query's emphasis in the displayed `#name`: a segment start
    /// when one matches (Bob's ranking), else its first occurrence.
    public static func displayMatchRange(
        for candidate: CaptureCompletionCandidate,
        query: String
    ) -> Range<Int>? {
        let name = displayName(for: candidate)
        let range =
            taskTagSegmentRange(in: name, key: query)
            ?? completionMatchRange(in: name, query: query)
        return range.map { shiftedPastHash($0, candidate: candidate) }
    }

    private static func shiftedPastHash(
        _ range: Range<Int>,
        candidate: CaptureCompletionCandidate
    ) -> Range<Int> {
        // `displayTag` always leads with one `#` before the name.
        let offset = displayTag(for: candidate).hasPrefix("#") ? 1 : 0
        return (range.lowerBound + offset)..<(range.upperBound + offset)
    }

    private static func row(for candidate: CaptureCompletionCandidate, query: String) -> Row {
        let tag = displayTag(for: candidate)
        let name = displayName(for: candidate)
        let disabled = CaptureCompletionMenu.isDisabled(candidate)
        let reason = nonEmpty(candidate.disabledReason)
        let summary = nonEmpty(candidate.summary)
        var spoken = ["Tag \(tag)"]
        if let slot = candidate.hue?.slotName {
            spoken.append(slot)
        }
        if candidate.origin == "config" {
            spoken.append("personal")
        }
        if let reason {
            spoken.append("unavailable: \(reason)")
        } else if let summary {
            spoken.append(summary)
        }
        if !disabled, let accelerator = nonEmpty(candidate.accelerator) {
            spoken.append("type \(accelerator) to expand")
        }
        return Row(
            tag: tag,
            name: name,
            secondaryText: reason ?? summary,
            description: nonEmpty(candidate.description),
            hue: candidate.hue,
            isPersonal: candidate.origin == "config",
            queryMatchRange: displayMatchRange(for: candidate, query: query),
            acceleratorRange: displayKeyRange(for: candidate, key: candidate.accelerator),
            isDisabled: disabled,
            accessibilityLabel: spoken.joined(separator: ", ")
        )
    }
}

/// Bounded, scrollable geometry for the TAGS menu: a pinned header, a row
/// viewport that grows to `visibleRows` compact rows and then scrolls, and a
/// pinned footer. Points, as `Double` so the policy stays portable.
public enum CaptureTaskTagMenuLayout {
    public static let rowHeight: Double = 38
    public static let rowSpacing: Double = 2
    public static let visibleRows = 6
    public static let headerHeight: Double = 22
    public static let footerHeight: Double = 28
    /// Card padding above the header and below the footer.
    public static let verticalPadding: Double = 12

    public static func visibleRowCount(rowCount: Int) -> Int {
        min(max(rowCount, 1), visibleRows)
    }

    public static func scrolls(rowCount: Int) -> Bool {
        rowCount > visibleRows
    }

    /// Height of the scrolling row region alone.
    public static func rowsViewportHeight(rowCount: Int) -> Double {
        let rows = visibleRowCount(rowCount: rowCount)
        return Double(rows) * rowHeight + Double(rows - 1) * rowSpacing
    }

    /// Whole-card height: padding, header, the bounded rows, and footer.
    public static func viewportHeight(rowCount: Int) -> Double {
        verticalPadding + headerHeight + rowsViewportHeight(rowCount: rowCount) + footerHeight
    }
}

/// Character range where `key` begins in a tag `name`, ignoring case: the
/// name start, or else the first segment after `_`, `-`, or `/` (nested
/// tags). Nil when neither holds.
public func taskTagSegmentRange(in name: String, key: String?) -> Range<Int>? {
    guard let key, !key.isEmpty else {
        return nil
    }
    let characters = Array(name)
    let length = key.count
    guard length <= characters.count else {
        return nil
    }
    for start in 0...(characters.count - length) {
        guard start == 0 || ["_", "-", "/"].contains(characters[start - 1]) else {
            continue
        }
        let window = String(characters[start..<(start + length)])
        if window.compare(key, options: .caseInsensitive) == .orderedSame {
            return start..<(start + length)
        }
    }
    return nil
}

private func nonEmpty(_ value: String?) -> String? {
    guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return nil
    }
    return value
}
