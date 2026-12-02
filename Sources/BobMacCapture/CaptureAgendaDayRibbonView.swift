import CaptureCore
import SwiftUI

/// The Gap Time day ribbon: today's recorded sessions and gaps with
/// settled coverage and gap totals, a live edge, and Bob's fill hint.
/// Bob owns every fact; this only decodes geometry, caching, and
/// pixels. No clicks or copy actions in this phase; the hint renders
/// as text.
@available(macOS 26.0, *)
struct CaptureAgendaDayRibbonView: View {
    let ribbon: CaptureAgendaDayRibbon
    /// True for the one-line text fallback; false for the full track
    /// plus caption/totals form.
    let isCompact: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var now: Date {
        Date()
    }

    var body: some View {
        Group {
            if isCompact {
                compactView
            } else {
                fullView
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ribbon.accessibilityLabel)
        .accessibilityValue(ribbon.accessibilityValue(now: now))
        .accessibilityHint(ribbon.helpText)
        .help(ribbon.helpText)
        // Minute ticks invalidate live paint without measurement or
        // resize loops: heights are pinned in the planner and here.
        .animation(.none, value: ribbon.advancedLiveMinutes(now: now))
        .transaction { transaction in
            if reduceMotion {
                transaction.disablesAnimations = true
            }
        }
    }

    // MARK: - Compact

    private var compactView: some View {
        Text(compactText)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: CGFloat(CaptureAgendaLayoutMetrics.dayRibbonCompactHeight))
    }

    private var compactText: String {
        var text = ribbon.totalsText
        if let hint = ribbon.daySpan.display.openHint, !hint.isEmpty {
            text += " · \(hint)"
        }
        return text
    }

    // MARK: - Full

    private var fullView: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let span = ribbon.daySpan.span {
                    Text("\(span.start)–\(span.end)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                totalsView
            }
            GeometryReader { geometry in
                Canvas { context, size in
                    drawTrack(in: &context, size: size)
                }
                .accessibilityHidden(true)
                .frame(height: CGFloat(CaptureAgendaLayoutMetrics.dayRibbonTrackHeight))
            }
            .frame(height: CGFloat(CaptureAgendaLayoutMetrics.dayRibbonTrackHeight))
        }
        .frame(height: CGFloat(CaptureAgendaLayoutMetrics.dayRibbonFullHeight))
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var totalsView: some View {
        let isPartial = ribbon.isPartial
        let openKind = ribbon.daySpan.live?.kind == .openGap
        let tinted = ribbon.isOpenTinted
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if isPartial {
                Image(systemName: "diamond.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
            } else {
                Text(ribbon.daySpan.display.coverage)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.primary)
            }
            Text("· \(ribbon.daySpan.display.gaps) gaps")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            if openKind {
                Text("· ┄ \(ribbon.daySpan.display.open) open")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(tinted ? .orange : .secondary)
            }
            if let hint = ribbon.daySpan.display.openHint, !hint.isEmpty {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    // MARK: - Track

    private func drawTrack(in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height.isFinite, size.height > 0 else {
            return
        }
        let totalWidth = Double(size.width)
        guard let domain = ribbonDomain(now: now) else {
            return
        }
        let (spanStart, domainEnd) = domain
        guard domainEnd > spanStart else {
            return
        }
        let strokeBoost: Double = colorContrast == .increased ? 0.5 : 0
        // Settled segments in Bob's order; never compute unions.
        for segment in ribbon.daySpan.segments {
            switch segment {
            case .session(let session):
                drawSession(
                    session,
                    in: &context,
                    totalWidth: totalWidth,
                    spanStart: spanStart,
                    domainEnd: domainEnd,
                    strokeBoost: strokeBoost
                )
            case .gap(let gap):
                drawGap(
                    gap,
                    in: &context,
                    totalWidth: totalWidth,
                    spanStart: spanStart,
                    domainEnd: domainEnd,
                    strokeBoost: strokeBoost
                )
            case .other:
                continue
            }
        }
        drawOpenThread(
            in: &context,
            size: size,
            totalWidth: totalWidth,
            spanStart: spanStart,
            domainEnd: domainEnd,
            strokeBoost: strokeBoost
        )
    }

    private func ribbonDomain(now: Date) -> (Int, Int)? {
        guard let span = ribbon.daySpan.span,
              let start = CaptureAgendaDayRibbon.minutes(span.start),
              let domainEnd = ribbon.domainEndMinutes(now: now)
        else {
            return nil
        }
        return (start, domainEnd)
    }

    private func drawSession(
        _ session: CaptureAgendaDaySpan.SessionSegment,
        in context: inout GraphicsContext,
        totalWidth: Double,
        spanStart: Int,
        domainEnd: Int,
        strokeBoost: Double
    ) {
        guard let rawStart = CaptureAgendaDayRibbon.minutes(session.start),
              let rawEnd = CaptureAgendaDayRibbon.minutes(session.end)
        else {
            return
        }
        var end = rawEnd
        // Running segments extend to now, including overdue ones.
        if session.running, let edge = ribbon.liveEdgeMinutes(now: now) {
            end = max(end, min(edge, 1440))
        }
        guard end > rawStart else {
            return
        }
        let clampedStart = min(max(rawStart, spanStart), domainEnd)
        let clampedEnd = min(max(end, spanStart), domainEnd)
        guard clampedEnd > clampedStart else {
            return
        }
        let domain = Double(domainEnd - spanStart)
        guard domain > 0 else {
            return
        }
        let startPos = Double(clampedStart - spanStart) / domain
        let endPos = Double(clampedEnd - spanStart) / domain
        let x = EventTimeRailGeometry.x(startPos, totalWidth: totalWidth)
        let width = EventTimeRailGeometry.spanWidth(
            start: startPos,
            end: endPos,
            totalWidth: totalWidth
        )
        guard width.isFinite, width >= 0, x.isFinite else {
            return
        }
        let rect = CGRect(x: x, y: 2, width: max(width, 2), height: 12)
        let isRunning = session.running
        if session.isOffClock {
            // Off-clock beads keep a dashed outline, preserving the
            // distinction even while running (pink then).
            var path = Path(roundedRect: rect, cornerRadius: 3)
            let color: Color = isRunning ? .pink : PomodoroHomeColor.color(
                for: session.hue,
                scheme: colorScheme
            )
            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: 1 + strokeBoost, dash: [3, 2])
            )
        } else {
            let color: Color = isRunning
                ? .pink
                : PomodoroHomeColor.color(for: session.hue, scheme: colorScheme)
            var path = Path(roundedRect: rect, cornerRadius: 3)
            context.fill(path, with: .color(color.opacity(colorContrast == .increased ? 1 : 0.85)))
        }
    }

