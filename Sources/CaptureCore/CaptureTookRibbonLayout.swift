import Foundation

/// Ghost motion for the Took ribbon. Reduce Motion drops the 120 ms slide.
public enum CaptureTookRibbonMotion {
    public static let ghostDuration: TimeInterval = 0.12

    public static func animation(reduceMotion: Bool) -> Bool {
        !reduceMotion
    }
}

/// Width-only layout for muted neighbour beads and the selected Took ghost.
public struct CaptureTookRibbonLayout: Equatable, Sendable {
    public struct Bead: Equatable, Sendable {
        public let name: String
        public let start: String
        public let end: String
        public let clock: String
        public let x: Double
        public let width: Double
        public let isOffClock: Bool
        public let isMuted: Bool
    }

    public struct Ghost: Equatable, Sendable {
        public let start: String
        public let end: String
        public let displayStart: String
        public let displayEnd: String
        public let x: Double
        public let width: Double
        public let isOffClock: Bool
        public let minutes: Int
    }

    public struct GapBand: Equatable, Sendable {
        public let start: String
        public let end: String
        public let note: String?
        public let x: Double
        public let width: Double
    }

    public let beads: [Bead]
    public let gap: GapBand?
    public let ghost: Ghost?
    public let startLabel: String?
    public let endLabel: String?
    public let rangeStart: Int
    public let rangeEnd: Int
    public let accessibilityLabel: String

    public static let trackHeight: Double = 14
    public static let minimumWidth: Double = 2

    public static func plan(
        input: CaptureTookRibbonInput,
        width: Double
    ) -> CaptureTookRibbonLayout? {
        guard width.isFinite, width > 0 else { return nil }

        var points: [Int] = []
        if let before = input.before {
            if let start = CaptureTookHHMM.minutes(before.start) { points.append(start) }
            if let end = CaptureTookHHMM.minutes(before.end) { points.append(end) }
        }
        if let after = input.after {
            if let start = CaptureTookHHMM.minutes(after.start) { points.append(start) }
            if let end = CaptureTookHHMM.minutes(after.end) { points.append(end) }
        }
        if let gap = input.gap {
            if let start = CaptureTookHHMM.minutes(gap.start) { points.append(start) }
            if let end = CaptureTookHHMM.minutes(gap.end) { points.append(end) }
        }
        let parsedWindow = CaptureTookHHMM.window(input.window)
        if let parsedWindow {
            points.append(parsedWindow.startMinutes)
            points.append(parsedWindow.endMinutes)
        }
        guard let minPoint = points.min(), let maxPoint = points.max(), maxPoint > minPoint else {
            return nil
        }
        let padding = max(5, (maxPoint - minPoint) / 10)
        let rangeStart = max(0, minPoint - padding)
        let rangeEnd = min(1440, maxPoint + padding)
        let span = Double(rangeEnd - rangeStart)
        guard span > 0 else { return nil }

        func x(_ minutes: Int) -> Double {
            Double(minutes - rangeStart) / span * width
        }
        func band(start: Int, end: Int) -> (x: Double, width: Double) {
            let left = x(start)
            let right = x(end)
            return (left, max(Self.minimumWidth, right - left))
        }

        var beads: [Bead] = []
        if let before = input.before,
            let start = CaptureTookHHMM.minutes(before.start),
            let end = CaptureTookHHMM.minutes(before.end), end > start
        {
            let placed = band(start: start, end: end)
            beads.append(
                Bead(
                    name: beadName(before),
                    start: before.start,
                    end: before.end,
                    clock: before.clock,
                    x: placed.x,
                    width: placed.width,
                    isOffClock: before.clock == "off",
                    isMuted: true
                )
            )
        }
        if let after = input.after,
            let start = CaptureTookHHMM.minutes(after.start),
            let end = CaptureTookHHMM.minutes(after.end), end > start
        {
            let placed = band(start: start, end: end)
            beads.append(
                Bead(
                    name: beadName(after),
                    start: after.start,
                    end: after.end,
                    clock: after.clock,
                    x: placed.x,
                    width: placed.width,
                    isOffClock: after.clock == "off",
                    isMuted: true
                )
            )
        }

        var gapBand: GapBand?
        if let gap = input.gap,
            let start = CaptureTookHHMM.minutes(gap.start),
            let end = CaptureTookHHMM.minutes(gap.end), end > start
        {
            let placed = band(start: start, end: end)
            gapBand = GapBand(
                start: gap.start,
                end: gap.end,
                note: nonempty(gap.note),
                x: placed.x,
                width: placed.width
            )
        }

        var ghost: Ghost?
        if let parsedWindow {
            let placed = band(start: parsedWindow.startMinutes, end: parsedWindow.endMinutes)
            ghost = Ghost(
                start: parsedWindow.start,
                end: parsedWindow.end,
                displayStart: CaptureTookHHMM.display(parsedWindow.start),
                displayEnd: CaptureTookHHMM.display(parsedWindow.end),
                x: placed.x,
                width: placed.width,
                isOffClock: input.isOffClock,
                minutes: parsedWindow.endMinutes - parsedWindow.startMinutes
            )
        }

        let startLabel =
            ghost.map { $0.displayStart }
            ?? gapBand.map {
                CaptureTookHHMM.display($0.start)
            }
        let endLabel =
            ghost.map { $0.displayEnd }
            ?? gapBand.map {
                CaptureTookHHMM.display($0.end)
            }

        return CaptureTookRibbonLayout(
            beads: beads,
            gap: gapBand,
            ghost: ghost,
            startLabel: startLabel,
            endLabel: endLabel,
            rangeStart: rangeStart,
            rangeEnd: rangeEnd,
            accessibilityLabel: accessibilityLabel(
                beads: beads, gap: gapBand, ghost: ghost, offClock: input.isOffClock)
        )
    }

    private static func beadName(_ bead: CaptureGapNoteBead) -> String {
        let title = bead.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? "Pomodoro" : title
    }

    private static func nonempty(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    private static func accessibilityLabel(
        beads: [Bead],
        gap: GapBand?,
        ghost: Ghost?,
        offClock: Bool
    ) -> String {
        var parts: [String] = []
        for bead in beads {
            parts.append(
                "\(bead.name) \(CaptureTookHHMM.display(bead.start)) to \(CaptureTookHHMM.display(bead.end))"
            )
        }
        if let gap {
            var gapText =
                "gap \(CaptureTookHHMM.display(gap.start)) to \(CaptureTookHHMM.display(gap.end))"
            if let note = gap.note {
                gapText += ", \(note)"
            }
            parts.append(gapText)
        }
        if let ghost {
            let clock = offClock ? "off-clock" : "worked"
            parts.append(
                "proposed \(ghost.minutes) minutes \(ghost.displayStart) to \(ghost.displayEnd), \(clock)"
            )
        }
        return parts.joined(separator: "; ")
    }
}
