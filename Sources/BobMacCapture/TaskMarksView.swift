import AppKit
import CaptureCore
import SwiftUI

/// Shared sizing and spacing constants for `TaskMarksView`, matching
/// bob-plugins' `styles.css` (`--bob-task-link-agent-glyph`, `@machine`
/// typography, and inter-mark gaps).
enum TaskMarksMetrics {
    /// Base `1 em` size for agenda `.callout` task rows (12 pt on macOS).
    static let defaultEm: CGFloat = NSFont.preferredFont(forTextStyle: .callout).pointSize
    /// Gap between consecutive marks in a strip.
    static let markSpacing: CGFloat = 5
    /// Gap between the robot glyph (or SF Symbol) and its `@machine` text.
    static let glyphTextSpacing: CGFloat = 2
    /// Default gap between a task's title and its trailing marks.
    static let titleGap: CGFloat = 6
    /// Minimum width kept for a wrapping or truncating title before an agent
    /// mark drops its `@machine` text to keep only the robot.
    static let minTitleWidthBeforeCompact: CGFloat = 120
    /// Robot box aspect ratio (20 × 16 viewBox = 1.25 × 1 em).
    static let robotWidthRatio: CGFloat = 1.25
    /// Vertical baseline descent of the 1 em glyph box (`vertical-align: -0.14em`).
    static let baselineDescentRatio: CGFloat = 0.14
}

// MARK: - Robot and pip shapes (20 × 16 viewBox)

/// The robot head, antenna, and eyes from bob-plugins'
/// `--bob-task-link-agent-glyph` in a 20 × 16 coordinate space.
struct RobotMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        func x(_ value: CGFloat) -> CGFloat { rect.minX + rect.width * value / 20 }
        func y(_ value: CGFloat) -> CGFloat { rect.minY + rect.height * value / 16 }
        func w(_ value: CGFloat) -> CGFloat { rect.width * value / 20 }
        func h(_ value: CGFloat) -> CGFloat { rect.height * value / 16 }

        var path = Path()
        path.addRoundedRect(
            in: CGRect(x: x(2.6), y: y(5.4), width: w(10.8), height: h(8.0)),
            cornerSize: CGSize(width: w(2.2), height: h(2.2))
        )
        // Antenna
        path.move(to: CGPoint(x: x(8.0), y: y(5.4)))
        path.addLine(to: CGPoint(x: x(8.0), y: y(2.6)))
        // Eyes
        path.move(to: CGPoint(x: x(6.0), y: y(8.6)))
        path.addLine(to: CGPoint(x: x(6.0), y: y(10.0)))
        path.move(to: CGPoint(x: x(10.0), y: y(8.6)))
        path.addLine(to: CGPoint(x: x(10.0), y: y(10.0)))
        return path
    }
}

/// Circle centered at the lower-right pip notch `(16, 12)` of the 20 × 16 box.
struct RobotPipDiscShape: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let cx = rect.minX + rect.width * 16.0 / 20.0
        let cy = rect.minY + rect.height * 12.0 / 16.0
        let rx = rect.width * radius / 20.0
        let ry = rect.height * radius / 16.0
        return Path(
            ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
        )
    }
}

/// The knocked-out `?`, `✓`, or `✕` path inside the `r = 4` pip disc at
/// `(16, 12)` of the 20 × 16 viewBox, matching bob-plugins' `styles.css`.
struct RobotPipKnockoutShape: Shape {
    let badge: CaptureTaskMarkBadge

