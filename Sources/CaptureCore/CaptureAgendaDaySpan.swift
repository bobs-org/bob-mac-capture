import Foundation

/// Tolerant decoding for Bob's additive `day_span` block on
/// `capture-pomodoros --tasks` (schema 1, `version: 1`).
///
/// Bob owns every fact here; Swift only decodes, measures, and draws.
/// Every field decodes with `decodeIfPresent` and a safe default, so a
/// malformed optional ribbon block never fails the whole agenda:
/// the snapshot decoder treats a failed block as nil, and an
/// unsupported block version hides the feature.
public struct CaptureAgendaDaySpan: Decodable, Equatable, Sendable {
    /// One Gap Note Bob attached to a gap or the open tail. `start`
    /// and `end` are the slice of the gap the note owns; Bob
    /// partitions a gap among its notes.
    public struct GapNote: Decodable, Equatable, Sendable {
        public let at: String?
        public let text: String?
        public let line: Int?
        public let start: String?
        public let end: String?
        public let minutes: Int?

        public init(
            at: String? = nil,
            text: String? = nil,
            line: Int? = nil,
            start: String? = nil,
            end: String? = nil,
            minutes: Int? = nil
        ) {
            self.at = at
            self.text = text
            self.line = line
            self.start = start
            self.end = end
            self.minutes = minutes
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            at = try container.decodeIfPresent(String.self, forKey: .at)
            text = try container.decodeIfPresent(String.self, forKey: .text)
            line = try container.decodeIfPresent(Int.self, forKey: .line)
            start = try container.decodeIfPresent(String.self, forKey: .start)
            end = try container.decodeIfPresent(String.self, forKey: .end)
            minutes = try container.decodeIfPresent(Int.self, forKey: .minutes)
        }

        private enum CodingKeys: String, CodingKey {
            case at
            case text
            case line
            case start
            case end
            case minutes
        }
    }

    public struct GapNotes: Decodable, Equatable, Sendable {
        public struct Display: Decodable, Equatable, Sendable {
            public let summary: String

            public init(summary: String = "") {
                self.summary = summary
            }

            public init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
            }

            private enum CodingKeys: String, CodingKey {
                case summary
            }
        }

        public let noted: Int
        public let display: Display

        public init(noted: Int = 0, display: Display = Display()) {
            self.noted = max(0, noted)
            self.display = display
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            noted = max(0, try container.decodeIfPresent(Int.self, forKey: .noted) ?? 0)
            display = try container.decodeIfPresent(Display.self, forKey: .display) ?? Display()
        }