    private func drawGap(
        _ gap: CaptureAgendaDaySpan.GapSegment,
        in context: inout GraphicsContext,
        totalWidth: Double,
        spanStart: Int,
        domainEnd: Int,
        strokeBoost: Double
    ) {
        guard let rawStart = CaptureAgendaDayRibbon.minutes(gap.start),
              let rawEnd = CaptureAgendaDayRibbon.minutes(gap.end)
        else {
            return
        }
        guard rawEnd > rawStart else {
            return
        }
        let clampedStart = min(max(rawStart, spanStart), domainEnd)
        let clampedEnd = min(max(rawEnd, spanStart), domainEnd)
        guard clampedEnd > clampedStart else {
            return
        }
        let domain = Double(domainEnd - spanStart)
        guard domain > 0 else {
            return
        }
        let startPos = Double(clampedStart - spanStart) / domain
        let endPos = Double(clampedEnd - spanStart) / domain
        let x = EventTimeRailGeometry.x(startPos, totalWidth: totalWidth)
        let width = EventTimeRailGeometry.spanWidth(
            start: startPos,
            end: endPos,
            totalWidth: totalWidth
        )
        guard width.isFinite, width >= 0, x.isFinite else {
            return
        }
        // Gaps are tertiary hairlines.
        var line = Path()
        let midY = 8.0
        line.move(to: CGPoint(x: x, y: midY))
        line.addLine(to: CGPoint(x: x + max(width, 1), y: midY))
        context.stroke(
            line,
            with: .color(Color(nsColor: .tertiaryLabelColor)),
            style: StrokeStyle(lineWidth: 1 + strokeBoost)
        )
        drawNoteRings(
            CaptureAgendaDayRibbon.noteSlices(gap.notes, gapStart: rawStart, gapEnd: rawEnd),
            in: &context,
            totalWidth: totalWidth,
            spanStart: spanStart,
            domainEnd: domainEnd,
            color: Color(nsColor: .tertiaryLabelColor),
            strokeBoost: strokeBoost
        )
        // Only Bob-labelled gaps at least 44 points wide carry
        // duration text.
        if gap.labelled, width >= 44 {
            let label = formatMinutes(gap.minutes)
            let text = Text(label)
                .font(.caption2.monospacedDigit())
                .foregroundColor(.secondary)
            context.draw(
                text,
                at: CGPoint(x: x + width / 2, y: midY - 8),
                anchor: .center
            )
        }
    }

