import Foundation

/// How one machine looks at one moment: every word, number, and tone in it is
/// Bob's. The app draws it and picks the color.
public struct MachineCapacityFace: Equatable, Sendable {
    public enum Tone: String, Sendable {
        /// At least one default agent fits now.
        case room
        /// No whole default agent fits.
        case noRoom = "none"
        /// SASE's own count is invalid, so nothing new starts.
        case blocked
        /// No trusted answer. Never drawn as room or as zero.
        case unknown
    }

    public let tone: Tone
    /// The one or two characters for a menu bar cell.
    public let glance: String
    /// The color of `glance`. The one thing here that is the app's and not Bob's.
    public let ink: MachineCapacityInk
    /// The numbers behind `detail`, for the fleet's total in the capture panel's
    /// title. Each is nil when Bob left it out or it cannot be read.
    public let used: Double?
    public let limit: Double?
    public let queued: Int?
    public let headline: String
    /// The whole percent that is free, `0...100`. Nil from an older bob, and for a
    /// machine that is blocked or has no trusted answer.
    public let freePercent: Int?
    public let detail: String?
    /// Why Bob's automatic pick skips this machine.
    public let autoNote: String?

    public init(
        tone: Tone, glance: String, used: Double? = nil, limit: Double? = nil,
        queued: Int? = nil, headline: String, freePercent: Int? = nil, detail: String? = nil,
        autoNote: String? = nil
    ) {
        self.tone = tone
        self.glance = glance
        self.used = used
        self.limit = limit
        self.queued = queued
        ink = MachineCapacityInk(tone: tone, used: used, limit: limit)
        self.headline = headline
        let hasShare = tone == .room || tone == .noRoom
        self.freePercent = freePercent.flatMap { hasShare && (0...100).contains($0) ? $0 : nil }
        self.detail = detail
        self.autoNote = autoNote.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Stands in for a face that is missing or that this app cannot read.
    static let noAnswer = MachineCapacityFace(tone: .unknown, glance: "–", headline: "no answer")
}

extension MachineCapacityFace: Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let tone = (try? container.decode(String.self, forKey: .tone)).flatMap(Tone.init)
        guard let tone, let glance = try? container.decode(String.self, forKey: .glance),
            let headline = try? container.decode(String.self, forKey: .headline)
        else {
            self = .noAnswer
            return
        }
        self.init(
            tone: tone, glance: glance,
            // Not Bob's `fill`, whose two decimals land on the wrong color for some loads.
            used: try? container.decode(Double.self, forKey: .used),
            limit: try? container.decode(Double.self, forKey: .limit),
            queued: try? container.decode(Int.self, forKey: .queued),
            headline: headline,
            freePercent: try? container.decode(Int.self, forKey: .freePercent),
            detail: try? container.decode(String.self, forKey: .detail),
            autoNote: try? container.decode(String.self, forKey: .autoNote))
    }

    private enum CodingKeys: String, CodingKey {
        case tone
        case glance
        case used
        case limit
        case queued
        case headline
        case freePercent = "free_percent"
        case detail
        case autoNote = "auto_note"
    }
}

/// One machine of `bob agents capacity -f json`, with the face it has now and the
/// one it takes at `staleAt`.
public struct MachineCapacity: Decodable, Equatable, Sendable {
    public let name: String
    public let hue: PomodoroHomeHue?
    public let face: MachineCapacityFace
    public let note: String?
    public let asOf: Date?
    public let staleAt: Date?
    public let staleFace: MachineCapacityFace

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        hue = try? container.decode(PomodoroHomeHue.self, forKey: .hue)
        face = try MachineCapacityFace(from: decoder)
        note = (try? container.decode(String.self, forKey: .note)).flatMap { $0.isEmpty ? nil : $0 }
        asOf = Self.date(try? container.decode(String.self, forKey: .asOf))
        staleAt = Self.date(try? container.decode(String.self, forKey: .staleAt))
        let stale = try? container.decode(MachineCapacityFace.self, forKey: .stale)
        // A stale form that claims room would defeat its only purpose.
        staleFace = stale.flatMap { $0.tone == .unknown ? $0 : nil } ?? .noAnswer
    }

    /// The same rule as Bob's: a reading counts from `asOf` until `staleAt`. One
    /// without both times has no known age, so it does not count.
    func isTrusted(at now: Date) -> Bool {
        guard let asOf, let staleAt else {
            return false
        }
        return asOf <= now && now < staleAt
    }

    public func row(at now: Date) -> MachineCapacityRow {
        let expired = face.tone != .unknown && !isTrusted(at: now)
        let face = expired ? staleFace : face
        return MachineCapacityRow(
            name: name, hue: hue, face: face,
            // The note explains the reading that just expired.
            note: expired ? nil : note, asOf: asOf,
            auto: face.autoNote.map(MachineCapacityAuto.skipped))
    }

    fileprivate static func date(_ text: String?) -> Date? {
        guard let text else {
            return nil
        }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case hue
        case note
        case asOf = "as_of"
        case staleAt = "stale_at"
        case stale
    }
}

