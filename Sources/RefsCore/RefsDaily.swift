import Foundation

/// Where today's daily note links a reference, in panel order: an open
/// Pomodoro, a live Snoozed row, or a closed Pomodoro.
public enum RefsDailyPlace: String, Codable, CaseIterable, Hashable, Sendable {
    case open
    case snoozed
    case closed
}

/// How a linked task leads to its PDF: it is the PDF's own reading task
/// (or a chapter of that book), or one relation or dependency away.
public enum RefsDailyVia: String, Codable, Hashable, Sendable {
    case readingTask = "reading_task"
    case relation
}

/// The task a Daily link names.
public struct RefsDailyTask: Codable, Equatable, Sendable {
    public var path: String
    public let blockID: String?
    /// Bob's plain title, already stripped of fields and markup.
    public let title: String

    public init(path: String, blockID: String? = nil, title: String = "") {
        self.path = path
        self.blockID = blockID
        self.title = title
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case blockID = "block_id"
        case title
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        blockID = try container.decodeIfPresent(String.self, forKey: .blockID)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
    }
}

/// One `daily_refs[]` row: the reference note and the winning link that
/// put it in today's daily note. Bob decides membership and order.
public struct RefsDailyRef: Codable, Equatable, Sendable {
    /// The reference note's vault-relative path, which is `RefItem.id`.
    public var ref: String
    public let via: RefsDailyVia
    public let place: RefsDailyPlace
    /// The Pomodoro name, or nil when the session is unnamed.
    public let pomodoro: String?
    /// `HHMM-HHMM` in Bob's wall time, or nil when the session is untimed.
    public let timeRange: String?
    /// `HHMM` in Bob's wall time, for snoozed rows only.
    public let wakeAt: String?
    public let ledgerLine: Int?
    public var task: RefsDailyTask

    public init(
        ref: String,
        via: RefsDailyVia = .readingTask,
        place: RefsDailyPlace,
        pomodoro: String? = nil,
        timeRange: String? = nil,
        wakeAt: String? = nil,
        ledgerLine: Int? = nil,
        task: RefsDailyTask
    ) {
        self.ref = ref
        self.via = via
        self.place = place
        self.pomodoro = pomodoro
        self.timeRange = timeRange
        self.wakeAt = wakeAt
        self.ledgerLine = ledgerLine
        self.task = task
    }

    private enum CodingKeys: String, CodingKey {
        case ref
        case via
        case place
        case pomodoro
        case timeRange = "time_range"
        case wakeAt = "wake_at"
        case ledgerLine = "ledger_line"
        case task
    }
}

/// One day's Daily rows, cached beside Today. `day` and `dayTimeZone` say
/// when they expire: at midnight in Bob's zone, even while travelling.
public struct RefsDaily: Codable, Equatable, Sendable {
    /// The daily note's `YYYY-MM-DD`.
    public let day: String
    /// Bob's configured IANA zone, or nil when Bob uses the local one.
    public let dayTimeZone: String?
    public private(set) var refs: [RefsDailyRef]

    public init(day: String, dayTimeZone: String? = nil, refs: [RefsDailyRef]) {
        self.day = day
        self.dayTimeZone = dayTimeZone
        self.refs = refs
    }

    /// Nil when the reply has no `daily_refs`, or no usable `date`.
    public init?(plan: RefsPlanResponse) {
        guard let refs = plan.dailyRefs, let day = plan.date, RefDay(parsing: day) != nil
        else {
            return nil
        }
        self.init(day: day, dayTimeZone: plan.dayTimeZone, refs: refs)
    }

    private enum CodingKeys: String, CodingKey {
        case day = "date"
        case dayTimeZone = "day_timezone"
        case refs = "daily_refs"
    }