    func path(in rect: CGRect) -> Path {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(
                x: rect.minX + rect.width * x / 20.0,
                y: rect.minY + rect.height * y / 16.0
            )
        }
        var path = Path()
        switch badge {
        case .ask:
            // M14.8 10.8c.1-1 2.3-1 2.3 0 0 .7-.8.9-1.2 1.2-.3.2-.4.5-.4.9m.1 1.2v.1
            path.move(to: pt(14.8, 10.8))
            path.addCurve(
                to: pt(17.1, 10.8),
                control1: pt(14.9, 9.8),
                control2: pt(17.1, 9.8)
            )
            path.addCurve(
                to: pt(15.9, 12.0),
                control1: pt(17.1, 11.5),
                control2: pt(16.3, 11.7)
            )
            path.addCurve(
                to: pt(15.5, 12.9),
                control1: pt(15.6, 12.2),
                control2: pt(15.5, 12.5)
            )
            path.move(to: pt(15.6, 14.1))
            path.addLine(to: pt(15.6, 14.2))
        case .check:
            // m14.2 12 1.2 1.2 2.5-2.8
            path.move(to: pt(14.2, 12.0))
            path.addLine(to: pt(15.4, 13.2))
            path.addLine(to: pt(17.9, 10.4))
        case .cross:
            // m14.7 10.7 2.6 2.6m0-2.6-2.6 2.6
            path.move(to: pt(14.7, 10.7))
            path.addLine(to: pt(17.3, 13.3))
            path.move(to: pt(17.3, 10.7))
            path.addLine(to: pt(14.7, 13.3))
        case .dot, .ring, .dashed, .other:
            break
        }
        return path
    }
}

/// The notched robot and its corner pip, always occupying a fixed
/// `1.25 × 1 em` box so state changes never shift layout.
@available(macOS 26.0, *)
struct RobotMarkGlyphView: View {
    let badge: CaptureTaskMarkBadge?
    let robotColor: Color
    let pipColor: Color
    let em: CGFloat

    var body: some View {
        let width = em * TaskMarksMetrics.robotWidthRatio
        let height = em
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let scale = size.height / 16.0

            // 1. Robot stroke
            context.stroke(
                RobotMarkShape().path(in: rect),
                with: .color(robotColor),
                style: StrokeStyle(
                    lineWidth: scale * 1.75,
                    lineCap: .round,
                    lineJoin: .round
                )
            )

            guard let badge, badge.isKnown else {
                return
            }

            // 2. Round notch at (16, 12) r = 5.2
            context.blendMode = .destinationOut
            context.fill(
                RobotPipDiscShape(radius: 5.2).path(in: rect),
                with: .color(.black)
            )

            // 3. Corner pip centered at (16, 12)
            context.blendMode = .normal
            switch badge {
            case .dot:
                context.fill(
                    RobotPipDiscShape(radius: 3.2).path(in: rect),
                    with: .color(pipColor)
                )
            case .ring:
                context.stroke(
                    RobotPipDiscShape(radius: 3.3).path(in: rect),
                    with: .color(pipColor),
                    style: StrokeStyle(lineWidth: scale * 1.5)
                )
            case .dashed:
                context.stroke(
                    RobotPipDiscShape(radius: 3.3).path(in: rect),
                    with: .color(pipColor),
                    style: StrokeStyle(
                        lineWidth: scale * 1.5,
                        dash: [scale * 2.0, scale * 1.5]
                    )
                )
            case .ask, .check, .cross:
                context.fill(
                    RobotPipDiscShape(radius: 4.0).path(in: rect),
                    with: .color(pipColor)
                )
                context.blendMode = .destinationOut
                let strokeWidth: CGFloat = badge == .check ? 1.35 : 1.25
                context.stroke(
                    RobotPipKnockoutShape(badge: badge).path(in: rect),
                    with: .color(.black),
                    style: StrokeStyle(
                        lineWidth: scale * strokeWidth,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
            case .other:
                break
            }
        }
        .frame(width: width, height: height)
        .alignmentGuide(.firstTextBaseline) { dimensions in
            dimensions[.bottom] - height * TaskMarksMetrics.baselineDescentRatio
        }
    }
}

/// The `in_progress` ring with a filled right half (`--bob-progress-glyph`),
/// rendered in a fixed `1 × 1 em` box.
struct InProgressMarkShape: Shape {
    let filledHalf: Bool

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) * 6.05 / 16.0
        var path = Path()
        if filledHalf {
            path.move(to: center)
            path.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(-90),
                endAngle: .degrees(90),
                clockwise: false
            )
            path.closeSubpath()
        } else {
            path.addEllipse(
                in: CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
            )
        }
        return path
    }
}

