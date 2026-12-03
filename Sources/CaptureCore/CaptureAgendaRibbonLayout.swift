import Foundation

/// A width-only label layout shared by the day ribbon and Calendar rail.
/// Labels are accepted by priority, kept inside the given bounds, and
/// returned in reading order.
public enum TimelineLabelLayout {
    public enum EdgeAlignment: Equatable, Sendable {
        case center
        case leading
        case trailing
    }

    public struct Input: Equatable, Sendable {
        public let id: String
        public let text: String
        public let centerX: Double
        public let width: Double
        public let priority: Int
        public let edgeAlignment: EdgeAlignment

        public init(
            id: String,
            text: String,
            centerX: Double,
            width: Double,
            priority: Int,
            edgeAlignment: EdgeAlignment = .center
        ) {
            self.id = id
            self.text = text
            self.centerX = centerX
            self.width = width
            self.priority = priority
            self.edgeAlignment = edgeAlignment
        }
    }

    public struct Placement: Equatable, Sendable {
        public let id: String
        public let text: String
        /// The left edge of the placed label.
        public let x: Double
        public let width: Double

        public init(id: String, text: String, x: Double, width: Double) {
            self.id = id
            self.text = text
            self.x = x
            self.width = width
        }

        public var centerX: Double {
            x + width / 2
        }
    }

    public static func layout(
        _ labels: [Input],
        width: Double,
        spacing: Double = 6
    ) -> [Placement] {
        guard width.isFinite, width > 0 else {
            return []
        }
        let safeSpacing = spacing.isFinite ? max(0, spacing) : 0
        let candidates = labels.filter {
            $0.centerX.isFinite && $0.width.isFinite && $0.width > 0 && $0.width <= width
        }.sorted { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }
            if lhs.centerX != rhs.centerX {
                return lhs.centerX < rhs.centerX
            }
            return lhs.id < rhs.id
        }

        var accepted: [(placement: Placement, lower: Double, upper: Double)] = []
        for candidate in candidates {
            let proposedX: Double
            switch candidate.edgeAlignment {
            case .leading:
                proposedX = 0
            case .trailing:
                proposedX = width - candidate.width
            case .center:
                proposedX = candidate.centerX - candidate.width / 2
            }
            let x = min(max(proposedX, 0), width - candidate.width)
            let lower = max(0, x - safeSpacing / 2)
            let upper = min(width, x + candidate.width + safeSpacing / 2)
            let overlaps = accepted.contains { existing in
                lower < existing.upper && existing.lower < upper
            }
            guard !overlaps else {
                continue
            }
            accepted.append(
                (
                    Placement(
                        id: candidate.id,
                        text: candidate.text,
                        x: x,
                        width: candidate.width
                    ),
                    lower,
                    upper
                ))
        }
        return accepted.map(\.placement).sorted {
            if $0.x != $1.x {
                return $0.x < $1.x
            }
            return $0.id < $1.id
        }
    }
}

/// Pure drawing geometry for the Gap Time day ribbon. The planner only
/// places Bob's decoded spans; it never joins intervals or recomputes
/// gap totals, coverage, or note partitions.
public struct CaptureAgendaRibbonLayout: Equatable, Sendable {
    public enum TextSize: Equatable, Sendable {
        case gap
        case axisEdge
        case axisHour
    }

    public struct Rect: Equatable, Sendable {
        public let x: Double
        public let y: Double
        public let width: Double
        public let height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var midX: Double { x + width / 2 }
    }

    public struct Session: Equatable, Sendable {
        public let rect: Rect
        public let hue: PomodoroHomeHue?
        public let isOffClock: Bool
        public let isRunning: Bool
    }

    public struct Gap: Equatable, Sendable {
        public let rect: Rect
        public let label: TimelineLabelLayout.Placement?
        public let ringCenters: [Double]
    }

    public struct Tick: Equatable, Sendable {
        public let x: Double
        public let labelID: String
    }

    public let channel: Rect
    public let sessions: [Session]
    public let seams: [Double]
    public let gaps: [Gap]
    public let openTail: Rect?
    public let openRingCenters: [Double]
    public let nowX: Double?
    public let ticks: [Tick]
    public let axisLabels: [TimelineLabelLayout.Placement]

