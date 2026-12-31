import Foundation

/// Catalog kind of a task mark (`docs/task-link-marks.md#capture-panel`).
/// Unknown kinds decode to `.other` so new Bob marks can render through
/// existing drawing fields without an app release.
public enum CaptureTaskMarkKind: Hashable, Equatable, Sendable, Codable {
    case eventTime
    case inProgress
    case agent
    case todo
    case unblocked
    case frees
    case offClock
    case other(String)

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Empty mark kind")
            )
        }
        switch raw {
        case "event_time":
            self = .eventTime
        case "in_progress":
            self = .inProgress
        case "agent":
            self = .agent
        case "todo":
            self = .todo
        case "unblocked":
            self = .unblocked
        case "frees":
            self = .frees
        case "off_clock":
            self = .offClock
        default:
            self = .other(raw)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .eventTime:
            try container.encode("event_time")
        case .inProgress:
            try container.encode("in_progress")
        case .agent:
            try container.encode("agent")
        case .todo:
            try container.encode("todo")
        case .unblocked:
            try container.encode("unblocked")
        case .frees:
            try container.encode("frees")
        case .offClock:
            try container.encode("off_clock")
        case .other(let raw):
            try container.encode(raw)
        }
    }
}

/// Which side of a link a mark belongs on. Title rows place all marks after
/// the title regardless of `place`.
public enum CaptureTaskMarkPlace: String, Hashable, Equatable, Sendable, Codable {
    case before
    case after
}

/// App-drawn glyph name. Unknown strings decode to `.other` so drawing falls
/// back from glyph to `symbol` to `text`.
public enum CaptureTaskMarkGlyph: Hashable, Equatable, Sendable, Codable {
    case robot
    case inProgress
    case other(String)

    public var isKnown: Bool {
        switch self {
        case .robot, .inProgress:
            return true
        case .other:
            return false
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "robot":
            self = .robot
        case "in_progress":
            self = .inProgress
        default:
            self = .other(raw)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .robot:
            try container.encode("robot")
        case .inProgress:
            try container.encode("in_progress")
        case .other(let raw):
            try container.encode(raw)
        }
    }
}

/// Corner pip on a robot glyph. Unknown strings decode to `.other` and are
/// ignored without dropping the glyph.
public enum CaptureTaskMarkBadge: Hashable, Equatable, Sendable, Codable {
    case ask
    case cross
    case check
    case ring
    case dot
    case dashed
    case other(String)

    public var isKnown: Bool {
        switch self {
        case .ask, .cross, .check, .ring, .dot, .dashed:
            return true
        case .other:
            return false
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "ask":
            self = .ask
        case "cross":
            self = .cross
        case "check":
            self = .check
        case "ring":
            self = .ring
        case "dot":
            self = .dot
        case "dashed":
            self = .dashed
        default:
            self = .other(raw)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .ask:
            try container.encode("ask")
        case .cross:
            try container.encode("cross")
        case .check:
            try container.encode("check")
        case .ring:
            try container.encode("ring")
        case .dot:
            try container.encode("dot")
        case .dashed:
            try container.encode("dashed")
        case .other(let raw):
            try container.encode(raw)
        }
    }
}

/// Semantic glyph or badge tint. Unknown strings decode to `.other` and draw
/// with quiet ink.
public enum CaptureTaskMarkTone: Hashable, Equatable, Sendable, Codable {
    case accent
    case good
    case warn
    case bad
    case other(String)

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "accent":
            self = .accent
        case "good":
            self = .good
        case "warn":
            self = .warn
        case "bad":
            self = .bad
        default:
            self = .other(raw)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .accent:
            try container.encode("accent")
        case .good:
            try container.encode("good")
        case .warn:
            try container.encode("warn")
        case .bad:
            try container.encode("bad")
        case .other(let raw):
            try container.encode(raw)
        }
    }
}

/// Container chrome for a mark. Unknown strings decode to `.other` and draw
/// plain.
public enum CaptureTaskMarkStyle: Hashable, Equatable, Sendable, Codable {
    case pill
    case dashed
    case todo
    case todoArmed
    case other(String)

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "pill":
            self = .pill
        case "dashed":
            self = .dashed
        case "todo":
            self = .todo
        case "todo_armed":
            self = .todoArmed
        default:
            self = .other(raw)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .pill:
            try container.encode("pill")
        case .dashed:
            try container.encode("dashed")
        case .todo:
            try container.encode("todo")
        case .todoArmed:
            try container.encode("todo_armed")
        case .other(let raw):
            try container.encode(raw)
        }
    }
}