@available(macOS 26.0, *)
private struct InProgressMarkGlyphView: View {
    let color: Color
    let em: CGFloat

    var body: some View {
        ZStack {
            InProgressMarkShape(filledHalf: true)
                .fill(color)
            InProgressMarkShape(filledHalf: false)
                .stroke(color, lineWidth: em * 1.9 / 16.0)
        }
        .frame(width: em, height: em)
        .alignmentGuide(.firstTextBaseline) { dimensions in
            dimensions[.bottom] - em * TaskMarksMetrics.baselineDescentRatio
        }
    }
}

// MARK: - Shared TaskMarksView

/// Shared task-mark strip used across agenda rows, preview cards, ledger rows,
/// and pickers. Draws what Bob sends (`CaptureTaskMark`), falling back from
/// app-drawn glyph -> SF Symbol -> text, skipping undrawable marks, and keeping
/// legacy `todo` only when no usable `todo` mark replaces it.
///
/// Marks never add vertical height, never animate, and are never selected or
/// copied. Each mark carries its own hover `.help(label)`, while the strip
/// itself is `.accessibilityHidden(true)` because its row speaks all labels.
@available(macOS 26.0, *)
struct TaskMarksView: View {
    let marks: [CaptureTaskMark]
    var legacyTodo: CaptureTodoPill? = nil
    var em: CGFloat = TaskMarksMetrics.defaultEm
    /// When nil, adapts automatically via `ViewThatFits` (full, then dropping
    /// `@machine` text on marks that carry a glyph/symbol). Set explicitly to
    /// force one variant.
    var compact: Bool? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    private enum RenderedItem: Hashable {
        case mark(CaptureTaskMark)
        case legacyTodo(CaptureTodoPill)
    }

    private var items: [RenderedItem] {
        let drawable = marks.filter(\.isDrawable)
        let fallbackTodo = CaptureTaskMark.effectiveTodoPill(
            marks: drawable,
            legacyTodo: legacyTodo
        )
        guard let fallbackTodo else {
            return drawable.map(RenderedItem.mark)
        }
        var result: [RenderedItem] = []
        result.reserveCapacity(drawable.count + 1)
        var inserted = false
        for mark in drawable {
            if !inserted, mark.order >= CaptureTaskMark.todoOrder {
                result.append(.legacyTodo(fallbackTodo))
                inserted = true
            }
            result.append(.mark(mark))
        }
        if !inserted {
            result.append(.legacyTodo(fallbackTodo))
        }
        return result
    }

    private var hasCollapsibleText: Bool {
        marks.contains { $0.isDrawable && $0.hasCollapsibleText }
    }

    var body: some View {
        let rendered = items
        if !rendered.isEmpty {
            Group {
                if let compact {
                    strip(rendered, compact: compact)
                        .fixedSize()
                } else if hasCollapsibleText {
                    ViewThatFits(in: .horizontal) {
                        strip(rendered, compact: false)
                            .fixedSize()
                        strip(rendered, compact: true)
                            .fixedSize()
                    }
                } else {
                    strip(rendered, compact: false)
                        .fixedSize()
                }
            }
            .textSelection(.disabled)
            .transaction { transaction in
                transaction.animation = nil
            }
            .accessibilityHidden(true)
        }
    }

    private func strip(_ items: [RenderedItem], compact: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: TaskMarksMetrics.markSpacing) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                switch item {
                case .mark(let mark):
                    TaskMarkItemView(
                        mark: mark,
                        em: em,
                        dropText: compact && mark.hasCollapsibleText,
                        colorScheme: colorScheme,
                        contrast: contrast
                    )
                case .legacyTodo(let pill):
                    CaptureTodoPillView(pill: pill, gap: 0)
                        .help(pill.accessibilityLabel)
                }
            }
        }
    }
}

