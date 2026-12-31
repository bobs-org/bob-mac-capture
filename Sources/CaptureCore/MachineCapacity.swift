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
    public let detail: String?

    public init(
        tone: Tone, glance: String, used: Double? = nil, limit: Double? = nil,
        queued: Int? = nil, headline: String, detail: String? = nil
    ) {
        self.tone = tone
        self.glance = glance
        self.used = used
        self.limit = limit
        self.queued = queued
        ink = MachineCapacityInk(tone: tone, used: used, limit: limit)
        self.headline = headline
        self.detail = detail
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
            headline: headline, detail: try? container.decode(String.self, forKey: .detail))
    }

    private enum CodingKeys: String, CodingKey {
        case tone
        case glance
        case used
        case limit
        case queued
        case headline
        case detail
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
        return MachineCapacityRow(
            name: name, hue: hue, face: expired ? staleFace : face,
            // The note explains the reading that just expired.
            note: expired ? nil : note, asOf: asOf)
    }

    private static func date(_ text: String?) -> Date? {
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

/// `bob agents capacity -f json`, schema 1. Unknown fields are ignored, and a
/// machine without a name is skipped rather than failing the others.
public struct MachineCapacityReport: Decodable, Equatable, Sendable, SchemaVersioned {
    public let schemaVersion: Int
    /// In the order of `agents.machines`.
    public let machines: [MachineCapacity]
    /// How many listed machines had no readable name. The menu cannot show them, but
    /// the fleet's total counts them as missing.
    public let skipped: Int

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        // A newer schema may have another shape; the client reports the version.
        guard schemaVersion == 1 else {
            machines = []
            skipped = 0
            return
        }
        guard try container.decode(Bool.self, forKey: .ok) else {
            throw DecodingError.dataCorruptedError(
                forKey: .ok, in: container, debugDescription: "Bob reported a failure")
        }
        let entries = try container.decode([Lossy].self, forKey: .machines)
        machines = entries.compactMap(\.machine)
        skipped = entries.count - machines.count
    }

    public func rows(at now: Date) -> [MachineCapacityRow] {
        machines.map { $0.row(at: now) }
    }

    /// When the next trusted reading expires, or nil when none is left.
    public func nextExpiry(after now: Date) -> Date? {
        machines.filter { $0.face.tone != .unknown && $0.isTrusted(at: now) }
            .compactMap(\.staleAt).min()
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

    public init(
        name: String, hue: PomodoroHomeHue? = nil, face: MachineCapacityFace,
        note: String? = nil, asOf: Date? = nil
    ) {
        self.name = name
        self.hue = hue
        self.face = face
        self.note = note
        self.asOf = asOf
    }

    /// Bob's detail. A reading that no longer counts also says how old it is, unless
    /// `now` is nil, for text that is not redrawn as time passes.
    public func detail(at now: Date?) -> String? {
        guard let now, face.tone == .unknown, let detail = face.detail, let asOf, asOf <= now else {
            return face.detail
        }
        return "\(detail) · \(MachineCapacityAge.text(from: asOf, to: now))"
    }

    /// `athena, 1 free, 6.25 of 8 in use, 2 queued`, plus the note.
    public func spoken(at now: Date? = nil) -> String {
        [name, face.headline, detail(at: now), note].compactMap { $0 }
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