    private func drawOpenThread(
        in context: inout GraphicsContext,
        size: CGSize,
        totalWidth: Double,
        spanStart: Int,
        domainEnd: Int,
        strokeBoost: Double
    ) {
        guard let live = ribbon.daySpan.live, live.kind == .openGap,
              let span = ribbon.daySpan.span,
              let spanEnd = CaptureAgendaDayRibbon.minutes(span.end),
              let edge = ribbon.liveEdgeMinutes(now: now)
        else {
            return
        }
        guard edge > spanEnd else {
            return
        }
        let domain = Double(domainEnd - spanStart)
        guard domain > 0 else {
            return
        }
        let startPos = Double(min(max(spanEnd, spanStart), domainEnd) - spanStart) / domain
        let endPos = Double(edge - spanStart) / domain
        let x = EventTimeRailGeometry.x(startPos, totalWidth: totalWidth)
        let width = EventTimeRailGeometry.spanWidth(
            start: startPos,
            end: endPos,
            totalWidth: totalWidth
        )
        guard width.isFinite, width >= 0, x.isFinite else {
            return
        }
        // Open gap: accent dash ending at a now hairline.
        var thread = Path()
        let midY = 8.0
        thread.move(to: CGPoint(x: x, y: midY))
        thread.addLine(to: CGPoint(x: x + max(width, 1), y: midY))
        context.stroke(
            thread,
            with: .color(.accentColor),
            style: StrokeStyle(lineWidth: 1 + strokeBoost, dash: [4, 2])
        )
        drawNoteRings(
            CaptureAgendaDayRibbon.noteSlices(
                live.notes,
                gapStart: spanEnd,
                gapEnd: edge,
                extendTail: true
            ),
            in: &context,
            totalWidth: totalWidth,
            spanStart: spanStart,
            domainEnd: domainEnd,
            color: .accentColor,
            strokeBoost: strokeBoost
        )
        var nowLine = Path()
        let nowX = min(x + max(width, 1), totalWidth)
        nowLine.move(to: CGPoint(x: nowX, y: 1))
        nowLine.addLine(to: CGPoint(x: nowX, y: 15))
        context.stroke(
            nowLine,
            with: .color(.primary),
            style: StrokeStyle(lineWidth: 1 + strokeBoost)
        )
    }

    /// A noted gap wears a 4.5 pt hollow ring threaded on its line,
    /// one per note slice, only where the slice is at least 6 points
    /// wide. Read-only: rings carry no hit target.
    private func drawNoteRings(
        _ slices: [Range<Int>],
        in context: inout GraphicsContext,
        totalWidth: Double,
        spanStart: Int,
        domainEnd: Int,
        color: Color,
        strokeBoost: Double
    ) {
        let domain = Double(domainEnd - spanStart)
        guard domain > 0 else {
            return
        }
        let diameter = 4.5
        let midY = 8.0
        for slice in slices {
            let start = min(max(slice.lowerBound, spanStart), domainEnd)
            let end = min(max(slice.upperBound, spanStart), domainEnd)
            guard end > start else {
                continue
            }
            let startPos = Double(start - spanStart) / domain
            let endPos = Double(end - spanStart) / domain
            let x = EventTimeRailGeometry.x(startPos, totalWidth: totalWidth)
            let width = EventTimeRailGeometry.spanWidth(
                start: startPos,
                end: endPos,
                totalWidth: totalWidth
            )
            guard width.isFinite, x.isFinite, width >= 6 else {
                continue
            }
            let ring = CGRect(
                x: x + width / 2 - diameter / 2,
                y: midY - diameter / 2,
                width: diameter,
                height: diameter
            )
            context.stroke(
                Path(ellipseIn: ring),
                with: .color(color),
                style: StrokeStyle(lineWidth: 1 + strokeBoost)
            )
        }
    }

    private func formatMinutes(_ minutes: Int) -> String {
        let value = max(0, minutes)
        if value < 60 {
            return "\(value)m"
        }
        return "\(value / 60)h \(String(format: "%02d", value % 60))m"
    }
}