/// One drawn mark inside `TaskMarksView`.
@available(macOS 26.0, *)
private struct TaskMarkItemView: View {
    let mark: CaptureTaskMark
    let em: CGFloat
    let dropText: Bool
    let colorScheme: ColorScheme
    let contrast: ColorSchemeContrast

    private var increasedContrast: Bool {
        contrast == .increased
    }

    private var glyphInk: Color {
        CaptureEditorPalette.taskMarkGlyphColor(
            tone: mark.tone,
            scheme: colorScheme,
            contrast: contrast
        )
    }

    private var badgeInk: Color {
        CaptureEditorPalette.taskMarkGlyphColor(
            tone: mark.badgeTone ?? mark.tone,
            scheme: colorScheme,
            contrast: contrast
        )
    }

    private var textInk: Color {
        if mark.style == .todo || mark.style == .todoArmed {
            return TodoMarkPalette.ink
        }
        if mark.textWarning {
            return CaptureEditorPalette.taskMarkWarningTextColor(
                scheme: colorScheme,
                contrast: contrast
            )
        }
        if let hue = mark.hue {
            return CaptureEditorPalette.taskMarkHueColor(
                hue: hue,
                scheme: colorScheme,
                contrast: contrast
            )
        }
        if let tone = mark.tone, mark.style == .pill {
            return CaptureEditorPalette.taskMarkGlyphColor(
                tone: tone,
                scheme: colorScheme,
                contrast: contrast
            )
        }
        return CaptureEditorPalette.taskMarkQuietTextColor(
            scheme: colorScheme,
            contrast: contrast
        )
    }

    var body: some View {
        styledBody
            .help(mark.label)
    }

    @ViewBuilder
    private var styledBody: some View {
        switch mark.style {
        case .todo:
            todoCapsuleContent
                .padding(.horizontal, 5)
                .background(TodoMarkPalette.background, in: Capsule())
        case .todoArmed:
            todoCapsuleContent
                .padding(.horizontal, 5)
                .background(TodoMarkPalette.background, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(.orange, lineWidth: 1.5)
                        .padding(-2)
                }
                .padding(.horizontal, 3)
        case .dashed:
            let quiet = CaptureEditorPalette.taskMarkQuietTextColor(
                scheme: colorScheme,
                contrast: contrast
            )
            let strokeOpacity =
                increasedContrast
                ? TaskMarkTone.dashedStrokeOpacityIncreasedContrast
                : TaskMarkTone.dashedStrokeOpacity
            innerContent(textWeight: .medium)
                .padding(.horizontal, 5)
                .overlay {
                    Capsule()
                        .stroke(
                            quiet.opacity(strokeOpacity),
                            style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                        )
                        .padding(.vertical, -0.5)
                }
        case .pill:
            let fillOpacity =
                increasedContrast
                ? TaskMarkTone.pillFillOpacityIncreasedContrast
                : TaskMarkTone.pillFillOpacity
            let fillColor: Color = mark.tone != nil ? glyphInk : Color.secondary
            innerContent(textWeight: .semibold)
                .padding(.horizontal, 4)
                .background {
                    Capsule()
                        .fill(fillColor.opacity(fillOpacity))
                        .padding(.vertical, -1)
                }
                .overlay {
                    if increasedContrast {
                        Capsule()
                            .stroke(fillColor, lineWidth: 1)
                            .padding(.vertical, -1)
                    }
                }
        case nil, .other:
            innerContent(textWeight: .semibold)
        }
    }

    @ViewBuilder
    private var todoCapsuleContent: some View {
        if let text = mark.displayText, !mark.hasKnownGlyph, mark.symbol == nil {
            Text(text)
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(TodoMarkPalette.ink)
        } else {
            innerContent(textWeight: .semibold)
        }
    }

