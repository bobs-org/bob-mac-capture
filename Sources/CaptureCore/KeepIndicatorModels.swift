import Foundation

/// Display tone for the Keep mark. Mirrors bob's `keep.indicator` reason
/// for shown marks: `fresh`, `stale`, or `signin`. Hidden reasons
/// (`clear`, `unknown`, `unverified`, `unconfigured`, plus any future
/// string) never reach the mark: the snapshot hides them.
public enum KeepIndicatorTone: String, Equatable, Hashable, Sendable {
    case fresh
    case stale
    case signin
}

/// One decoded `keep.indicator` block from `bob gkeep status -f json`.
/// The Mac renders this block verbatim and never re-derives visibility,
/// tone, count, or copy from `state` / `pull` / `checked_at`
/// (decisions:mac-capture-is-a-thin-client).
public struct KeepIndicator: Decodable, Equatable, Sendable {
    public let show: Bool
    public let tone: KeepIndicatorTone?
    public let count: Int?
    public let reason: String
    public let label: String?
    public let lines: [String]

    public init(
        show: Bool,
        tone: KeepIndicatorTone? = nil,
        count: Int? = nil,
        reason: String,
        label: String? = nil,
        lines: [String] = []
    ) {
        self.show = show
        self.tone = tone
        self.count = count
        self.reason = reason
        self.label = label
        self.lines = lines
    }

    private enum CodingKeys: String, CodingKey {
        case show
        case tone
        case count
        case reason
        case label
        case lines
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedShow = try container.decodeIfPresent(Bool.self, forKey: .show) ?? false
        let decodedReason = try container.decodeIfPresent(String.self, forKey: .reason) ?? "unknown"
        let decodedToneRaw = try container.decodeIfPresent(String.self, forKey: .tone)
        let decodedCount = try container.decodeIfPresent(Int.self, forKey: .count)
        let decodedLabel = try container.decodeIfPresent(String.self, forKey: .label)
        let decodedLines = try container.decodeIfPresent([String].self, forKey: .lines) ?? []

        // Tolerance: an unknown tone string, a show without a valid tone,
        // or a negative count decodes as hidden. Unknown keys are ignored
        // by the synthesized sibling decodes, never thrown.
        guard decodedShow else {
            self = Self(
                show: false, tone: nil, count: nil, reason: decodedReason, label: nil,
                lines: [])
            return
        }
        guard let raw = decodedToneRaw, let tone = KeepIndicatorTone(rawValue: raw) else {
            self = Self(
                show: false, tone: nil, count: nil,
                reason: Self.hiddenReason(fallback: decodedReason),
                label: nil, lines: [])
            return
        }
        switch tone {
        case .signin:
            self = Self(
                show: true, tone: tone, count: nil,
                reason: decodedReason, label: decodedLabel, lines: decodedLines)
        case .fresh, .stale:
            guard let count = decodedCount, count >= 0 else {
                self = Self(
                    show: false, tone: nil, count: nil,
                    reason: Self.hiddenReason(fallback: decodedReason),
                    label: nil, lines: [])
                return
            }
            self = Self(
                show: true, tone: tone, count: count,
                reason: decodedReason, label: decodedLabel, lines: decodedLines)
        }
    }

    /// Hidden reason to use when tolerance hides a shown mark. Keeps a
    /// known hidden reason verbatim so Settings can name it; anything
    /// else (a shown reason or a future string) becomes `unknown`.
    private static func hiddenReason(fallback: String) -> String {
        switch fallback {
        case "clear", "unknown", "unverified", "unconfigured":
            return fallback
        default:
            return "unknown"
        }
    }
}

/// Whole `bob gkeep status -f json` report (schema 1) as the Keep lane
/// sees it. `localDay` is the `yyyy-MM-dd` of `checked_at` in the
/// decode-time local calendar; it is observation metadata for help
/// only, never a visibility predicate. `readDay` is the app-local
/// `yyyy-MM-dd` on which the report was successfully read; only a
/// report whose `readDay` equals the app's today paints. A missing or
/// unparseable `checked_at` leaves `localDay` nil but never hides a
/// validated same-day read. `reason` is the indicator reason, or
/// `unsupportedIndicator` when a configured report carries no
/// `keep.indicator` (an older bob), or `unconfigured` when an
/// unconfigured report carries none.
public struct KeepStatusSnapshot: Decodable, Equatable, Sendable {
    public let schemaVersion: Int
    public let ok: Bool
    public let configured: Bool
    public let indicator: KeepIndicator?
    public let checkedAt: Date?
    public let nextCheckAt: Date?
    public let localDay: String?
    public let readDay: String?
    public let reason: String