        private enum CodingKeys: String, CodingKey {
            case noted
            case display
        }
    }

    public struct Span: Decodable, Equatable, Sendable {
        public let start: String
        public let end: String
        public let minutes: Int

        public init(start: String = "", end: String = "", minutes: Int = 0) {
            self.start = start
            self.end = end
            self.minutes = minutes
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            start = try container.decodeIfPresent(String.self, forKey: .start) ?? ""
            end = try container.decodeIfPresent(String.self, forKey: .end) ?? ""
            minutes = try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
        }

        private enum CodingKeys: String, CodingKey {
            case start
            case end
            case minutes
        }
    }

    public struct Tracked: Decodable, Equatable, Sendable {
        public let minutes: Int
        public let worked: Int
        public let offClock: Int
        public let overlap: Int

        public init(minutes: Int = 0, worked: Int = 0, offClock: Int = 0, overlap: Int = 0) {
            self.minutes = minutes
            self.worked = worked
            self.offClock = offClock
            self.overlap = overlap
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            minutes = try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
            worked = try container.decodeIfPresent(Int.self, forKey: .worked) ?? 0
            offClock = try container.decodeIfPresent(Int.self, forKey: .offClock) ?? 0
            overlap = try container.decodeIfPresent(Int.self, forKey: .overlap) ?? 0
        }

        private enum CodingKeys: String, CodingKey {
            case minutes
            case worked
            case offClock = "off_clock"
            case overlap
        }
    }

    public struct Gaps: Decodable, Equatable, Sendable {
        public let minutes: Int
        public let count: Int
        public let numbered: Int

        public init(minutes: Int = 0, count: Int = 0, numbered: Int = 0) {
            self.minutes = minutes
            self.count = count
            self.numbered = numbered
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            minutes = try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
            count = try container.decodeIfPresent(Int.self, forKey: .count) ?? 0
            numbered = try container.decodeIfPresent(Int.self, forKey: .numbered) ?? 0
        }

        private enum CodingKeys: String, CodingKey {
            case minutes
            case count
            case numbered
        }
    }

    public enum LiveKind: Equatable, Sendable, Hashable {
        case running
        case openGap
        case other(String)

        init(raw: String) {
            switch raw {
            case "running":
                self = .running
            case "open_gap":
                self = .openGap
            default:
                self = .other(raw)
            }
        }
    }

    public struct Live: Decodable, Equatable, Sendable {
        public let kind: LiveKind
        public let since: String
        public let minutes: Int
        public let line: Int?
        public let fill: String?
        public let notes: [GapNote]

        public init(
            kind: LiveKind = .other(""),
            since: String = "",
            minutes: Int = 0,
            line: Int? = nil,
            fill: String? = nil,
            notes: [GapNote] = []
        ) {
            self.kind = kind
            self.since = since
            self.minutes = minutes
            self.line = line
            self.fill = fill
            self.notes = notes
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let raw = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
            kind = LiveKind(raw: raw)
            since = try container.decodeIfPresent(String.self, forKey: .since) ?? ""
            minutes = max(0, try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0)
            line = try container.decodeIfPresent(Int.self, forKey: .line)
            fill = try container.decodeIfPresent(String.self, forKey: .fill)
            notes = try container.decodeIfPresent([GapNote].self, forKey: .notes) ?? []
        }

        private enum CodingKeys: String, CodingKey {
            case kind
            case since
            case minutes
            case line
            case fill
            case notes
        }
    }

    public enum Segment: Decodable, Equatable, Sendable {
        case session(SessionSegment)
        case gap(GapSegment)
        case other

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
            switch kind {
            case "session":
                if let session = try? SessionSegment(from: decoder) {
                    self = .session(session)
                } else {
                    self = .other
                }
            case "gap":
                if let gap = try? GapSegment(from: decoder) {
                    self = .gap(gap)
                } else {
                    self = .other
                }
            default:
                self = .other
            }
        }

        private enum CodingKeys: String, CodingKey {
            case kind
        }
    }

    public struct SessionSegment: Decodable, Equatable, Sendable {
        public let start: String
        public let end: String
        public let minutes: Int
        public let clock: String
        public let name: String?
        public let line: Int
        public let hue: PomodoroHomeHue?
        public let running: Bool

        public init(
            start: String = "",
            end: String = "",
            minutes: Int = 0,
            clock: String = "",
            name: String? = nil,
            line: Int = 0,
            hue: PomodoroHomeHue? = nil,
            running: Bool = false
        ) {
            self.start = start
            self.end = end
            self.minutes = minutes
            self.clock = clock
            self.name = name
            self.line = line
            self.hue = hue
            self.running = running
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            start = try container.decodeIfPresent(String.self, forKey: .start) ?? ""
            end = try container.decodeIfPresent(String.self, forKey: .end) ?? ""
            minutes = max(0, try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0)
            clock = try container.decodeIfPresent(String.self, forKey: .clock) ?? ""
            name = try container.decodeIfPresent(String.self, forKey: .name)
            line = try container.decodeIfPresent(Int.self, forKey: .line) ?? 0
            hue = try container.decodeIfPresent(PomodoroHomeHue.self, forKey: .hue)
            running = try container.decodeIfPresent(Bool.self, forKey: .running) ?? false
        }

        public var isOffClock: Bool {
            clock == "off_clock"
        }

        private enum CodingKeys: String, CodingKey {
            case start
            case end
            case minutes
            case clock
            case name
            case line
            case hue
            case running
        }
    }

    public struct GapSegment: Decodable, Equatable, Sendable {
        public let start: String
        public let end: String
        public let minutes: Int
        public let rank: Int?
        public let segment: String?
        public let labelled: Bool
        public let fill: String?
        public let notes: [GapNote]

        public init(
            start: String = "",
            end: String = "",
            minutes: Int = 0,
            rank: Int? = nil,
            segment: String? = nil,
            labelled: Bool = false,
            fill: String? = nil,
            notes: [GapNote] = []
        ) {
            self.start = start
            self.end = end
            self.minutes = minutes
            self.rank = rank
            self.segment = segment
            self.labelled = labelled
            self.fill = fill
            self.notes = notes
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            start = try container.decodeIfPresent(String.self, forKey: .start) ?? ""
            end = try container.decodeIfPresent(String.self, forKey: .end) ?? ""
            minutes = max(0, try container.decodeIfPresent(Int.self, forKey: .minutes) ?? 0)
            rank = try container.decodeIfPresent(Int.self, forKey: .rank)
            segment = try container.decodeIfPresent(String.self, forKey: .segment)
            labelled = try container.decodeIfPresent(Bool.self, forKey: .labelled) ?? false
            fill = try container.decodeIfPresent(String.self, forKey: .fill)
            notes = try container.decodeIfPresent([GapNote].self, forKey: .notes) ?? []
        }

        private enum CodingKeys: String, CodingKey {
            case start
            case end
            case minutes
            case rank
            case segment
            case labelled
            case fill
            case notes
        }
    }

    public struct Display: Decodable, Equatable, Sendable {
        public let span: String
        public let tracked: String
        public let gaps: String
        public let open: String
        public let coverage: String
        public let summary: String
        public let openHint: String?

        public init(
            span: String = "–",
            tracked: String = "–",
            gaps: String = "–",
            open: String = "–",
            coverage: String = "–",
            summary: String = "",
            openHint: String? = nil
        ) {
            self.span = span
            self.tracked = tracked
            self.gaps = gaps
            self.open = open
            self.coverage = coverage
            self.summary = summary
            self.openHint = openHint
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            span = try container.decodeIfPresent(String.self, forKey: .span) ?? "–"
            tracked = try container.decodeIfPresent(String.self, forKey: .tracked) ?? "–"
            gaps = try container.decodeIfPresent(String.self, forKey: .gaps) ?? "–"
            open = try container.decodeIfPresent(String.self, forKey: .open) ?? "–"
            coverage = try container.decodeIfPresent(String.self, forKey: .coverage) ?? "–"
            summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
            openHint = try container.decodeIfPresent(String.self, forKey: .openHint)
        }

        private enum CodingKeys: String, CodingKey {
            case span
            case tracked
            case gaps
            case open
            case coverage
            case summary
            case openHint = "open_hint"
        }
    }

    public struct Warning: Decodable, Equatable, Sendable {
        public let code: String
        public let line: Int?
        public let message: String

        public init(code: String = "", line: Int? = nil, message: String = "") {
            self.code = code
            self.line = line
            self.message = message
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            code = try container.decodeIfPresent(String.self, forKey: .code) ?? ""
            line = try container.decodeIfPresent(Int.self, forKey: .line)
            message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
        }

        private enum CodingKeys: String, CodingKey {
            case code
            case line
            case message
        }
    }

    public let version: Int
    public let date: String
    public let asOf: String?
    public let state: DaySpanState
    public let quality: DaySpanQuality
    public let span: Span?
    public let tracked: Tracked
    public let gaps: Gaps
    public let gapNotes: GapNotes?
    public let coverageBp: Int?
    public let segments: [Segment]
    public let live: Live?
    public let display: Display
    public let warnings: [Warning]

    public init(
        version: Int = 0,
        date: String = "",
        asOf: String? = nil,
        state: DaySpanState = .other(""),
        quality: DaySpanQuality = .other(""),
        span: Span? = nil,
        tracked: Tracked = Tracked(),
        gaps: Gaps = Gaps(),
        gapNotes: GapNotes? = nil,
        coverageBp: Int? = nil,
        segments: [Segment] = [],
        live: Live? = nil,
        display: Display = Display(),
        warnings: [Warning] = []
    ) {
        self.version = version
        self.date = date
        self.asOf = asOf
        self.state = state
        self.quality = quality
        self.span = span
        self.tracked = tracked
        self.gaps = gaps
        self.gapNotes = gapNotes
        self.coverageBp = coverageBp
        self.segments = segments
        self.live = live
        self.display = display
        self.warnings = warnings
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 0
        date = try container.decodeIfPresent(String.self, forKey: .date) ?? ""
        asOf = try container.decodeIfPresent(String.self, forKey: .asOf)
        let rawState = try container.decodeIfPresent(String.self, forKey: .state) ?? ""
        state = DaySpanState(raw: rawState)
        let rawQuality = try container.decodeIfPresent(String.self, forKey: .quality) ?? ""
        quality = DaySpanQuality(raw: rawQuality)
        span = try container.decodeIfPresent(Span.self, forKey: .span)
        tracked = try container.decodeIfPresent(Tracked.self, forKey: .tracked) ?? Tracked()
        gaps = try container.decodeIfPresent(Gaps.self, forKey: .gaps) ?? Gaps()
        gapNotes = try container.decodeIfPresent(GapNotes.self, forKey: .gapNotes)
        coverageBp = try container.decodeIfPresent(Int.self, forKey: .coverageBp)
        segments = try container.decodeIfPresent([Segment].self, forKey: .segments) ?? []
        live = try container.decodeIfPresent(Live.self, forKey: .live)
        display = try container.decodeIfPresent(Display.self, forKey: .display) ?? Display()
        warnings = try container.decodeIfPresent([Warning].self, forKey: .warnings) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case date
        case asOf = "as_of"
        case state
        case quality
        case span
        case tracked
        case gaps
        case gapNotes = "gap_notes"
        case coverageBp = "coverage_bp"
        case segments
        case live
        case display
        case warnings
    }

    /// Only schema 1 carries the supported contract.
    public var isSupportedVersion: Bool {
        version == 1
    }

    /// Ribbon visibility: supported version, non-nil span, runnable
    /// state, same-day snapshot and block dates. Missing span,
    /// `not_started`, `none`, and unknown states hide the row. Unknown
    /// states decode to `.other` and preserve the rest of the agenda
    /// without inventing a live state.
    public func isRibbonEligible(snapshotDate: String?, today: String) -> Bool {
        guard isSupportedVersion else {
            return false
        }
        guard span != nil else {
            return false
        }
        switch state {
        case .running, .openGap, .closed:
            break
        case .notStarted, .none, .other:
            return false
        }
        guard !date.isEmpty, date == today else {
            return false
        }
        guard let snapshotDate, snapshotDate == today else {
            return false
        }
        return true
    }
}