    private func innerContent(textWeight: Font.Weight) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: TaskMarksMetrics.glyphTextSpacing) {
            leadingGlyph
            if !dropText, let text = mark.displayText {
                markText(text, weight: textWeight)
            }
        }
    }

    @ViewBuilder
    private var leadingGlyph: some View {
        switch mark.glyph {
        case .robot:
            RobotMarkGlyphView(
                badge: mark.badge,
                robotColor: glyphInk,
                pipColor: badgeInk,
                em: em
            )
        case .inProgress:
            InProgressMarkGlyphView(color: glyphInk, em: em)
        case nil, .other:
            if let symbol = mark.symbol {
                Image(systemName: symbol)
                    .font(.system(size: em * 0.85, weight: .medium))
                    .foregroundStyle(glyphInk)
            }
        }
    }

    private func markText(_ text: String, weight: Font.Weight) -> some View {
        Text(text)
            .font(.system(size: em * 0.8, weight: weight))
            .foregroundStyle(textInk)
            .underline(mark.textWarning, pattern: .dot, color: textInk)
            .lineLimit(1)
    }
}

// MARK: - Title + marks layout

/// Lays out a task title beside its `TaskMarksView`:
/// 1. When full marks fit alongside the title (either on one line or leaving
///    at least `minTitleWidth` so the title wraps or truncates first), keeps
///    full marks.
/// 2. When space is still short, proposes the compact width so `TaskMarksView`
///    drops `@machine` on robot marks while keeping the robot (and keeping
///    `@machine` on armed tasks where it is all there is).
/// 3. Preserves exact `.firstTextBaseline` alignment so marks never add height.
@available(macOS 26.0, *)
struct TaskTitleMarksLayout: Layout {
    var gap: CGFloat = TaskMarksMetrics.titleGap
    var minTitleWidth: CGFloat = TaskMarksMetrics.minTitleWidthBeforeCompact