    public init(
        schemaVersion: Int = 1,
        ok: Bool = true,
        configured: Bool = false,
        indicator: KeepIndicator? = nil,
        checkedAt: Date? = nil,
        nextCheckAt: Date? = nil,
        localDay: String? = nil,
        readDay: String? = nil,
        reason: String = "unconfigured"
    ) {
        self.schemaVersion = schemaVersion
        self.ok = ok
        self.configured = configured
        self.indicator = indicator
        self.checkedAt = checkedAt
        self.nextCheckAt = nextCheckAt
        self.localDay = localDay
        self.readDay = readDay
        self.reason = reason
    }

    /// Copy stamped with the app-local read day. The store stamps every
    /// successful read (including byte-identical renewals) with today's
    /// day; decode leaves `readDay` nil so only validated reads paint.
    public func withReadDay(_ day: String) -> KeepStatusSnapshot {
        KeepStatusSnapshot(
            schemaVersion: schemaVersion,
            ok: ok,
            configured: configured,
            indicator: indicator,
            checkedAt: checkedAt,
            nextCheckAt: nextCheckAt,
            localDay: localDay,
            readDay: day,
            reason: reason
        )
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case ok
        case configured
        case keep
    }

    private enum KeepKeys: String, CodingKey {
        case checkedAt = "checked_at"
        case nextCheckAt = "next_check_at"
        case indicator
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        ok = try container.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        configured = try container.decodeIfPresent(Bool.self, forKey: .configured) ?? false
        if let keep = try? container.nestedContainer(keyedBy: KeepKeys.self, forKey: .keep) {
            let checkedRaw = try keep.decodeIfPresent(String.self, forKey: .checkedAt)
            let nextRaw = try keep.decodeIfPresent(String.self, forKey: .nextCheckAt)
            checkedAt = checkedRaw.flatMap(Self.parseUTC)
            nextCheckAt = nextRaw.flatMap(Self.parseUTC)
            indicator = try keep.decodeIfPresent(KeepIndicator.self, forKey: .indicator)
        } else {
            checkedAt = nil
            nextCheckAt = nil
            indicator = nil
        }
        localDay = checkedAt.map(Self.localDayString)
        readDay = nil
        if let indicator {
            reason = indicator.reason
        } else if configured {
            reason = "unsupportedIndicator"
        } else {
            reason = "unconfigured"
        }
    }

    static func parseUTC(_ stamp: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: stamp)
    }

    static func localDayString(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else {
            return ""
        }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}

extension KeepStatusSnapshot: SchemaVersioned {}

/// One `gkeep status` fetch outcome: byte-identical output is `.unchanged`
/// (no decode happened), anything else is `.changed` with the snapshot and
/// the raw stdout bytes it came from.
public enum KeepStatusFetch: Equatable, Sendable {
    case unchanged
    case changed(snapshot: KeepStatusSnapshot, bytes: Data)
}

/// The title-row Keep mark: bob's `keep.indicator` rendered as one gold
/// capsule with an optional count. Built only from a snapshot the app
/// validated today (`readDay == today`); anything else (nil, hidden,
/// unvalidated, older bob, or an error document) yields nil and the
/// title row shows no mark. Bob's `checked_at` never gates visibility:
/// a fresh or stale count observed yesterday still paints when read
/// today, and sign-in paints with old or absent observation.
public struct CaptureAgendaKeepMark: Hashable, Equatable, Sendable {
    public let tone: KeepIndicatorTone
    public let count: Int?
    public let label: String
    public let help: [String]

    public init(tone: KeepIndicatorTone, count: Int?, label: String, help: [String]) {
        self.tone = tone
        self.count = count
        self.label = label
        self.help = help
    }

    /// Build the mark from a snapshot validated today. `today` is the
    /// app's local `yyyy-MM-dd` (the same string the agenda uses) and
    /// must equal the snapshot's app-local `readDay`. `timeZone`
    /// formats the fresh `Checked HH:MM` help line; production passes
    /// the current zone and tests pass UTC for determinism.
    public static func make(
        keep: KeepStatusSnapshot?,
        today: String,
        timeZone: TimeZone = .current
    ) -> CaptureAgendaKeepMark? {
        guard let keep,
            keep.ok,
            let indicator = keep.indicator,
            indicator.show,
            let tone = indicator.tone,
            let label = indicator.label,
            !label.isEmpty,
            keep.readDay == today
        else {
            return nil
        }
        // Counts were validated at decode; signin carries nil.
        let count = indicator.count
        if tone == .fresh || tone == .stale, count == nil {
            return nil
        }
        var help = indicator.lines
        if tone == .fresh, let checkedAt = keep.checkedAt {
            help.append("Checked \(hhmm(checkedAt, timeZone: timeZone))")
        }
        if tone == .fresh || tone == .stale {
            help.append("Run bob gkeep pull to bring them in")
        }
        return CaptureAgendaKeepMark(tone: tone, count: count, label: label, help: help)
    }

    static func hhmm(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
