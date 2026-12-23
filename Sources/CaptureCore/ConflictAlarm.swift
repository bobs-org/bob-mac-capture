import Foundation

/// Everything the menu-bar badge, the status menu, and the idle band say while
/// sync needs Bryan. There is no alarm while sync is healthy and nothing is open.
public struct ConflictAlarm: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// Changes are waiting for an answer.
        case open
        /// Nothing syncs until a merge is finished by hand.
        case stopped
        /// Bob cannot tell whether anything is open.
        case unknown
    }

    /// The panel key that opens the Conflict Card, as drawn on the keycap.
    public static let reviewKeys = "⇧⌘C"
    /// The same list and answers in a terminal, for anyone without the plugin.
    public static let command = "bob conflicts"

    public let kind: Kind
    public let openCount: Int
    /// The last check failed, so this may be old. Drawn hollow.
    public let isStale: Bool
    /// One line for the band and the menu row.
    public let headline: String
    /// Hover help: the headline plus what does not fit on one line.
    public let detail: String
    /// One spoken phrase, also the tooltip's.
    public let summary: String
    public let runbook: URL?

    /// The badge's one or two characters. The tooltip has the exact count.
    public var badgeText: String {
        switch kind {
        case .stopped:
            return "!"
        case .unknown:
            return "?"
        case .open:
            return openCount > 9 ? "9+" : "\(openCount)"
        }
    }
}

extension ConflictStatus {
    /// Nil while sync is healthy, nothing is open, and Bob answers.
    public func alarm(timeZone: TimeZone = .current) -> ConflictAlarm? {
        let stale = isWorrying
        let open = report?.openCount ?? 0
        let halted = report?.halted == true
        guard halted || open > 0 || stale else {
            return nil
        }
        let setAside = "\(open) change\(open == 1 ? "" : "s") set aside by sync"
        var headline: String
        var summary: String
        var detail: [String] = []
        let kind: ConflictAlarm.Kind
        if halted {
            kind = .stopped
            headline =
                open > 0
                ? "Sync stopped · \(open) change\(open == 1 ? "" : "s") set aside"
                : "Sync stopped · finish the merge"
            summary = open > 0 ? "sync stopped, \(setAside)" : "sync stopped"
            detail.append(report?.haltReason ?? "Vault sync needs your help.")
        } else if open > 0 {
            kind = .open
            headline = open == 1 ? report?.items.first?.headline ?? setAside : setAside
            summary = setAside
            detail += report?.items.map(\.headline) ?? []
        } else {
            kind = .unknown
            headline = "Sync conflicts not checked"
            summary = "sync conflicts not checked"
        }
        if stale {
            detail.append(failure?.message ?? "Bob did not answer.")
            if let checkedAt {
                let clock = ConflictAlarm.clock(checkedAt, timeZone: timeZone)
                headline += " · last checked \(clock)"
                summary += ", last checked \(clock)"
            }
        }
        return ConflictAlarm(
            kind: kind,
            openCount: open,
            isStale: stale,
            headline: headline,
            detail: ConflictAlarm.lines(headline: headline, detail: detail),
            summary: summary,
            runbook: halted ? report?.runbook : nil
        )
    }
}

extension ConflictItem {
    /// `Lost in sync: Order seed trays · garden`.
    var headline: String {
        let lead = change == "missing" ? "Lost in sync" : "Set aside by sync"
        let place = path.isEmpty || title == path ? "" : " · \(noteName)"
        return "\(lead): \(title)\(place)"
    }
}

extension ConflictAlarm {
    /// Hover help stays short however much is open.
    private static let maxDetailLines = 6

    static func lines(headline: String, detail: [String]) -> String {
        var lines = [headline] + detail.filter { $0 != headline }
        if lines.count > maxDetailLines {
            let hidden = lines.count - maxDetailLines + 1
            lines = Array(lines.prefix(maxDetailLines - 1)) + ["and \(hidden) more"]
        }
        return lines.joined(separator: "\n")
    }

    static func clock(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}

/// The alarm's reds. The fill carries white text on light and dark menu bars;
/// the inks are for text on the band's pale tint while a check is failing.
public enum ConflictTone {
    public static let fillHex = "#c9182b"
    public static let lightInkHex = "#b01226"
    public static let darkInkHex = "#ff7a80"
}