public enum DaySpanState: Equatable, Sendable, Hashable {
    case running
    case openGap
    case closed
    case notStarted
    case none
    case other(String)

    init(raw: String) {
        switch raw {
        case "running":
            self = .running
        case "open_gap":
            self = .openGap
        case "closed":
            self = .closed
        case "not_started":
            self = .notStarted
        case "none":
            self = .none
        default:
            self = .other(raw)
        }
    }
}

public enum DaySpanQuality: Equatable, Sendable, Hashable {
    case ok
    case partial
    case other(String)

    init(raw: String) {
        switch raw {
        case "ok":
            self = .ok
        case "partial":
            self = .partial
        default:
            self = .other(raw)
        }
    }
}

/// Pure ribbon presentation: decoded segments, settled display
/// strings, warning/help text, a stable accessibility label, and live
/// presentation data. Bob owns every fact; this never computes unions,
/// ranks, totals, coverage, or states.
public struct CaptureAgendaDayRibbon: Equatable, Sendable {
    public let daySpan: CaptureAgendaDaySpan
    public let snapshotDate: String
    /// Bob's wall-clock `as_of` instant, offset-aware. Nil when missing
    /// or unparseable: the snapshot still paints but ticking disables.
    public let asOfDate: Date?
    /// Wall-clock minutes of `as_of` (`"HH:MM"` in Bob's wall time),
    /// the base the live edge advances from. Nil when unparseable.
    public let asOfWallMinutes: Int?