    /// The first row for each reference. Bob already sends one row each.
    public var rowsByRef: [String: RefsDailyRef] {
        Dictionary(refs.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether the day has ended in Bob's zone. A date ahead of `now` still
    /// counts as current, so a slightly slow Mac clock keeps new rows.
    public func isExpired(at now: Date, localTimeZone: TimeZone) -> Bool {
        guard let day = RefDay(parsing: day) else {
            return true
        }
        let calendar = dayCalendar(localTimeZone: localTimeZone)
        return RefsDates.unixOrdinal(day) < RefsDates.ordinal(now, calendar: calendar)
    }

    /// The instant these rows expire.
    public func expiry(localTimeZone: TimeZone) -> Date? {
        guard let day = RefDay(parsing: day) else {
            return nil
        }
        let calendar = dayCalendar(localTimeZone: localTimeZone)
        let noon = calendar.date(
            from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        )
        return noon.flatMap { calendar.dateInterval(of: .day, for: $0)?.end }
    }

    private func dayCalendar(localTimeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = dayTimeZone.flatMap(TimeZone.init(identifier:)) ?? localTimeZone
        return calendar
    }

    /// Follows a rename to the path Bob reported.
    public mutating func rename(from: String, to: String) {
        for index in refs.indices {
            if refs[index].ref == from {
                refs[index].ref = to
            }
            if refs[index].task.path == from {
                refs[index].task.path = to
            }
        }
    }
}

/// What the latest live `bob plan` reply said about Daily.
public enum RefsDailySupport: Equatable, Sendable {
    /// No live reply yet. An older cache proves nothing either way.
    case unknown
    case supported
    /// A successful reply had no `daily_refs`.
    case unsupported
    /// The last read failed, or kept answering with yesterday's note.
    case failed
}

/// What the Daily view can show when it has no rows.
public enum RefsDailyLoadState: Equatable, Sendable {
    case ready
    case loading
    case failed

    public static func resolve(
        hasRowsForToday: Bool, isRefreshing: Bool, support: RefsDailySupport
    ) -> RefsDailyLoadState {
        if hasRowsForToday {
            return .ready
        }
        if isRefreshing || support == .unknown {
            return .loading
        }
        return .failed
    }
}

/// The pill a Daily row shows for its winning link.
public struct RefsDailyPill: Equatable, Sendable {
    public let place: RefsDailyPlace
    public let label: String
    public let accessibilityLabel: String
}

/// Every piece of copy the Daily view draws. Times are Bob's wall time.
public enum RefsDailyPresentation {
    public static let tokenTitle = "Daily"
    public static let tokenSymbol = "sun.max"
    public static let tokenAccessibilityLabel = "Daily filter. Activate to clear."
    public static let onAnnouncement = "Daily, today's PDFs"
    public static let offAnnouncement = "Library sections"
    public static let olderBobBanner = "Daily needs a newer bob"
    public static let failedMessage = "Couldn't read today's daily note · ⌘R to retry"
    /// Pomodoro names longer than this are cut in the pill, as in Today.
    static let pillNameLimit = 12

    // MARK: Pill

    public static func pill(_ row: RefsDailyRef) -> RefsDailyPill {
        let name = name(row)
        switch row.place {
        case .open:
            return RefsDailyPill(
                place: .open,
                label: name.map(shortened) ?? "NOW",
                accessibilityLabel: name.map { "Now in \($0) Pomodoro" }
                    ?? "Now in an unnamed Pomodoro"
            )
        case .snoozed:
            let wake = clock(row.wakeAt)
            return RefsDailyPill(
                place: .snoozed,
                label: wake ?? "LATER",
                accessibilityLabel: snoozedPhrase(wake)
            )
        case .closed:
            return RefsDailyPill(
                place: .closed,
                label: name.map(shortened) ?? "EARLIER",
                accessibilityLabel: name.map { "Earlier in \($0) Pomodoro" }
                    ?? "Earlier in an unnamed Pomodoro"
            )
        }
    }

    // MARK: Caption and explanation

    /// Replaces the date phrase on a row that came through another task.
    public static func captionPhrase(_ row: RefsDailyRef) -> String? {
        guard row.via == .relation, !row.task.title.isEmpty else {
            return nil
        }
        return "for “\(row.task.title)”"
    }

    /// Why the row is in Daily, in browse and search alike: “Linked in READ,
    /// 3:00–3:25 PM”, “For “Swarms in SASE Blocks” · BUILD, 3:35–3:50 PM”,
    /// or “Snoozed until 7:00 PM”. Missing times are left out.
    public static func explanation(_ row: RefsDailyRef) -> String {
        let place: String
        switch row.place {
        case .snoozed:
            place = snoozedPhrase(clock(row.wakeAt))
        case .open, .closed:
            place = [name(row) ?? "an unnamed Pomodoro", timeRange(row.timeRange)]
                .compactMap { $0 }
                .joined(separator: ", ")
        }
        switch row.via {
        case .relation where !row.task.title.isEmpty:
            let tail = row.place == .snoozed ? place.lowercasedFirst : place
            return "For “\(row.task.title)” · \(tail)"
        case .relation, .readingTask:
            return row.place == .snoozed ? place : "Linked in \(place)"
        }
    }

    // MARK: Empty states

    public struct EmptyState: Equatable, Sendable {
        public let title: String
        public let hint: String?

        public init(title: String, hint: String? = nil) {
            self.title = title
            self.hint = hint
        }

        public var accessibilityLabel: String {
            hint.map { "\(title). \($0)" } ?? title
        }
    }

    /// The message for an empty Daily list. `totalCount` counts today's
    /// PDFs inside the scopes, before the query; `hiddenByScope` is true
    /// when a wider scope would show some.
    public static func emptyState(
        state: RefsDailyLoadState,
        query: String,
        kindLabel: String?,
        route: String?,
        totalCount: Int,
        hiddenByScope: Bool
    ) -> EmptyState {
        if state == .failed {
            return EmptyState(title: failedMessage)
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if totalCount > 0, !trimmed.isEmpty {
            return EmptyState(
                title: "No daily PDFs match “\(trimmed)”",
                hint: "⌘D searches your library"
            )
        }
        let subject: String
        switch (hiddenByScope ? kindLabel : nil, hiddenByScope ? route : nil) {
        case (nil, nil):
            subject = "No PDFs"
        case (let kind?, nil):
            subject = "No \(kind)"
        case (nil, let route?):
            subject = "Nothing from \(route)"
        case (let kind?, let route?):
            subject = "No \(kind) from \(route)"
        }
        return EmptyState(
            title: "\(subject) in today's daily note",
            hint: "⌘D goes back to your library"
        )
    }

    // MARK: Times

    /// `1900` as `7:00 PM`, or nil when it is not a wall time.
    public static func clock(_ raw: String?) -> String? {
        raw.flatMap(wallTime).map { "\($0.clock) \($0.meridiem)" }
    }

    /// `1500-1525` as `3:00–3:25 PM`; both halves name AM or PM only when
    /// they differ. Nil when it is not a range of wall times.
    public static func timeRange(_ raw: String?) -> String? {
        guard let parts = raw?.split(separator: "-", omittingEmptySubsequences: false),
            parts.count == 2,
            let start = wallTime(String(parts[0])),
            let end = wallTime(String(parts[1]))
        else {
            return nil
        }
        let left =
            start.meridiem == end.meridiem ? start.clock : "\(start.clock) \(start.meridiem)"
        return "\(left)–\(end.clock) \(end.meridiem)"
    }

    private static func wallTime(_ raw: String) -> (clock: String, meridiem: String)? {
        guard raw.count == 4, raw.allSatisfy({ $0.isASCII && $0.isNumber }),
            let hour = Int(raw.prefix(2)), let minute = Int(raw.suffix(2)),
            hour < 24, minute < 60
        else {
            return nil
        }
        let twelve = hour % 12 == 0 ? 12 : hour % 12
        let padded = minute < 10 ? "0\(minute)" : "\(minute)"
        return ("\(twelve):\(padded)", hour < 12 ? "AM" : "PM")
    }

    private static func snoozedPhrase(_ wake: String?) -> String {
        wake.map { "Snoozed until \($0)" } ?? "Snoozed until later today"
    }

    private static func name(_ row: RefsDailyRef) -> String? {
        row.pomodoro.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func shortened(_ name: String) -> String {
        name.count > pillNameLimit ? String(name.prefix(pillNameLimit)) + "…" : name
    }
}

extension String {
    fileprivate var lowercasedFirst: String {
        prefix(1).lowercased() + dropFirst()
    }
}
