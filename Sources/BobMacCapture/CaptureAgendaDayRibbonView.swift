import CaptureCore
import SwiftUI

/// The Gap Time ribbon renders Bob's settled totals and decoded spans.
/// CaptureCore plans every position; this view only resolves text and
/// paints the planned channel, labels, rings, and axis.
@available(macOS 26.0, *)
struct CaptureAgendaDayRibbonView: View {
    let ribbon: CaptureAgendaDayRibbon
    /// True for the one-line text fallback; false for the hero, channel,
    /// and time-axis form.
    let isCompact: Bool
    /// Render fixtures can pin the live wall clock; the app leaves this
    /// nil and reads `Date()` as the minute timeline advances.
    var nowOverride: Date? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var now: Date { nowOverride ?? Date() }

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
        .accessibilityHint(ribbon.helpText(now: now))
        .help(ribbon.helpText(now: now))
        .animation(.none, value: ribbon.advancedLiveMinutes(now: now))
        .transaction { transaction in
            if reduceMotion {
                transaction.disablesAnimations = true
            }
        }
    }

    private var compactView: some View {
        compactText
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: CGFloat(CaptureAgendaLayoutMetrics.dayRibbonCompactHeight))
    }

    private var compactText: Text {
        ribbon.compactRuns(now: now).reduce(Text("")) { text, run in
            Text("\(text)\(compactText(for: run))")
        }
    }

    private func compactText(for run: CaptureAgendaDayRibbonTextRun) -> Text {
        switch run.role {
        case .label:
            return Text(run.text)
                .font(CaptureDayMetricStyle.labelFont)
                .foregroundColor(.secondary)
        case .gapsFigure:
            return Text(run.text)
                .font(CaptureDayMetricStyle.figureFont)
                .foregroundColor(metricInk(run.tone, text: run.text))
        case .hint:
            return Text(run.text)
                .font(.caption)
                .foregroundColor(Color(nsColor: .tertiaryLabelColor))
        case .startNowSigil:
            return Text(run.text)
                .font(.caption.weight(.bold))
                .foregroundColor(CaptureEditorPalette.color(for: .pomodoroStart))
        case .startNowWord:
            return Text(run.text)
                .font(.caption)
                .foregroundColor(.secondary)
        case .startNowAdds:
            return Text(run.text)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundColor(metricInk(run.tone, text: run.text))
        case .startNowGaps:
            return Text(run.text)
                .font(.caption.monospacedDigit())
                .foregroundColor(metricInk(run.tone, text: run.text))
        case .detail, .openGap:
            return Text(run.text)
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
        }
    }

    private func metricInk(_ tone: CaptureDayMetricTone, text: String) -> Color {
        guard text != "–" else {
            return .secondary
        }
        return CaptureDayMetricStyle.ink(tone, scheme: colorScheme, contrast: colorContrast)
    }

    private var fullView: some View {
        VStack(alignment: .leading, spacing: 3) {
            heroLine
                .frame(height: 16)
            Canvas { context, size in
                drawTrack(in: &context, size: size)
            }
            .accessibilityHidden(true)
            .frame(height: CGFloat(CaptureAgendaLayoutMetrics.dayRibbonTrackHeight))
            Canvas { context, size in
                drawAxis(in: &context, size: size)
            }
            .accessibilityHidden(true)
            .frame(height: CGFloat(CaptureAgendaLayoutMetrics.dayRibbonAxisHeight))
        }
        .padding(.vertical, 3.5)
        .frame(height: CGFloat(CaptureAgendaLayoutMetrics.dayRibbonFullHeight))
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var heroLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            settledHero
            Spacer(minLength: 4)
            if let step = ribbon.startNowStep(now: now) {
                // No outer horizontal fixedSize: ViewThatFits must receive
                // the remaining hero-line width proposal so its ladder can
                // drop the hint, then `now`, at narrow widths. Each candidate
                // keeps its own intrinsic measurement via its inner fixedSize.
                ViewThatFits(in: .horizontal) {
                    startNowProjection(step, showHint: true, showNow: true)
                    startNowProjection(step, showHint: false, showNow: true)
                    startNowProjection(step, showHint: false, showNow: false)
                }
            } else if ribbon.daySpan.live?.kind == .openGap {
                Text("┄ \(ribbon.daySpan.display.open) open")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let hint = ribbon.daySpan.display.openHint, !hint.isEmpty {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    private var settledHero: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("Gaps")
                .font(CaptureDayMetricStyle.labelFont)
                .foregroundStyle(.secondary)
            Text(ribbon.daySpan.display.gaps)
                .font(CaptureDayMetricStyle.figureFont)
                .foregroundColor(metricInk(ribbon.gapsTone, text: ribbon.daySpan.display.gaps))
            if ribbon.isPartial {
                Image(systemName: "diamond.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
            } else {
                Text("· \(ribbon.daySpan.display.coverage) tracked")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let noted = ribbon.daySpan.gapNotes?.noted, noted > 0 {
                Text("· ◦ \(noted) noted")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            if let emptyCount = ribbon.daySpan.gapNotes?.emptyCount, emptyCount > 0 {
                Text("· \(emptyCount) needs note")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    private func startNowProjection(
        _ step: CaptureAgendaDaySpan.StartNow.Step,
        showHint: Bool,
        showNow: Bool
    ) -> some View {
        let tones = ribbon.startNowTones(for: step)
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("=")
                .font(.caption.weight(.bold))
                .foregroundStyle(CaptureEditorPalette.color(for: .pomodoroStart))
            if showNow {
                Text("now")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(step.display?.adds ?? "")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundColor(metricInk(tones.adds, text: step.display?.adds ?? ""))
            Text("→")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(step.display?.gaps ?? "")
                .font(.caption.monospacedDigit())
                .foregroundColor(metricInk(tones.gaps, text: step.display?.gaps ?? ""))
            if showHint,
               let hint = ribbon.daySpan.display.openHint,
               !hint.isEmpty
            {
                Text("· \(hint)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func drawTrack(in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height.isFinite, size.height > 0 else {
            return
        }
        let measuredContext = context
        guard
            let layout = CaptureAgendaRibbonLayout.plan(
                ribbon: ribbon,
                width: Double(size.width),
                now: now,
                measureText: { text, style in
                    let resolved = measuredContext.resolve(measuredText(text, style: style))
                    return Double(resolved.measure(in: size).width)
                }
            )
        else {
            return
        }

        let channel = cgRect(layout.channel)
        let channelPath = Path(roundedRect: channel, cornerRadius: 3.5)
        let baseOpacity = colorScheme == .dark ? 0.12 : 0.07
        context.fill(channelPath, with: .color(Color.primary.opacity(baseOpacity)))

        if let tail = layout.openTail {
            let tailRect = cgRect(tail)
            context.fill(Path(tailRect), with: .color(Color.accentColor.opacity(0.10)))
            context.stroke(
                Path(tailRect),
                with: .color(Color.accentColor.opacity(0.6)),
                style: StrokeStyle(lineWidth: 1, dash: [4, 2])
            )
        }

        context.drawLayer { layer in
            layer.clip(to: channelPath)
            for session in layout.sessions {
                let rect = cgRect(session.rect)
                let color =
                    session.isRunning
                    ? CaptureEditorPalette.color(for: .pomodoroStart)
                    : PomodoroHomeColor.color(for: session.hue, scheme: colorScheme)
                if session.isOffClock {
                    layer.fill(Path(rect), with: .color(color.opacity(0.22)))
                    let inset = rect.insetBy(dx: 0.5, dy: 1.5)
                    guard inset.width > 0, inset.height > 0 else {
                        continue
                    }
                    layer.stroke(
                        Path(roundedRect: inset, cornerRadius: 2),
                        with: .color(color.opacity(0.8)),
                        style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                    )
                } else {
                    let opacity = colorContrast == .increased ? 1 : 0.85
                    layer.fill(Path(rect), with: .color(color.opacity(opacity)))
                }
            }
            for x in layout.seams {
                var eraser = layer
                eraser.blendMode = .destinationOut
                eraser.fill(
                    Path(CGRect(x: x - 0.5, y: 0, width: 1, height: size.height)),
                    with: .color(.black)
                )
            }
        }

        for gap in layout.gaps {
            for center in gap.ringCenters {
                drawRing(
                    centerX: center,
                    y: 8,
                    color: Color(nsColor: .tertiaryLabelColor),
                    in: &context
                )
            }
            if let label = gap.label {
                let text = measuredText(label.text, style: .gap)
                context.draw(
                    context.resolve(text),
                    at: CGPoint(x: label.centerX, y: 8),
                    anchor: .center
                )
            }
        }
        for center in layout.openRingCenters {
            drawRing(centerX: center, y: 8, color: .accentColor, in: &context)
        }
        if colorContrast == .increased {
            context.stroke(
                channelPath,
                with: .color(Color.primary.opacity(0.4)),
                lineWidth: 1
            )
        }
        if let nowX = layout.nowX {
            var marker = Path()
            marker.move(to: CGPoint(x: nowX, y: 0))
            marker.addLine(to: CGPoint(x: nowX, y: size.height))
            context.stroke(marker, with: .color(.primary), lineWidth: 1.5)
        }
    }

    private func drawAxis(in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height.isFinite, size.height > 0 else {
            return
        }
        let measuredContext = context
        guard
            let layout = CaptureAgendaRibbonLayout.plan(
                ribbon: ribbon,
                width: Double(size.width),
                now: now,
                measureText: { text, style in
                    let resolved = measuredContext.resolve(measuredText(text, style: style))
                    return Double(resolved.measure(in: size).width)
                }
            )
        else {
            return
        }
        for tick in layout.ticks {
            context.fill(
                Path(CGRect(x: tick.x - 0.5, y: 0, width: 1, height: 3)),
                with: .color(Color.secondary.opacity(0.55))
            )
        }
        for label in layout.axisLabels {
            let resolved = context.resolve(
                measuredText(label.text, style: axisStyle(for: label.id)))
            context.draw(
                resolved,
                at: CGPoint(x: label.x, y: 2),
                anchor: .topLeading
            )
        }
    }

    private func drawRing(
        centerX: Double,
        y: Double,
        color: Color,
        in context: inout GraphicsContext
    ) {
        let ring = CGRect(x: centerX - 2.5, y: y - 2.5, width: 5, height: 5)
        context.stroke(Path(ellipseIn: ring), with: .color(color), lineWidth: 1)
    }

    private func measuredText(
        _ value: String,
        style: CaptureAgendaRibbonLayout.TextSize
    ) -> Text {
        switch style {
        case .gap:
            return Text(value)
                .font(.caption2.monospacedDigit())
                .foregroundColor(
                    CaptureDayMetricStyle.ink(.gaps, scheme: colorScheme, contrast: colorContrast)
                )
        case .axisEdge, .axisHour:
            let color =
                style == .axisEdge
                ? Color(nsColor: .secondaryLabelColor)
                : Color(nsColor: .tertiaryLabelColor)
            return Text(value)
                .font(.system(size: 9, design: .monospaced))
                .foregroundColor(color)
        }
    }

    private func axisStyle(for id: String) -> CaptureAgendaRibbonLayout.TextSize {
        id.hasPrefix("hour-") ? .axisHour : .axisEdge
    }

    private func cgRect(_ rect: CaptureAgendaRibbonLayout.Rect) -> CGRect {
        CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}