/// Timed transition supplied by Bob: at the RFC 3339 instant `at`, replace
/// only the supplied `badge`, `tone`, and `label`; all other fields stay.
public struct CaptureTaskMarkThen: Hashable, Equatable, Sendable, Codable {
    public let at: String
    public let badge: CaptureTaskMarkBadge?
    public let tone: CaptureTaskMarkTone?
    public let label: String?

    public init(
        at: String,
        badge: CaptureTaskMarkBadge? = nil,
        tone: CaptureTaskMarkTone? = nil,
        label: String? = nil
    ) {
        self.at = at
        self.badge = badge
        self.tone = tone
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = (trimmed?.isEmpty == false) ? trimmed : nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawAt = try container.decode(String.self, forKey: .at)
        guard CaptureRFC3339Date.date(from: rawAt) != nil else {
            throw DecodingError.dataCorruptedError(
                forKey: .at,
                in: container,
                debugDescription: "Invalid RFC 3339 instant: \(rawAt)"
            )
        }
        at = rawAt
        badge = (try? container.decodeIfPresent(CaptureTaskMarkBadge.self, forKey: .badge)) ?? nil
        tone = (try? container.decodeIfPresent(CaptureTaskMarkTone.self, forKey: .tone)) ?? nil
        let rawLabel = (try? container.decodeIfPresent(String.self, forKey: .label)) ?? nil
        let trimmedLabel = rawLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        label = (trimmedLabel?.isEmpty == false) ? trimmedLabel : nil
        guard badge != nil || tone != nil || label != nil else {
            throw DecodingError.dataCorrupted(
                .init(
                    codingPath: decoder.codingPath,
                    debugDescription: "Timed transition replaces nothing"
                )
            )
        }
    }

    /// Parsed RFC 3339 instant. Nil when `at` was constructed directly with
    /// an invalid string.
    public var atDate: Date? {
        CaptureRFC3339Date.date(from: at)
    }

    private enum CodingKeys: String, CodingKey {
        case at
        case badge
        case tone
        case label
    }
}

/// One task mark decided by Bob (`docs/task-link-marks.md#capture-panel`).
/// Bob owns every rule behind the mark; Bob Mac Capture decodes and draws.
public struct CaptureTaskMark: Hashable, Equatable, Sendable, Codable {
    /// Catalog order of the TODO pill, used when placing a legacy `todo` pill
    /// alongside marks without a usable `todo` mark.
    public static let todoOrder = 50

    public let kind: CaptureTaskMarkKind
    public let place: CaptureTaskMarkPlace
    public let order: Int
    public let glyph: CaptureTaskMarkGlyph?
    public let badge: CaptureTaskMarkBadge?
    public let symbol: String?
    public let text: String?
    public let hue: PomodoroHomeHue?
    public let textWarning: Bool
    public let tone: CaptureTaskMarkTone?
    public let badgeTone: CaptureTaskMarkTone?
    public let style: CaptureTaskMarkStyle?
    public let label: String
    public let then: CaptureTaskMarkThen?