    public static func plan(
        ribbon: CaptureAgendaDayRibbon,
        width: Double,
        now: Date,
        measureText: (String, TextSize) -> Double
    ) -> CaptureAgendaRibbonLayout? {
        guard width.isFinite, width > 0,
            let span = ribbon.daySpan.span,
            let spanStart = CaptureAgendaDayRibbon.minutes(span.start),
            let domainEnd = ribbon.domainEndMinutes(now: now),
            domainEnd > spanStart
        else {
            return nil
        }

        let domainMinutes = Double(domainEnd - spanStart)
        func x(for minute: Int) -> Double {
            let clamped = min(max(minute, spanStart), domainEnd)
            return Double(clamped - spanStart) / domainMinutes * width
        }
        func rect(start: Int, end: Int, y: Double, height: Double) -> Rect? {
            guard end > start else {
                return nil
            }
            let left = x(for: start)
            let right = x(for: end)
            guard right > left else {
                return nil
            }
            return Rect(x: left, y: y, width: right - left, height: height)
        }

        let channel = Rect(x: 0, y: 2, width: width, height: 12)
        var sessions: [Session] = []
        var timedSessions: [(start: Int, end: Int)] = []
        for segment in ribbon.daySpan.segments {
            guard case .session(let session) = segment,
                let start = CaptureAgendaDayRibbon.minutes(session.start),
                let rawEnd = CaptureAgendaDayRibbon.minutes(session.end)
            else {
                continue
            }
            var end = rawEnd
            if session.running, let liveEdge = ribbon.liveEdgeMinutes(now: now) {
                end = max(end, min(liveEdge, 1440))
            }
            guard let frame = rect(start: start, end: end, y: 2, height: 12) else {
                continue
            }
            sessions.append(
                Session(
                    rect: frame,
                    hue: session.hue,
                    isOffClock: session.isOffClock,
                    isRunning: session.running
                )
            )
            timedSessions.append((start, end))
        }

        timedSessions.sort {
            if $0.start != $1.start {
                return $0.start < $1.start
            }
            return $0.end < $1.end
        }
        var seams: [Double] = []
        var coveredThrough: Int?
        for session in timedSessions {
            if let coveredThrough, session.start <= coveredThrough {
                let seam = x(for: session.start)
                if seams.allSatisfy({ abs($0 - seam) > 0.5 }) {
                    seams.append(seam)
                }
            }
            coveredThrough = max(coveredThrough ?? session.end, session.end)
        }

        var gaps: [Gap] = []
        for (index, segment) in ribbon.daySpan.segments.enumerated() {
            guard case .gap(let gap) = segment,
                let start = CaptureAgendaDayRibbon.minutes(gap.start),
                let end = CaptureAgendaDayRibbon.minutes(gap.end),
                let frame = rect(start: start, end: end, y: 2, height: 12)
            else {
                continue
            }

            let labelText = gap.labelled ? formatMinutes(gap.minutes) : nil
            let labelWidth = labelText.map { measureText($0, .gap) }
            let label: TimelineLabelLayout.Placement?
            if let labelText, let labelWidth,
                labelWidth.isFinite, labelWidth > 0, labelWidth + 8 <= frame.width
            {
                label = TimelineLabelLayout.Placement(
                    id: "gap-\(index)",
                    text: labelText,
                    x: frame.midX - labelWidth / 2,
                    width: labelWidth
                )
            } else {
                label = nil
            }
            let rings = ringCenters(
                notes: gap.notes,
                gapStart: start,
                gapEnd: end,
                extendTail: false,
                label: label,
                xForMinute: x
            )
            gaps.append(Gap(rect: frame, label: label, ringCenters: rings))
        }

        var openTail: Rect?
        if ribbon.daySpan.live?.kind == .openGap,
            let spanEnd = CaptureAgendaDayRibbon.minutes(span.end),
            let edge = ribbon.liveEdgeMinutes(now: now),
            edge > spanEnd
        {
            openTail = rect(start: spanEnd, end: edge, y: 2, height: 12)
        }

        let openRingCenters: [Double]
        if ribbon.daySpan.live?.kind == .openGap,
            let spanEnd = CaptureAgendaDayRibbon.minutes(span.end),
            let edge = ribbon.liveEdgeMinutes(now: now),
            let live = ribbon.daySpan.live
        {
            openRingCenters = ringCenters(
                notes: live.notes,
                gapStart: spanEnd,
                gapEnd: edge,
                extendTail: true,
                label: nil,
                xForMinute: x
            )
        } else {
            openRingCenters = []
        }

        let hasLiveEdge: Bool
        switch ribbon.daySpan.live?.kind {
        case .running, .openGap:
            hasLiveEdge = true
        default:
            hasLiveEdge = false
        }
        let liveEdge = hasLiveEdge ? ribbon.liveEdgeMinutes(now: now) : nil
        // Clamp the full 1.5 pt now-marker stroke inside the Canvas, not
        // merely its center: at the live right edge x == width would hang
        // half the stroke outside.
        let nowX = liveEdge.map { edge -> Double in
            let center = x(for: edge)
            guard width > 1.5 else {
                return width / 2
            }
            return min(max(center, 0.75), width - 0.75)
        }

        var ticks: [Tick] = []
        var axisCandidates: [TimelineLabelLayout.Input] = []
        axisCandidates.append(
            TimelineLabelLayout.Input(
                id: "edge.start",
                text: span.start,
                centerX: 0,
                width: measureText(span.start, .axisEdge),
                priority: 100,
                edgeAlignment: .leading
            )
        )
        let endLabel = liveEdge == nil ? span.end : "now"
        axisCandidates.append(
            TimelineLabelLayout.Input(
                id: "edge.end",
                text: endLabel,
                centerX: width,
                width: measureText(endLabel, .axisEdge),
                priority: 100,
                edgeAlignment: .trailing
            )
        )

        var hour = (spanStart / 60 + 1) * 60
        while hour < domainEnd, hour < 1440 {
            let label = String(format: "%02d", hour / 60)
            let id = "hour-\(hour)"
            let hourX = x(for: hour)
            ticks.append(Tick(x: hourX, labelID: id))
            axisCandidates.append(
                TimelineLabelLayout.Input(
                    id: id,
                    text: label,
                    centerX: hourX,
                    width: measureText(label, .axisHour),
                    priority: 10
                )
            )
            hour += 60
        }

        let axisLabels = TimelineLabelLayout.layout(
            axisCandidates,
            width: width,
            spacing: 6
        )
        return CaptureAgendaRibbonLayout(
            channel: channel,
            sessions: sessions,
            seams: seams,
            gaps: gaps,
            openTail: openTail,
            openRingCenters: openRingCenters,
            nowX: nowX,
            ticks: ticks,
            axisLabels: axisLabels
        )
    }

    private static func ringCenters(
        notes: [CaptureAgendaDaySpan.GapNote],
        gapStart: Int,
        gapEnd: Int,
        extendTail: Bool,
        label: TimelineLabelLayout.Placement?,
        xForMinute: (Int) -> Double
    ) -> [Double] {
        var centers: [Double] = []
        for slice in CaptureAgendaDayRibbon.noteSlices(
            notes,
            gapStart: gapStart,
            gapEnd: gapEnd,
            extendTail: extendTail
        ) {
            let left = xForMinute(slice.lowerBound)
            let right = xForMinute(slice.upperBound)
            guard right - left >= 8 else {
                continue
            }
            var center = (left + right) / 2
            if let label,
                abs(center - label.centerX) < label.width / 2 + 2.5
            {
                center = label.x - 4.5
            }
            guard center >= left + 2.5, center <= right - 2.5 else {
                continue
            }
            centers.append(center)
        }
        return centers
    }

    private static func formatMinutes(_ minutes: Int) -> String {
        let value = max(0, minutes)
        if value < 60 {
            return "\(value)m"
        }
        return "\(value / 60)h \(String(format: "%02d", value % 60))m"
    }
}
