import Foundation

/// How much of the whole fleet is in use, for the capture panel's title bar.
///
/// The app adds the numbers up because each machine's reading expires at its own
/// time, even while Bob is silent. A machine without a current, valid count is in
/// neither number, and the title bar then says that it is missing.
public struct MachineFleetLoad: Equatable, Sendable {
    /// `29/56`, or `–` when there is no usable total. It never stands for zero.
    public let fraction: String
    /// `52%`, or nil without a total.
    public let percentage: String?
    /// The part of the gauge to fill, from 0 to 1, or nil without a total. It agrees
    /// with the fraction: 0 only for a load shown as zero, 1 only for a full fleet.
    public let share: Double?
    public let ink: MachineCapacityInk
    /// The one note beside the badge: `without hypnos` for a partial total, or else
    /// `1 queued`.
    public let note: String?
    /// `note` without the machine's name, for a name too wide for the title bar.
    public let compactNote: String?
    public let spoken: String

    /// Nil when Bob lists no machines. `skipped` counts the entries that have no row
    /// because they could not be read.
    public init?(rows: [MachineCapacityRow], skipped: Int = 0) {
        guard !rows.isEmpty || skipped > 0 else {
            return nil
        }
        let counted = rows.compactMap(Reading.init)
        let used = counted.reduce(0) { $0 + $1.used }
        let limit = counted.reduce(0) { $0 + $1.limit }
        // A total of nothing has a zero limit, so it has no percentage either.
        guard let percent = Self.percent(used: used, limit: limit) else {
            fraction = "–"
            percentage = nil
            share = nil
            ink = .neutral
            note = nil
            compactNote = nil
            spoken = "fleet capacity unknown"
            return
        }
        let usedText = Self.number(used)
        let limitText = Self.number(limit)
        fraction = "\(usedText)/\(limitText)"
        percentage = "\(percent)%"
        ink = MachineCapacityInk(tone: .room, used: used, limit: limit)
        if ink == .exhausted {
            share = 1
        } else {
            share = MachineCapacityInk.rounded(used, places: 2) == 0 ? 0 : used / limit
        }

        let queue = Self.queued(counted).flatMap { $0 > 0 ? "\($0) queued" : nil }
        let absent = rows.filter { Reading($0) == nil }.map(\.name)
        let missing = Self.missing(names: absent, skipped: skipped)
        note = missing?.note ?? queue
        compactNote = missing?.compact ?? queue
        spoken = [
            "fleet capacity \(usedText) of \(limitText) in use", "\(percent) percent", queue,
            missing?.note,
        ].compactMap { $0 }.joined(separator: ", ")
    }

    /// One machine that counts.
    private struct Reading {
        let used: Double
        let limit: Double
        let queued: Int?

        init?(_ row: MachineCapacityRow) {
            let face = row.face
            guard face.tone == .room || face.tone == .noRoom,
                let used = face.used, used.isFinite, used >= 0,
                let limit = face.limit, limit.isFinite, limit > 0
            else {
                return nil
            }
            self.used = used
            self.limit = limit
            queued = face.queued.flatMap { $0 >= 0 ? $0 : nil }
        }
    }

    /// Whole percent. Only a load shown as zero is 0, and only one shown as full is
    /// 100, so the percentage never contradicts the fraction.
    private static func percent(used: Double, limit: Double) -> String? {
        let shownUsed = MachineCapacityInk.rounded(used, places: 2)
        let shownLimit = MachineCapacityInk.rounded(limit, places: 2)
        let percent = 100 * (used / limit)
        guard used.isFinite, limit.isFinite, percent.isFinite, shownLimit > 0 else {
            return nil
        }
        let whole: Double
        if shownUsed == 0 {
            whole = 0
        } else if shownUsed == shownLimit {
            whole = 100
        } else if shownUsed < shownLimit {
            whole = min(max(percent.rounded(), 1), 99)
        } else {
            whole = max(percent.rounded(), 100)
        }
        // Not Int, which traps on a huge value.
        return String(format: "%.0f", whole)
    }

    /// Two decimals without trailing zeros, like SASE's `29/56` and `10.5/15`.
    private static func number(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") {
            text.removeLast()
        }
        if text.hasSuffix(".") {
            text.removeLast()
        }
        return text
    }

    /// Nil when any counted machine's queue is unknown, since a sum would be too low.
    private static func queued(_ counted: [Reading]) -> Int? {
        var total = 0
        for reading in counted {
            guard let queued = reading.queued else {
                return nil
            }
            let (sum, overflow) = total.addingReportingOverflow(queued)
            guard !overflow else {
                return nil
            }
            total = sum
        }
        return total
    }

    private static func missing(
        names: [String], skipped: Int
    ) -> (note: String, compact: String)? {
        let count = names.count + skipped
        guard count > 0 else {
            return nil
        }
        let compact = "without \(count) machine\(count == 1 ? "" : "s")"
        guard count == 1, let name = names.first, (1...12).contains(name.count) else {
            return (compact, compact)
        }
        return ("without \(name)", compact)
    }
}