    public init(
        kind: CaptureTaskMarkKind,
        place: CaptureTaskMarkPlace = .after,
        order: Int,
        glyph: CaptureTaskMarkGlyph? = nil,
        badge: CaptureTaskMarkBadge? = nil,
        symbol: String? = nil,
        text: String? = nil,
        hue: PomodoroHomeHue? = nil,
        textWarning: Bool = false,
        tone: CaptureTaskMarkTone? = nil,
        badgeTone: CaptureTaskMarkTone? = nil,
        style: CaptureTaskMarkStyle? = nil,
        label: String,
        then: CaptureTaskMarkThen? = nil
    ) {
        self.kind = kind
        self.place = place
        self.order = order
        self.glyph = glyph
        self.badge = badge
        let trimmedSymbol = symbol?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.symbol = (trimmedSymbol?.isEmpty == false) ? trimmedSymbol : nil
        let trimmedText = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.text = (trimmedText?.isEmpty == false) ? trimmedText : nil
        self.hue = hue
        self.textWarning = textWarning
        self.tone = tone
        self.badgeTone = badgeTone
        self.style = style
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.then = then
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(CaptureTaskMarkKind.self, forKey: .kind)
        place = try container.decode(CaptureTaskMarkPlace.self, forKey: .place)
        order = try container.decode(Int.self, forKey: .order)
        let rawLabel = try container.decode(String.self, forKey: .label)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawLabel.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .label,
                in: container,
                debugDescription: "Mark label must not be empty"
            )
        }
        label = rawLabel
        glyph = (try? container.decodeIfPresent(CaptureTaskMarkGlyph.self, forKey: .glyph)) ?? nil
        badge = (try? container.decodeIfPresent(CaptureTaskMarkBadge.self, forKey: .badge)) ?? nil
        let rawSymbol = (try? container.decodeIfPresent(String.self, forKey: .symbol)) ?? nil
        let trimmedSymbol = rawSymbol?.trimmingCharacters(in: .whitespacesAndNewlines)
        symbol = (trimmedSymbol?.isEmpty == false) ? trimmedSymbol : nil
        let rawText = (try? container.decodeIfPresent(String.self, forKey: .text)) ?? nil
        let trimmedText = rawText?.trimmingCharacters(in: .whitespacesAndNewlines)
        text = (trimmedText?.isEmpty == false) ? trimmedText : nil
        hue = (try? container.decodeIfPresent(PomodoroHomeHue.self, forKey: .hue)) ?? nil
        textWarning = (try? container.decodeIfPresent(Bool.self, forKey: .textWarning)) ?? false
        tone = (try? container.decodeIfPresent(CaptureTaskMarkTone.self, forKey: .tone)) ?? nil
        badgeTone =
            (try? container.decodeIfPresent(CaptureTaskMarkTone.self, forKey: .badgeTone)) ?? nil
        style = (try? container.decodeIfPresent(CaptureTaskMarkStyle.self, forKey: .style)) ?? nil
        then = (try? container.decodeIfPresent(CaptureTaskMarkThen.self, forKey: .then)) ?? nil
    }

    /// True when the mark carries an app-drawn glyph this build recognizes.
    public var hasKnownGlyph: Bool {
        glyph?.isKnown == true
    }

    /// True when the mark has at least one usable visual representation
    /// (known glyph -> SF Symbol -> text). Undrawable marks are skipped.
    public var isDrawable: Bool {
        hasKnownGlyph || symbol != nil || text != nil
    }

    /// True when the mark draws both an icon (known glyph or SF Symbol) and
    /// trailing text, so tight rows may drop the text while keeping the icon.
    /// An armed task carries only `@machine` text, so this is false there.
    public var hasCollapsibleText: Bool {
        (hasKnownGlyph || symbol != nil) && text != nil
    }

    /// Text ready to draw: keeps `⚠` as monochrome text (`U+FE0E`) rather than
    /// a color emoji, matching `CaptureTodoPill`.
    public var displayText: String? {
        guard let text else {
            return nil
        }
        guard text.contains("\u{26A0}") else {
            return text
        }
        var out = ""
        out.reserveCapacity(text.count + 1)
        let scalars = Array(text.unicodeScalars)
        for index in scalars.indices {
            let scalar = scalars[index]
            out.unicodeScalars.append(scalar)
            if scalar == "\u{26A0}" {
                let next = index + 1 < scalars.count ? scalars[index + 1] : nil
                if next != "\u{FE0E}" && next != "\u{FE0F}" {
                    out.unicodeScalars.append("\u{FE0E}")
                }
            }
        }
        return out
    }

    /// Applies `then` when `now` has reached or passed `then.at`. Without a
    /// clock (`now == nil`), returns the initial mark unchanged.
    public func resolved(at now: Date?) -> CaptureTaskMark {
        guard let now, let then, let at = then.atDate, now >= at else {
            return self
        }
        return CaptureTaskMark(
            kind: kind,
            place: place,
            order: order,
            glyph: glyph,
            badge: then.badge ?? badge,
            symbol: symbol,
            text: text,
            hue: hue,
            textWarning: textWarning,
            tone: then.tone ?? tone,
            badgeTone: badgeTone,
            style: style,
            label: then.label ?? label,
            then: nil
        )
    }

    /// The timed transition instant when this mark is drawable and `then.at`
    /// still lies strictly in the future relative to `now`.
    public func nextTransition(after now: Date) -> Date? {
        guard isDrawable, let at = then?.atDate, at > now else {
            return nil
        }
        return at
    }

    /// Filters to drawable marks, resolves any due `then` transitions at
    /// `now`, and sorts stably by catalog `order`.
    public static func resolveForDisplay(
        _ marks: [CaptureTaskMark],
        at now: Date?
    ) -> [CaptureTaskMark] {
        guard !marks.isEmpty else {
            return []
        }
        if marks.count == 1 {
            let only = marks[0]
            return only.isDrawable
                ? [only.resolved(at: now)]
                : []
        }
        return marks
            .filter(\.isDrawable)
            .map { $0.resolved(at: now) }
            .enumerated()
            .sorted { left, right in
                if left.element.order != right.element.order {
                    return left.element.order < right.element.order
                }
                return left.offset < right.offset
            }
            .map(\.element)
    }

    /// Legacy `todo` pill fallback: kept only when `marks` contains no usable
    /// `.todo` mark, so a row never paints or speaks two TODO pills.
    public static func effectiveTodoPill(
        marks: [CaptureTaskMark],
        legacyTodo: CaptureTodoPill?
    ) -> CaptureTodoPill? {
        guard let legacyTodo else {
            return nil
        }
        let hasUsableTodo = marks.contains { $0.kind == .todo && $0.isDrawable }
        return hasUsableTodo ? nil : legacyTodo
    }

    /// Earliest future `then.at` instant among drawable marks.
    public static func nextTransition(in marks: [CaptureTaskMark], after now: Date) -> Date? {
        marks.compactMap { $0.nextTransition(after: now) }.min()
    }

    /// `base` followed by each drawable mark's `label` in order (inserting a
    /// legacy `todo` pill at order 50 when no usable `.todo` mark replaces it).
    public static func spoken(
        _ base: String,
        marks: [CaptureTaskMark],
        legacyTodo: CaptureTodoPill?
    ) -> String {
        let fallbackTodo = effectiveTodoPill(marks: marks, legacyTodo: legacyTodo)
        let drawable = marks.filter(\.isDrawable)
        if drawable.isEmpty {
            return CaptureTodoPill.spoken(base, fallbackTodo)
        }
        var parts = [base]
        var todoSpoken = false
        for mark in drawable {
            if let fallbackTodo, !todoSpoken, mark.order >= todoOrder {
                parts.append(fallbackTodo.accessibilityLabel)
                todoSpoken = true
            }
            parts.append(mark.label)
        }
        if let fallbackTodo, !todoSpoken {
            parts.append(fallbackTodo.accessibilityLabel)
        }
        return parts.joined(separator: ", ")
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case place
        case order
        case glyph
        case badge
        case symbol
        case text
        case hue
        case textWarning = "text_warning"
        case tone
        case badgeTone = "badge_tone"
        case style
        case label
        case then
    }
}

private struct LossyTaskMark: Decodable {
    let value: CaptureTaskMark?

    init(from decoder: Decoder) {
        value = try? CaptureTaskMark(from: decoder)
    }
}

extension KeyedDecodingContainer {
    /// Decodes `marks` element-by-element so an older Bob, a malformed `marks`
    /// field, or one malformed mark between good ones never drops the row or
    /// the surrounding good marks.
    func taskMarks(forKey key: Key) -> [CaptureTaskMark] {
        guard let decoded = try? decodeIfPresent([LossyTaskMark].self, forKey: key) else {
            return []
        }
        return decoded.compactMap(\.value)
    }

    /// Decodes a non-empty half-open UTF-8 byte pair `[start, end]`, returning
    /// nil when absent, malformed, negative, or empty/inverted.
    func byteRange(forKey key: Key) -> Range<Int>? {
        guard let pair = try? decodeIfPresent([Int].self, forKey: key),
            pair.count == 2,
            pair[0] >= 0,
            pair[0] < pair[1]
        else {
            return nil
        }
        return pair[0]..<pair[1]
    }
}