/// What `%sase:auto` makes of one machine right now.
public enum MachineCapacityAuto: Equatable, Sendable {
    /// Bob would pick it. The note is there when the reason is not its free share.
    case picked(note: String?)
    /// Bob skips it even though its number looks usable, and says why.
    case skipped(String)
}

/// The machine Bob would pick, from `report.now` until Bob's own deadline.
struct MachineCapacityPick: Decodable, Equatable, Sendable {
    let machine: String
    let note: String?
    let staleAt: Date

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        machine = try container.decode(String.self, forKey: .machine)
        note = (try? container.decode(String.self, forKey: .note)).flatMap { $0.isEmpty ? nil : $0 }
        // A bob that sends no deadline gets no mark: nothing would ever remove it.
        guard let date = MachineCapacity.date(try container.decode(String.self, forKey: .staleAt))
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .staleAt, in: container, debugDescription: "Not a date")
        }
        staleAt = date
    }

    private enum CodingKeys: String, CodingKey {
        case machine
        case note
        case staleAt = "stale_at"
    }
}

/// `bob agents capacity -f json`, schema 1. Unknown fields are ignored, and a
/// machine without a name is skipped rather than failing the others.
public struct MachineCapacityReport: Decodable, Equatable, Sendable, SchemaVersioned {
    public let schemaVersion: Int
    /// In the order of `agents.machines`.
    public let machines: [MachineCapacity]
    /// How many listed machines had no readable name. The menu cannot show them, but
    /// the fleet's total counts them as missing.
    public let skipped: Int
    /// When Bob wrote this, by this computer's clock.
    let now: Date?
    /// Nil with pacing off, when every machine is kept out of it, and from an older bob.
    let auto: MachineCapacityPick?

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        // A newer schema may have another shape; the client reports the version.
        guard schemaVersion == 1 else {
            machines = []
            skipped = 0
            now = nil
            auto = nil
            return
        }
        guard try container.decode(Bool.self, forKey: .ok) else {
            throw DecodingError.dataCorruptedError(
                forKey: .ok, in: container, debugDescription: "Bob reported a failure")
        }
        let entries = try container.decode([Lossy].self, forKey: .machines)
        machines = entries.compactMap(\.machine)
        skipped = entries.count - machines.count
        now = MachineCapacity.date(try? container.decode(String.self, forKey: .now))
        auto = try? container.decode(MachineCapacityPick.self, forKey: .auto)
    }

    public func rows(at date: Date) -> [MachineCapacityRow] {
        let pick = pick(at: date)
        return machines.map { machine in
            let row = machine.row(at: date)
            guard let pick, pick.machine == row.name else {
                return row
            }
            return row.with(auto: .picked(note: pick.note))
        }
    }

    /// The pick while it counts. It has its own deadline, because a fallback does not
    /// rest on its machine's reading.
    private func pick(at date: Date) -> MachineCapacityPick? {
        guard let now, let auto, now <= date, date < auto.staleAt else {
            return nil
        }
        return auto
    }

    /// When the next trusted reading or the pick expires, or nil when none is left.
    public func nextExpiry(after now: Date) -> Date? {
        let readings = machines.filter { $0.face.tone != .unknown && $0.isTrusted(at: now) }
            .compactMap(\.staleAt)
        return (readings + [pick(at: now)?.staleAt].compactMap { $0 }).min()
    }

    private struct Lossy: Decodable {
        let machine: MachineCapacity?

        init(from decoder: Decoder) throws {
            machine = try? MachineCapacity(from: decoder)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case ok
        case schemaVersion = "schema_version"
        case machines
        case now
        case auto
    }
}