    private struct Placement {
        let titleWidth: CGFloat
        let titleSize: CGSize
        let marksWidth: CGFloat
        let marksSize: CGSize
        let baseline: CGFloat
        let titleY: CGFloat
        let marksY: CGFloat
        let totalSize: CGSize
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let placement = computePlacement(proposal: proposal, subviews: subviews) else {
            return .zero
        }
        return placement.totalSize
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard
            let placement = resolvePlacement(
                proposal: proposal,
                bounds: bounds,
                subviews: subviews
            )
        else {
            return
        }
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + placement.titleY),
            anchor: .topLeading,
            proposal: ProposedViewSize(
                width: min(placement.titleWidth, placement.titleSize.width + 0.5),
                height: placement.titleSize.height
            )
        )
        if subviews.count > 1 {
            subviews[1].place(
                at: CGPoint(
                    x: bounds.minX + placement.titleSize.width + gap,
                    y: bounds.minY + placement.marksY
                ),
                anchor: .topLeading,
                proposal: ProposedViewSize(
                    width: placement.marksWidth,
                    height: placement.marksSize.height
                )
            )
        }
    }

    func explicitAlignment(
        of guide: HorizontalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        nil
    }

    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard guide == .firstTextBaseline else {
            return nil
        }
        guard
            let placement = resolvePlacement(
                proposal: proposal,
                bounds: bounds,
                subviews: subviews
            )
        else {
            return nil
        }
        return bounds.minY + placement.baseline
    }

    private func resolvePlacement(
        proposal: ProposedViewSize,
        bounds: CGRect,
        subviews: Subviews
    ) -> Placement? {
        if let planned = computePlacement(proposal: proposal, subviews: subviews),
            planned.totalSize.width <= bounds.width + 0.5
        {
            return planned
        }
        return computePlacement(
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height),
            subviews: subviews
        )
    }

    private func computePlacement(
        proposal: ProposedViewSize,
        subviews: Subviews
    ) -> Placement? {
        guard !subviews.isEmpty else {
            return nil
        }
        let title = subviews[0]
        guard subviews.count > 1 else {
            let size = title.sizeThatFits(proposal)
            let dims = title.dimensions(in: proposal)
            return Placement(
                titleWidth: size.width,
                titleSize: size,
                marksWidth: 0,
                marksSize: .zero,
                baseline: dims[.firstTextBaseline],
                titleY: 0,
                marksY: 0,
                totalSize: size
            )
        }
        let marks = subviews[1]
        let fullMarksSize = marks.sizeThatFits(.unspecified)
        let compactMarksSize = marks.sizeThatFits(ProposedViewSize(width: 0, height: nil))
        let titleIdeal = title.sizeThatFits(.unspecified)

        let useCompact: Bool
        let titleProposedWidth: CGFloat?
        if let available = proposal.width, available.isFinite {
            let remainingFull = available - gap - fullMarksSize.width
            let fitsFull = titleIdeal.width <= remainingFull + 0.5
            let canCompact = compactMarksSize.width + 0.5 < fullMarksSize.width
            if fitsFull || remainingFull >= minTitleWidth || !canCompact {
                useCompact = false
                titleProposedWidth = max(0, remainingFull)
            } else {
                useCompact = true
                titleProposedWidth = max(0, available - gap - compactMarksSize.width)
            }
        } else {
            useCompact = false
            titleProposedWidth = nil
        }

        let marksSize = useCompact ? compactMarksSize : fullMarksSize
        // Add 0.5 pt slack for the full proposal so ViewThatFits never slips
        // into compact mode on subpixel rounding.
        let marksProposedWidth = useCompact ? compactMarksSize.width : (fullMarksSize.width + 0.5)
        let titleProposal = ProposedViewSize(width: titleProposedWidth, height: proposal.height)
        let titleSize = title.sizeThatFits(titleProposal)
        let titleDims = title.dimensions(in: titleProposal)
        let marksProposal = ProposedViewSize(width: marksProposedWidth, height: marksSize.height)
        let marksDims = marks.dimensions(in: marksProposal)

        let titleBaseline = titleDims[.firstTextBaseline]
        let marksBaseline = marksDims[.firstTextBaseline]
        let baseline = max(titleBaseline, marksBaseline)
        let titleY = baseline - titleBaseline
        let marksY = baseline - marksBaseline
        let totalHeight = max(titleY + titleSize.height, marksY + marksSize.height)
        let totalWidth = titleSize.width + gap + marksSize.width
        return Placement(
            titleWidth: titleProposedWidth ?? titleSize.width,
            titleSize: titleSize,
            marksWidth: marksProposedWidth,
            marksSize: marksSize,
            baseline: baseline,
            titleY: titleY,
            marksY: marksY,
            totalSize: CGSize(width: totalWidth, height: totalHeight)
        )
    }
}

/// Composes a task title with its trailing `TaskMarksView` (including legacy
/// `todo` fallback) under `TaskTitleMarksLayout`. When there are no marks and
/// no legacy pill, renders `title` directly.
@available(macOS 26.0, *)
struct TaskTitleMarksRow<Title: View>: View {
    let marks: [CaptureTaskMark]
    var legacyTodo: CaptureTodoPill? = nil
    var em: CGFloat = TaskMarksMetrics.defaultEm
    var gap: CGFloat = TaskMarksMetrics.titleGap
    var minTitleWidth: CGFloat = TaskMarksMetrics.minTitleWidthBeforeCompact
    @ViewBuilder let title: () -> Title

    private var hasAnyMark: Bool {
        marks.contains(where: \.isDrawable) || legacyTodo != nil
    }

    var body: some View {
        if hasAnyMark {
            TaskTitleMarksLayout(gap: gap, minTitleWidth: minTitleWidth) {
                title()
                TaskMarksView(marks: marks, legacyTodo: legacyTodo, em: em)
            }
        } else {
            title()
        }
    }
}