    public init(daySpan: CaptureAgendaDaySpan, snapshotDate: String) {
        self.daySpan = daySpan
        self.snapshotDate = snapshotDate
        if let raw = daySpan.asOf {
            asOfDate = Self.parseAsOf(raw)
            asOfWallMinutes = Self.wallMinutes(fromRFC3339: raw)
        } else {
            asOfDate = nil
            asOfWallMinutes = nil
        }
    }

    /// Offset-aware parse of Bob's RFC 3339 `as_of`. Nil when invalid.
    public static func parseAsOf(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: raw) {
            return date
        }
        let fallback = ISO8601DateFormatter()
        fallback.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fallback.date(from: raw)
    }

    /// Wall-clock `"HH:MM"` minutes from an RFC 3339 instant,
    /// preserving Bob's wall time regardless of app timezone.
    public static func wallMinutes(fromRFC3339 raw: String) -> Int? {
        guard let tIndex = raw.firstIndex(of: "T") else {
            return nil
        }
        let afterT = raw[raw.index(after: tIndex)...]
        guard afterT.count >= 5 else {
            return nil
        }
        let clock = String(afterT.prefix(5))
        return Self.minutes(clock)
    }

    /// Minutes since midnight for a `"HH:MM"` string, accepting
    /// `"24:00"`. Nil for anything else.
    public static func minutes(_ raw: String?) -> Int? {
        guard let raw else {
            return nil
        }
        let parts = raw.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else {
            return nil
        }
        guard minute >= 0, minute < 60 else {
            return nil
        }
        if hour == 24 {
            return minute == 0 ? 1440 : nil
        }
        guard hour >= 0, hour < 24 else {
            return nil
        }
        return hour * 60 + minute
    }

    /// Minute slices that carry a Gap Note ring, one per distinct
    /// slice, clamped to `gapStart..<gapEnd`. Bob owns the partition;
    /// a note without a readable slice falls back to the whole gap,
    /// and notes pinned to the same minute share one slice. With
    /// `extendTail`, the latest slice follows the growing open tail.
    public static func noteSlices(
        _ notes: [CaptureAgendaDaySpan.GapNote],
        gapStart: Int,
        gapEnd: Int,
        extendTail: Bool = false
    ) -> [Range<Int>] {
        guard gapEnd > gapStart else {
            return []
        }
        let tailEnd = extendTail ? notes.compactMap { minutes($0.end) }.max() : nil
        var slices: [Range<Int>] = []
        for note in notes {
            var start = minutes(note.start) ?? gapStart
            var end = minutes(note.end) ?? gapEnd
            if let tailEnd, end >= tailEnd {
                end = gapEnd
            }
            start = min(max(start, gapStart), gapEnd)
            end = min(max(end, gapStart), gapEnd)
            guard end > start else {
                continue
            }
            let slice = start..<end
            if !slices.contains(slice) {
                slices.append(slice)
            }
        }
        return slices
    }

    public var isPartial: Bool {
        daySpan.quality == .partial
    }

    /// Settled totals, always from Bob's `display`. Off-clock sessions
    /// count as tracked; they are not gaps. An open gap never joins the
    /// settled gap minutes or coverage.
    public var totalsText: String {
        let gapsText = "\(daySpan.display.gaps) gaps"
        let base: String
        if isPartial {
            base = "◆ · \(gapsText)"
        } else {
            base = "\(daySpan.display.coverage) · \(gapsText)"
        }
        var text = base
        if let noted = daySpan.gapNotes?.noted, noted > 0 {
            text += " · ◦ \(noted) noted"
        }
        if let live = daySpan.live, live.kind == .openGap {
            text += " · ┄ \(daySpan.display.open) open"
        }
        return text
    }

    /// Whether the live open number warms to orange (15+ minutes).
    public var isOpenTinted: Bool {
        guard let live = daySpan.live, live.kind == .openGap else {
            return false
        }
        let advanced = advancedLiveMinutes(now: Date())
        return advanced >= 15
    }

    /// Stable accessibility label: exactly Bob's `display.summary`.
    public var accessibilityLabel: String {
        daySpan.display.summary
    }

    /// Advancing live minutes for `accessibilityValue`; the summary
    /// itself never rewrites per tick.
    public func accessibilityValue(now: Date) -> String {
        let minutes = advancedLiveMinutes(now: now)
        if let live = daySpan.live {
            switch live.kind {
            case .running:
                return "Running \(minutes) minutes"
            case .openGap:
                return "Open gap \(minutes) minutes"
            case .other:
                return "\(minutes) minutes"
            }
        }
        return "\(minutes) minutes"
    }

    /// Non-color clock/gap descriptions for help text.
    public var helpText: String {
        var parts: [String] = []
        if let span = daySpan.span {
            parts.append("Day span \(span.start) to \(span.end).")
        }
        parts.append(totalsText + ".")
        if let hint = daySpan.display.openHint {
            parts.append(hint + ".")
        }
        if !daySpan.warnings.isEmpty {
            parts.append(daySpan.warnings.map(\.message).joined(separator: " "))
        }
        return parts.joined(separator: " ")
    }

    /// True while a present, same-day, valid live running/open-gap
    /// ribbon should tick each minute.
    public func needsTick(today: String, now: Date) -> Bool {
        guard daySpan.isRibbonEligible(snapshotDate: snapshotDate, today: today) else {
            return false
        }
        guard let live = daySpan.live else {
            return false
        }
        switch live.kind {
        case .running, .openGap:
            break
        case .other:
            return false
        }
        guard asOfDate != nil, asOfWallMinutes != nil else {
            return false
        }
        // A backward clock never retracts below the snapshot; rollover
        // past the day end hides yesterday's row via the date guard.
        return true
    }

    /// Nonnegative whole-minute difference between now and Bob's
    /// offset-aware `as_of`, applied to the live edge and live
    /// minutes. A backward clock never retracts below the snapshot.
    public func elapsedMinutes(now: Date) -> Int {
        guard let asOf = asOfDate else {
            return 0
        }
        let delta = now.timeIntervalSince(asOf)
        guard delta > 0 else {
            return 0
        }
        return Int(delta / 60)
    }

    /// Snapshot live minutes advanced to now, never below snapshot.
    public func advancedLiveMinutes(now: Date) -> Int {
        let base = daySpan.live?.minutes ?? 0
        return base + elapsedMinutes(now: now)
    }

    /// Live edge in wall minutes, clamped at the day end. Nil without
    /// a usable base.
    public func liveEdgeMinutes(now: Date) -> Int? {
        guard let base = asOfWallMinutes else {
            return nil
        }
        let edge = base + elapsedMinutes(now: now)
        return min(max(edge, 0), 1440)
    }

    /// Ribbon domain end: the live edge when live, else the settled
    /// span end. Clamped at the day end.
    public func domainEndMinutes(now: Date) -> Int? {
        guard let span = daySpan.span, let spanEnd = Self.minutes(span.end) else {
            return nil
        }
        if daySpan.live != nil, let edge = liveEdgeMinutes(now: now) {
            return min(max(max(spanEnd, edge), 0), 1440)
        }
        return min(max(spanEnd, 0), 1440)
    }
}
