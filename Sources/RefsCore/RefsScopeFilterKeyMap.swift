import Foundation

/// One key the ⌘P scope filter card claims from its filter field.
public enum RefsScopeFilterKeyCommand: Equatable, Sendable {
    case submit
    case move(Int)
    case cancel
    /// A recognized card key that must not reach the filter field or the
    /// panel: Tab never opens a PDF, and a repeated ⌘P never stacks a
    /// second card.
    case ignore
}

/// Key handling for the scope filter card. A focused filter types a
/// literal q; q outside the field cancels like Escape. IME composition
/// owns every key except Tab until it settles. A nil result leaves the
/// key to the filter field's native text editing.
public enum RefsScopeFilterKeyMap {
    public static func command(
        keyCode: UInt16,
        modifiers: RefsCopyKeyModifiers,
        hasMarkedText: Bool = false,
        filterIsFocused: Bool = false
    ) -> RefsScopeFilterKeyCommand? {
        let flags = modifiers.subtracting([.capsLock, .numericPad, .function, .help])
        if keyCode == 48, flags.isEmpty || flags == .shift { return .ignore }
        if hasMarkedText { return nil }
        if keyCode == 35, flags == .command { return .ignore }
        if keyCode == 36 || keyCode == 76, flags.isEmpty { return .submit }
        if keyCode == 53, flags.isEmpty { return .cancel }
        if keyCode == 33, flags == .control { return .cancel }
        if keyCode == 12, flags.isEmpty { return filterIsFocused ? nil : .cancel }
        if keyCode == 125, flags.isEmpty { return .move(1) }
        if keyCode == 126, flags.isEmpty { return .move(-1) }
        if flags == .control {
            if keyCode == 45 || keyCode == 38 { return .move(1) }
            if keyCode == 35 || keyCode == 40 { return .move(-1) }
        }
        return nil
    }
}

/// Copy for the scope filter card, the search-bar token, and the
/// panel's scope announcements. Pure so tests pin the wording.
public enum RefsScopeFilterPresentation {
    public static let cardTitle = "Filter by project or area"
    public static let filterPlaceholder = "Filter projects and areas"
    public static let olderBobBanner = "Scope filter needs a newer bob"
    public static let clearedAnnouncement = "Scope filter cleared"
    public static let cardHints = "↵ Apply  ↑↓ Move  esc Cancel"
    public static let openAnnouncement = "Filter by project or area. Choose a scope."

    /// "Filtered to sase, 259 references" after a scope applies.
    public static func appliedAnnouncement(route: String, count: Int) -> String {
        "Filtered to \(route), \(count) \(count == 1 ? "reference" : "references")"
    }

    /// The card's brief note when a committed route has no references in
    /// the latest snapshot. The card stays open.
    public static func vanishedNote(route: String) -> String {
        "\(route) has no references now — choose another scope"
    }

    /// The open-count and total caption on one picker row.
    public static func countCaption(_ row: RefsScopeFilterPickerRow) -> String {
        let total = "\(row.totalCount) \(row.totalCount == 1 ? "reference" : "references")"
        guard row.openCount > 0 else { return total }
        return "\(row.openCount) open · \(total)"
    }

    /// The nearest-first ancestor crumb, rendered outermost first.
    public static func crumb(_ row: RefsScopeFilterPickerRow) -> String? {
        guard !row.crumb.isEmpty else { return nil }
        return row.crumb.reversed().joined(separator: " › ")
    }

    /// The kind badge text: project, area, or collection.
    public static func badge(_ row: RefsScopeFilterPickerRow) -> String? {
        guard !row.isAll else { return nil }
        return row.kindBadge ?? "collection"
    }

    /// VoiceOver label for one picker row.
    public static func rowLabel(
        _ row: RefsScopeFilterPickerRow,
        isActive: Bool,
        isSelected: Bool
    ) -> String {
        var parts = [row.isAll ? "All references" : row.title]
        if let badge = badge(row) { parts.append(badge) }
        if row.closed { parts.append("closed") }
        if let crumb = crumb(row) { parts.append("in \(crumb)") }
        parts.append(countCaption(row))
        if isActive { parts.append("current scope") }
        if isSelected { parts.append("selected") }
        return parts.joined(separator: ", ")
    }

    /// The panel's warning when a refresh or a parent change moves the
    /// selected reference outside the active scope. The scope stays.
    public static func movedOutBanner(
        title: String,
        scope: String,
        destination: String? = nil
    ) -> String {
        if let destination, !destination.isEmpty {
            return "“\(title)” now lives under \(destination), outside \(scope). "
                + "The scope stays — ⌘P changes it."
        }
        return "“\(title)” is no longer in \(scope). The scope stays — ⌘P changes it."
    }

    /// The panel's warning when an open targets a reference the active
    /// scope no longer admits.
    public static func ineligibleOpenBanner(title: String, scope: String) -> String {
        "“\(title)” is no longer in \(scope) — ⌘P changes the scope."
    }

    /// The empty-state line under an active scope.
    public static func emptyState(
        route: String,
        kindLabel: String?,
        query: String
    ) -> String {
        let noun = kindLabel ?? "references"
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return "No \(noun) in \(route) — ⌘P or ⌫ clears"
        }
        return "No \(noun) in \(route) match “\(trimmed)” — ⌘P clears"
    }
}