/// One machine as it is drawn right now.
public struct MachineCapacityRow: Equatable, Sendable {
    public let name: String
    public let hue: PomodoroHomeHue?
    public let face: MachineCapacityFace
    /// Why the number is what it is, or what to do about a missing one.
    public let note: String?
    public let asOf: Date?
    /// Nil when Bob says nothing about the automatic pick and this machine.
    public let auto: MachineCapacityAuto?

    public init(
        name: String, hue: PomodoroHomeHue? = nil, face: MachineCapacityFace,
        note: String? = nil, asOf: Date? = nil, auto: MachineCapacityAuto? = nil
    ) {
        self.name = name
        self.hue = hue
        self.face = face
        self.note = note
        self.asOf = asOf
        self.auto = auto
    }

    func with(auto: MachineCapacityAuto) -> MachineCapacityRow {
        MachineCapacityRow(name: name, hue: hue, face: face, note: note, asOf: asOf, auto: auto)
    }

    /// Bob's detail. A reading that no longer counts also says how old it is, unless
    /// `now` is nil, for text that is not redrawn as time passes.
    public func detail(at now: Date?) -> String? {
        guard let now, face.tone == .unknown, let detail = face.detail, let asOf, asOf <= now else {
            return face.detail
        }
        return "\(detail) · \(MachineCapacityAge.text(from: asOf, to: now))"
    }

    /// `apollo, 7 free, 35% free, 13 of 20 in use, auto`, with the row's own note before
    /// `auto` and the pick's note after it.
    public func spoken(at now: Date? = nil) -> String {
        let share = face.freePercent.map { "\($0)% free" }
        let pick: [String?]
        switch auto {
        case .picked(let note):
            pick = ["auto", note]
        case .skipped(let why):
            pick = [why]
        case nil:
            pick = []
        }
        return ([name, face.headline, share, detail(at: now), note] + pick).compactMap { $0 }
            .joined(separator: ", ").replacingOccurrences(of: " · ", with: ", ")
    }
}

public enum MachineCapacityAge {
    /// `Updated 20 seconds ago`, by the oldest reading that still counts, so it
    /// never claims more than is true of every number. Nil when none counts.
    public static func updatedLine(_ rows: [MachineCapacityRow], at now: Date) -> String? {
        rows.filter { $0.face.tone != .unknown }.compactMap(\.asOf).min().map {
            "Updated \(text(from: $0, to: now))"
        }
    }

    static func text(from date: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        let (count, unit): (Int, String)
        switch seconds {
        case ..<5:
            return "just now"
        case ..<60:
            (count, unit) = (seconds, "second")
        case ..<3600:
            (count, unit) = (seconds / 60, "minute")
        case ..<86400:
            (count, unit) = (seconds / 3600, "hour")
        default:
            (count, unit) = (seconds / 86400, "day")
        }
        return "\(count) \(unit)\(count == 1 ? "" : "s") ago"
    }
}

/// The last check, for one Settings line.
public enum MachineCapacityCheck: Equatable, Sendable {
    case never
    case answered(at: Date, machines: Int)
    /// This bob is older than `bob agents capacity`.
    case unsupported
    case failed(String)

    public init(_ error: Error) {
        switch error as? BobClientError {
        case .unsupportedCommand:
            self = .unsupported
        case .capacityFailed(_, let message):
            self = .failed(ConflictFailure.sentence(message) ?? "Bob reported an error.")
        default:
            self = .failed(ConflictFailure(error).message)
        }
    }

    public func line(timeZone: TimeZone = .current) -> String {
        switch self {
        case .never:
            return "Machine capacity hasn't been checked yet"
        case .answered(_, machines: 0):
            return "Bob's config lists no machines"
        case .answered(let date, let machines):
            let clock = ConflictAlarm.clock(date, timeZone: timeZone)
            return
                "Machine capacity checked \(clock) · \(machines) machine\(machines == 1 ? "" : "s")"
        case .unsupported:
            return "Upgrade bob to see machine capacity"
        case .failed(let message):
            return "Machine capacity not checked: \(message)"
        }
    }
}
