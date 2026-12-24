import AppKit
import CaptureCore
import SwiftUI

private struct MeetingNotesActionsEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var meetingNotesActionsEnabled: Bool {
        get { self[MeetingNotesActionsEnabledKey.self] }
        set { self[MeetingNotesActionsEnabledKey.self] = newValue }
    }
}

/// Idle-agenda views: the agenda pane renders `CaptureAgendaPlan`
/// rows verbatim. All wording, fold decisions, and row order come
/// from `CaptureAgendaPresentation` and `CaptureAgendaFitPlanner`; the
/// views below never branch on snapshot JSON or folding logic.
///
/// Height contract: every constant comes from
/// `CaptureAgendaLayoutMetrics`, and inter-row gaps live inside the
/// row views (headers, the title, and the budget row take 4 pt below;
/// other rows take 2 pt; the strip takes 4 pt above and nothing below).
/// Group containers
/// add half their vertical insets on top and half below, and groups
/// are separated by exactly `groupSpacing`. The rendered stack is
/// therefore identical to the planner's total, which
/// `CaptureAgendaHeightConsistencyTests` proves within 2 pt.
@available(macOS 26.0, *)
struct CaptureAgendaPaneView: View {
    let plan: CaptureAgendaPlan
    let presentation: CaptureAgendaPresentation
    var onExpand: (CaptureAgendaUnitID) -> Void = { _ in }
    var onJoinEvent: (URL) -> Void = { _ in }
    var onOpenEventNote: (String?) -> Void = { _ in }
    var onEventNoteFocusChange: (Bool, String?) -> Void = { _, _ in }
    var onOpenMeetingNotes: (String?) -> Void = { _ in }
    var onMeetingNotesFocusChange: (Bool, String?) -> Void = { _, _ in }
    var onReviewConflicts: () -> Void = {}
    var onOpenConflictRunbook: () -> Void = {}
    var onContentWidthChange: (CGFloat) -> Void = { _ in }

    var body: some View {
        let rows = CaptureAgendaRowsView(
            plan: plan,
            presentation: presentation,
            onExpand: onExpand,
            onJoinEvent: onJoinEvent,
            onOpenEventNote: onOpenEventNote,
            onEventNoteFocusChange: onEventNoteFocusChange,
            onOpenMeetingNotes: onOpenMeetingNotes,
            onMeetingNotesFocusChange: onMeetingNotesFocusChange,
            onReviewConflicts: onReviewConflicts,
            onOpenConflictRunbook: onOpenConflictRunbook,
            onContentWidthChange: onContentWidthChange
        )
        Group {
            if plan.overflows {
                ScrollView(.vertical) {
                    rows
                }
                .scrollBounceBehavior(.basedOnSize)
                .mask(
                    LinearGradient(
                        colors: [.black, .black, .black.opacity(0.4)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(alignment: .bottomTrailing) {
                    if plan.hiddenCount > 0 {
                        Text("\(plan.hiddenCount) more")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                            .padding(6)
                    }
                }
                .frame(
                    height: viewportRowsHeight,
                    alignment: .top
                )
            } else {
                rows.frame(
                    height: viewportRowsHeight,
                    alignment: .top
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(CGFloat(CaptureAgendaLayoutMetrics.panePadding))
        .background(.thinMaterial)
        .clipShape(
            RoundedRectangle(
                cornerRadius: CGFloat(CaptureAgendaLayoutMetrics.cornerRadius)
            )
        )
        .capturePanelWellHairline(
            cornerRadius: CGFloat(CaptureAgendaLayoutMetrics.cornerRadius)
        )
    }

    /// Rows height shared with the window's reported auxiliary height:
    /// the measured plan bounded by its budget. Both the scrolled
    /// overflow frame and the ordinary pinned frame use it, so the
    /// rendered pane and the AppKit content height agree. The outer
    /// `.padding(panePadding)` below adds the pane chrome exactly once,
    /// matching `CaptureAgendaViewport.paneHeight`.
    private var viewportRowsHeight: CGFloat {
        CGFloat(
            CaptureAgendaViewport.rowsHeight(
                planTotalHeight: plan.totalHeight,
                budget: plan.budget
            )
        )
    }
}

/// The spacing-exact row stack: title, warning, groups separated by
/// `groupSpacing`, and the strip. No pane chrome, so its fitting size
/// is exactly the planner's total. Group membership is recovered from
/// row kinds (a group header or one-row summary starts a group), and
/// each group's role, insets, and card come from matching its rows
/// against the presentation by value.
@available(macOS 26.0, *)
struct CaptureAgendaRowsView: View {
    let plan: CaptureAgendaPlan
    let presentation: CaptureAgendaPresentation
    var onExpand: (CaptureAgendaUnitID) -> Void = { _ in }
    var onJoinEvent: (URL) -> Void = { _ in }
    var onOpenEventNote: (String?) -> Void = { _ in }
    var onEventNoteFocusChange: (Bool, String?) -> Void = { _, _ in }
    var onOpenMeetingNotes: (String?) -> Void = { _ in }
    var onMeetingNotesFocusChange: (Bool, String?) -> Void = { _, _ in }
    var onReviewConflicts: () -> Void = {}
    var onOpenConflictRunbook: () -> Void = {}
    var onContentWidthChange: (CGFloat) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let targets = CaptureAgendaChipMap.targets(
            presentation: presentation,
            plan: plan
        )
        let blocks = CaptureAgendaSections.make(
            rows: plan.rows,
            presentation: presentation
        )
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .row(let index):
                    let current = plan.rows[index]
                    let isRibbon = current.kind == .dayRibbon
                    let isCompactRibbon: Bool = {
                        guard isRibbon else {
                            return false
                        }
                        if let compact = presentation.dayRibbonCompactRow,
                           current == compact
                        {
                            return true
                        }
                        return false
                    }()
                    CaptureAgendaRowView(
                        row: current,
                        role: .later,
                        expands: CaptureAgendaRowView.showsChip(
                            for: current
                        ),
                        chipUnit: targets[index],
                        dayRibbon: isRibbon ? presentation.dayRibbon : nil,
                        dayRibbonCompact: isCompactRibbon,
                        dayRibbonNow: isRibbon ? presentation.ribbonNow : nil,
                        onExpand: onExpand,
                        onJoinEvent: onJoinEvent,
                        onOpenEventNote: onOpenEventNote,
                        onEventNoteFocusChange: onEventNoteFocusChange,
                        onOpenMeetingNotes: onOpenMeetingNotes,
                        onMeetingNotesFocusChange: onMeetingNotesFocusChange,
                        onReviewConflicts: onReviewConflicts,
                        onOpenConflictRunbook: onOpenConflictRunbook
                    )
                case .group(let group, let indices, let spacerBefore):
                    if spacerBefore {
                        Spacer(minLength: 0)
                            .frame(
                                height: CGFloat(
                                    CaptureAgendaLayoutMetrics.groupSpacing
                                )
                            )
                    }
                    CaptureAgendaGroupView(
                        group: group,
                        rows: indices.map { plan.rows[$0] },
                        targets: targets,
                        baseIndex: indices.first ?? 0,
                        onExpand: onExpand,
                        onJoinEvent: onJoinEvent,
                        onOpenEventNote: onOpenEventNote,
                        onEventNoteFocusChange: onEventNoteFocusChange,
                        onOpenMeetingNotes: onOpenMeetingNotes,
                        onMeetingNotesFocusChange: onMeetingNotesFocusChange
                    )
                case .calendar(let indices, let spacerBefore):
                    if spacerBefore {
                        Spacer(minLength: 0)
                            .frame(
                                height: CGFloat(
                                    CaptureAgendaLayoutMetrics.groupSpacing
                                )
                            )
                    }
                    CaptureAgendaCalendarView(
                        rows: indices.map { plan.rows[$0] },
                        targets: targets,
                        baseIndex: indices.first ?? 0,
                        accessibilityLabel: presentation.calendar?.accessibilityLabel,
                        onExpand: onExpand,
                        onJoinEvent: onJoinEvent,
                        onOpenEventNote: onOpenEventNote,
                        onEventNoteFocusChange: onEventNoteFocusChange,
                        onOpenMeetingNotes: onOpenMeetingNotes,
                        onMeetingNotesFocusChange: onMeetingNotesFocusChange
                    )
                case .snoozed(let indices, let spacerBefore):
                    if spacerBefore {
                        Spacer(minLength: 0)
                            .frame(
                                height: CGFloat(
                                    CaptureAgendaLayoutMetrics.groupSpacing
                                )
                            )
                    }
                    CaptureAgendaSnoozedView(
                        rows: indices.map { plan.rows[$0] },
                        targets: targets,
                        baseIndex: indices.first ?? 0,
                        accessibilityLabel: presentation.snoozed?.accessibilityLabel,
                        onExpand: onExpand
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        // In-place updates cross-fade opacity only; height is never
        // animated. Reduce Motion disables the fade.
        .transition(reduceMotion ? .identity : .opacity)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.width
        } action: { width in
            guard width.isFinite, width > 0 else {
                return
            }
            onContentWidthChange(width)
        }
    }
}

/// Row-kind structure of a plan's render list: standalone rows (title,
/// headline, saved budget, warning, state, strip) stay flat, while a group header or one-row
/// summary starts a group that owns the rows up to the next header,
/// one-row summary, or strip. Group metadata (role, insets, card,
/// accessibility label) comes from matching the opening row against
/// the presentation by value: an exact match wins, else the single
/// group whose header shares the row's title text.
@available(macOS 26.0, *)
enum CaptureAgendaSectionBlock {
    case row(Int)
    case group(CaptureAgendaGroup, [Int], Bool)
    case calendar([Int], Bool)
    case snoozed([Int], Bool)

    /// True for the Calendar band's own row kinds. Group ownership
    /// stops at these, and they box into a `.calendar` block.
    static func isCalendarKind(_ kind: CaptureAgendaRowKind) -> Bool {
        switch kind {
        case .calendarHeader, .calendarRail, .calendarAllDay, .calendarRow,
             .calendarGap, .calendarConflict, .calendarMore, .calendarClear:
            return true
        case .conflict, .title, .headline, .dayRibbon, .planBudget, .multiOpenWarning,
            .stateLine, .groupHeader,
             .sessionNote, .taskHeadline, .ledgerNote, .childLine, .logHeader,
             .logEntry, .warning, .duplicate, .struck, .retired, .emptyGroup,
             .truncation, .groupOneRow, .strip, .snoozedHeader, .snoozedRow, .snoozedSummary:
            return false
        }
    }

    /// True for the Later today band's own row kinds. Group ownership
    /// stops at these, and they box into a `.snoozed` block. Snoozed
    /// rows are never swallowed by the last Pomodoro group.
    static func isSnoozedKind(_ kind: CaptureAgendaRowKind) -> Bool {
        switch kind {
        case .snoozedHeader, .snoozedRow, .snoozedSummary:
            return true
        case .conflict, .title, .headline, .dayRibbon, .planBudget, .multiOpenWarning,
            .stateLine, .groupHeader,
             .sessionNote, .taskHeadline, .ledgerNote, .childLine, .logHeader,
             .logEntry, .warning, .duplicate, .struck, .retired, .emptyGroup,
             .truncation, .groupOneRow, .strip, .calendarHeader, .calendarRail,
             .calendarAllDay, .calendarRow, .calendarGap, .calendarConflict,
             .calendarMore, .calendarClear:
            return false
        }
    }
}

@available(macOS 26.0, *)
enum CaptureAgendaSections {
    static func make(
        rows: [CaptureAgendaRow],
        presentation: CaptureAgendaPresentation
    ) -> [CaptureAgendaSectionBlock] {
        var blocks: [CaptureAgendaSectionBlock] = []
        var index = 0
        var groupSeen = false
        while index < rows.count {
            let row = rows[index]
            if row.kind == .planBudget {
                blocks.append(.row(index))
                index += 1
                continue
            }
            if CaptureAgendaSectionBlock.isCalendarKind(row.kind) {
                var owned: [Int] = [index]
                var cursor = index + 1
                while cursor < rows.count,
                    CaptureAgendaSectionBlock.isCalendarKind(rows[cursor].kind)
                {
                    owned.append(cursor)
                    cursor += 1
                }
                blocks.append(.calendar(owned, groupSeen))
                groupSeen = true
                index = cursor
            } else if CaptureAgendaSectionBlock.isSnoozedKind(row.kind) {
                var owned: [Int] = [index]
                var cursor = index + 1
                while cursor < rows.count,
                    CaptureAgendaSectionBlock.isSnoozedKind(rows[cursor].kind)
                {
                    owned.append(cursor)
                    cursor += 1
                }
                blocks.append(.snoozed(owned, groupSeen))
                groupSeen = true
                index = cursor
            } else if row.kind == .groupHeader || row.kind == .groupOneRow {
                var owned: [Int] = [index]
                var cursor = index + 1
                while cursor < rows.count {
                    let next = rows[cursor]
                    if next.kind == .groupHeader || next.kind == .groupOneRow
                        || next.kind == .strip
                        || CaptureAgendaSectionBlock.isCalendarKind(next.kind)
                        || CaptureAgendaSectionBlock.isSnoozedKind(next.kind)
                    {
                        break
                    }
                    owned.append(cursor)
                    cursor += 1
                }
                if let group = owner(of: row, in: presentation) {
                    blocks.append(.group(group, owned, groupSeen))
                    groupSeen = true
                } else {
                    for member in owned {
                        blocks.append(.row(member))
                    }
                }
                index = cursor
            } else {
                blocks.append(.row(index))
                index += 1
            }
        }
        return blocks
    }

    static func owner(
        of row: CaptureAgendaRow,
        in presentation: CaptureAgendaPresentation
    ) -> CaptureAgendaGroup? {
        for group in presentation.groups {
            if row == group.headerRow || row == group.oneRowRow {
                return group
            }
        }
        let named = presentation.groups.filter {
            row.kind == .groupHeader && $0.headerRow.text == row.text
        }
        if named.count == 1 {
            return named[0]
        }
        return named.first { $0.headerRow.accessoryText == row.accessoryText }
    }
}

/// Chip targets by plan-row index: which foldable unit a chip button
/// expands. Rows are matched against the presentation's precomputed
/// row lists by value, so the view never re-derives folding logic.
/// The strip always maps to the strip unit.
@available(macOS 26.0, *)
enum CaptureAgendaChipMap {
    static func targets(
        presentation: CaptureAgendaPresentation,
        plan: CaptureAgendaPlan
    ) -> [Int: CaptureAgendaUnitID] {
        var targets: [Int: CaptureAgendaUnitID] = [:]
        for (index, row) in plan.rows.enumerated() {
            if row.kind == .strip {
                targets[index] = .strip
                continue
            }
            if row.kind == .planBudget || row.kind == .headline || row.kind == .dayRibbon
                || row.kind == .conflict
            {
                continue
            }
            if let calendar = presentation.calendar {
                if let earlier = calendar.expandEarlierRow, row == earlier {
                    targets[index] = .calendarEarlier
                    continue
                }
                if let all = calendar.expandAllRow, row == all {
                    targets[index] = .calendar
                    continue
                }
                if row == calendar.oneRowRow {
                    targets[index] = .calendar
                    continue
                }
            }
            if let snoozed = presentation.snoozed, row == snoozed.summaryRow {
                targets[index] = .snoozed
                continue
            }
            guard let found = owner(of: row, in: presentation) else {
                continue
            }
            targets[index] = found
        }
        return targets
    }

    private static func owner(
        of row: CaptureAgendaRow,
        in presentation: CaptureAgendaPresentation
    ) -> CaptureAgendaUnitID? {
        for group in presentation.groups {
            for task in group.tasks {
                if task.fullRows.contains(row) || task.noLogsRows.contains(row)
                    || task.oneLineRow == row
                {
                    return task.id
                }
            }
            if row == group.oneRowRow {
                return group.id
            }
            if row != group.headerRow && row.kind == .groupHeader
                && row.text == group.headerRow.text
            {
                return group.id
            }
        }
        return nil
    }
}

/// One Pomodoro group: the Now card (pink rail plus faint wash) for
/// the running entry, plain rows otherwise. The container adds half
/// the role's vertical insets above and half below, so the block
/// matches the planner's `groupInsets + rows` exactly: measured row
/// heights already carry their bottom gaps.
@available(macOS 26.0, *)
struct CaptureAgendaGroupView: View {
    let group: CaptureAgendaGroup
    let rows: [CaptureAgendaRow]
    let targets: [Int: CaptureAgendaUnitID]
    let baseIndex: Int
    var onExpand: (CaptureAgendaUnitID) -> Void = { _ in }
    var onJoinEvent: (URL) -> Void = { _ in }
    var onOpenEventNote: (String?) -> Void = { _ in }
    var onEventNoteFocusChange: (Bool, String?) -> Void = { _, _ in }
    var onOpenMeetingNotes: (String?) -> Void = { _ in }
    var onMeetingNotesFocusChange: (Bool, String?) -> Void = { _, _ in }
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var body: some View {
        let stack = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { offset, row in
                CaptureAgendaRowView(
                    row: row,
                    role: group.role,
                    expands: CaptureAgendaRowView.showsChip(for: row),
                    chipUnit: targets[baseIndex + offset],
                    onExpand: onExpand,
                    onJoinEvent: onJoinEvent,
                    onOpenEventNote: onOpenEventNote,
                    onEventNoteFocusChange: onEventNoteFocusChange,
                    onOpenMeetingNotes: onOpenMeetingNotes,
                    onMeetingNotesFocusChange: onMeetingNotesFocusChange
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        if group.role == .current {
            HStack(
                alignment: .top,
                spacing: CGFloat(CaptureAgendaLayoutMetrics.nowCardInnerPadding)
            ) {
                RoundedRectangle(
                    cornerRadius: CGFloat(CaptureAgendaLayoutMetrics.railWidth / 2)
                )
                .fill(CaptureEditorPalette.color(for: .pomodoroStart))
                .frame(
                    width: CGFloat(CaptureAgendaLayoutMetrics.railWidth)
                )
                stack
            }
            .padding(CGFloat(CaptureAgendaLayoutMetrics.nowCardInnerPadding))
            .background(
                CaptureEditorPalette.color(for: .pomodoroStart).opacity(
                    colorSchemeContrast == .increased ? 0.12 : 0.06
                ),
                in: RoundedRectangle(
                    cornerRadius: CGFloat(CaptureAgendaLayoutMetrics.cornerRadius)
                )
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel(group.accessibilityLabel)
        } else {
            stack
                .padding(.top, topInset)
                .padding(.bottom, bottomInset)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(group.accessibilityLabel)
        }
    }

    private var insets: Double {
        CaptureAgendaLayoutMetrics.groupVerticalInsets(role: group.role)
    }

    private var topInset: CGFloat {
        // The Now card's inner padding is uniform; other roles split
        // their insets half above and half below, matching the
        // planner's `groupInsets + rows` exactly.
        group.role == .current ? 0 : CGFloat(insets / 2)
    }

    private var bottomInset: CGFloat {
        guard group.role != .current else {
            return 0
        }
        return CGFloat(insets / 2)
    }
}

/// One rendered agenda row. Gaps live inside the row (headers and the
/// title take 4 pt below, other rows 2 pt, the strip takes 4 pt above
/// and nothing below), so the stack's height is exactly the sum the
/// planner budgets. `role` only affects group headers; every other
/// kind renders from the row alone.
/// The Calendar band: a plain block (no card) between the Now and
/// Next groups. The container adds half the calendar insets above and
/// half below, so the block matches the planner's
/// `calendarInsets + rows` exactly: measured row heights already carry
/// their bottom gaps.
@available(macOS 26.0, *)
struct CaptureAgendaCalendarView: View {
    let rows: [CaptureAgendaRow]
    let targets: [Int: CaptureAgendaUnitID]
    let baseIndex: Int
    let accessibilityLabel: String?
    var onExpand: (CaptureAgendaUnitID) -> Void = { _ in }
    var onJoinEvent: (URL) -> Void = { _ in }
    var onOpenEventNote: (String?) -> Void = { _ in }
    var onEventNoteFocusChange: (Bool, String?) -> Void = { _, _ in }
    var onOpenMeetingNotes: (String?) -> Void = { _ in }
    var onMeetingNotesFocusChange: (Bool, String?) -> Void = { _, _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { offset, row in
                CaptureAgendaRowView(
                    row: row,
                    role: .later,
                    expands: CaptureAgendaRowView.showsChip(for: row),
                    chipUnit: targets[baseIndex + offset],
                    onExpand: onExpand,
                    onJoinEvent: onJoinEvent,
                    onOpenEventNote: onOpenEventNote,
                    onEventNoteFocusChange: onEventNoteFocusChange,
                    onOpenMeetingNotes: onOpenMeetingNotes,
                    onMeetingNotesFocusChange: onMeetingNotesFocusChange
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.top, topInset)
        .padding(.bottom, bottomInset)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel ?? "Calendar")
    }

    private var topInset: CGFloat {
        CGFloat(CaptureAgendaLayoutMetrics.calendarVerticalInsets / 2)
    }

    private var bottomInset: CGFloat {
        CGFloat(CaptureAgendaLayoutMetrics.calendarVerticalInsets / 2)
    }
}

/// The Later today band: a plain block (no card) after the Later strip
/// (or after the other content when there is no strip). The container
/// adds half the snoozed insets above and half below, so the block
/// matches the planner's `snoozedInsets + rows` exactly: measured row
/// heights already carry their bottom gaps.
@available(macOS 26.0, *)
struct CaptureAgendaSnoozedView: View {
    let rows: [CaptureAgendaRow]
    let targets: [Int: CaptureAgendaUnitID]
    let baseIndex: Int
    let accessibilityLabel: String?
    var onExpand: (CaptureAgendaUnitID) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { offset, row in
                CaptureAgendaRowView(
                    row: row,
                    role: .later,
                    expands: CaptureAgendaRowView.showsChip(for: row),
                    chipUnit: targets[baseIndex + offset],
                    onExpand: onExpand
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.top, topInset)
        .padding(.bottom, bottomInset)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel ?? "Later today")
    }

    private var topInset: CGFloat {
        CGFloat(CaptureAgendaLayoutMetrics.snoozedVerticalInsets / 2)
    }

    private var bottomInset: CGFloat {
        CGFloat(CaptureAgendaLayoutMetrics.snoozedVerticalInsets / 2)
    }
}

@available(macOS 26.0, *)
struct CaptureAgendaRowView: View {
    let row: CaptureAgendaRow
    let role: CaptureAgendaRole
    let expands: Bool
    let chipUnit: CaptureAgendaUnitID?
    /// The day ribbon model for `.dayRibbon` rows; nil for every other
    /// kind. The row's text carries the settled strings for the measure
    /// key, while this paints the beads from Bob's segments.
    var dayRibbon: CaptureAgendaDayRibbon? = nil
    /// True for the compact one-line text fallback.
    var dayRibbonCompact: Bool = false
    /// Optional fixed wall clock used by render fixtures.
    var dayRibbonNow: Date? = nil
    var onExpand: (CaptureAgendaUnitID) -> Void = { _ in }
    var onJoinEvent: (URL) -> Void = { _ in }
    var onOpenEventNote: (String?) -> Void = { _ in }
    var onEventNoteFocusChange: (Bool, String?) -> Void = { _, _ in }
    var onOpenMeetingNotes: (String?) -> Void = { _ in }
    var onMeetingNotesFocusChange: (Bool, String?) -> Void = { _, _ in }
    var onReviewConflicts: () -> Void = {}
    var onOpenConflictRunbook: () -> Void = {}
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.meetingNotesActionsEnabled) private var meetingNotesActionsEnabled
    @FocusState private var eventNoteButtonIsFocused: Bool
    @FocusState private var meetingNotesButtonIsFocused: Bool

    /// Whether the row's accessory renders as a chip button: every
    /// row whose presentation names an expansion action, plus the
    /// strip, truncation, and one-row rows, which always expand.
    static func showsChip(for row: CaptureAgendaRow) -> Bool {
        // The day ribbon never expands: no clicks or copy actions in
        // this phase, even when Bob supplies an open hint.
        if row.kind == .dayRibbon {
            return false
        }
        if row.notesChip != nil {
            return true
        }
        if row.accessoryAccessibilityLabel != nil {
            return true
        }
        switch row.kind {
        case .strip, .truncation, .groupOneRow, .calendarMore, .snoozedSummary:
            return true
        case .conflict, .title, .headline, .dayRibbon, .planBudget, .multiOpenWarning,
            .stateLine, .groupHeader,
             .sessionNote, .taskHeadline, .ledgerNote, .childLine,
             .logHeader, .logEntry, .warning, .duplicate, .struck,
             .retired, .emptyGroup, .calendarHeader, .calendarRail,
             .calendarAllDay, .calendarRow, .calendarGap, .calendarConflict,
             .calendarClear, .snoozedHeader, .snoozedRow:
            return false
        }
    }

    var body: some View {
        content
            .padding(.leading, indent)
            .padding(.top, topPad)
            .onChange(of: eventNoteButtonIsFocused) { _, focused in
                onEventNoteFocusChange(focused, focused ? row.calendar?.eventNoteURL : nil)
            }
            .onChange(of: meetingNotesButtonIsFocused) { _, focused in
                onMeetingNotesFocusChange(
                    focused, focused ? row.calendar?.eventMeetingRef : nil)
            }
            .onDisappear {
                onEventNoteFocusChange(false, nil)
                onMeetingNotesFocusChange(false, nil)
            }
            .padding(.bottom, bottomPad)
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var indent: CGFloat {
        CGFloat(row.depth) * CGFloat(CaptureAgendaLayoutMetrics.indentStep)
    }

    private var topPad: CGFloat {
        row.kind == .strip ? CGFloat(CaptureAgendaLayoutMetrics.headerBottomSpacing) : 0
    }

    private var bottomPad: CGFloat {
        switch row.kind {
        case .conflict, .title, .headline, .groupHeader, .planBudget, .calendarHeader,
            .snoozedHeader:
            return CGFloat(CaptureAgendaLayoutMetrics.headerBottomSpacing)
        case .dayRibbon, .stateLine, .strip, .calendarRail:
            // The day ribbon's pinned heights are the row totals.
            return 0
        case .multiOpenWarning, .sessionNote, .taskHeadline, .ledgerNote,
             .childLine, .logHeader, .logEntry, .warning, .duplicate,
             .struck, .retired, .emptyGroup, .truncation, .groupOneRow,
             .calendarAllDay, .calendarRow, .calendarGap, .calendarConflict,
             .calendarMore, .calendarClear, .snoozedRow, .snoozedSummary:
            return CGFloat(CaptureAgendaLayoutMetrics.rowSpacing)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch row.kind {
        case .conflict:
            if let alarm = row.conflict {
                CaptureConflictBandView(
                    alarm: alarm,
                    onReview: onReviewConflicts,
                    onOpenRunbook: onOpenConflictRunbook
                )
            }
        case .title:
            titleView
        case .headline:
            dailyHeadlineView
        case .dayRibbon:
            if let ribbon = dayRibbon {
                CaptureAgendaDayRibbonView(
                    ribbon: ribbon,
                    isCompact: dayRibbonCompact,
                    nowOverride: dayRibbonNow
                )
            } else {
                Text(row.text)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(row.lineLimit)
                    .accessibilityLabel(row.accessibilityLabel ?? row.text)
            }
        case .planBudget:
            if let budget = row.planBudget {
                CapturePlanBudgetMeterRow(budget: budget)
            }
        case .multiOpenWarning:
            warningLineView
        case .stateLine:
            quietLineView
        case .groupHeader:
            headerView
        case .sessionNote:
            bulletLineView(base: .callout, color: .secondary)
        case .taskHeadline:
            headlineView
        case .ledgerNote:
            inlineLineView(
                base: .callout,
                color: .secondary,
                italic: true,
                glyph: nil
            )
        case .childLine:
            inlineLineView(
                base: .callout,
                color: .secondary,
                italic: false,
                glyph: row.statusGlyph
            )
        case .logHeader:
            inlineLineView(
                base: .footnote,
                color: Color(nsColor: .tertiaryLabelColor),
                italic: false,
                glyph: nil
            )
        case .logEntry:
            inlineLineView(
                base: .footnote,
                color: Color(nsColor: .tertiaryLabelColor),
                italic: false,
                glyph: row.statusGlyph
            )
        case .warning:
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                CaptureAgendaRowInlineText.text(
                    row.text,
                    base: .callout,
                    color: .primary
                )
                .lineLimit(row.lineLimit)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(row.accessibilityLabel ?? row.text)
        case .duplicate:
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                CaptureAgendaBadge(number: row.numberBadge)
                statusGlyphView(size: .callout)
                duplicateTextView
                    .lineLimit(row.lineLimit)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(row.accessibilityLabel ?? row.text)
        case .struck:
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                CaptureAgendaBadge(number: row.numberBadge)
                statusGlyphView(size: .callout)
                CaptureAgendaRowInlineText.text(
                    row.text,
                    marks: row.todoMarks,
                    base: .callout,
                    color: .secondary
                )
                .lineLimit(row.lineLimit)
                .strikethrough()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(row.accessibilityLabel ?? row.text)
        case .retired:
            Text(row.text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(row.lineLimit)
                .accessibilityLabel(row.accessibilityLabel ?? row.text)
        case .emptyGroup:
            Text(row.text)
                .font(.callout)
                .foregroundStyle(.tertiary)
                .lineLimit(row.lineLimit)
                .accessibilityLabel(row.accessibilityLabel ?? row.text)
        case .truncation:
            chipButton(text: row.text, label: row.accessibilityLabel ?? row.text)
        case .groupOneRow:
            oneRowView
        case .strip:
            stripView
        case .calendarHeader:
            calendarHeaderView
        case .calendarRail:
            calendarRailView
        case .calendarAllDay, .calendarGap, .calendarClear:
            quietLineView
        case .calendarRow:
            calendarRowView
        case .calendarConflict:
            warningLineView
        case .calendarMore:
            chipButton(text: row.text, label: row.accessibilityLabel ?? row.text)
        case .snoozedHeader:
            snoozedHeaderView
        case .snoozedRow:
            snoozedRowView
        case .snoozedSummary:
            snoozedSummaryChip
        }
    }

    // MARK: - Title

    private var titleView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            titleLeadingView
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(-1)
            Spacer(minLength: 4)
            titleAccessoryView
            WalkMarksView(marks: row.walkMarks)
                .fixedSize()
                .layoutPriority(1)
            if let keepMark = row.keepMark {
                KeepMarkView(mark: keepMark)
                    .padding(.leading, 2)
                    .fixedSize()
                    .layoutPriority(1)
            }
            if !row.gmailMarks.isEmpty {
                HStack(spacing: 4) {
                    ForEach(row.gmailMarks, id: \.kind) { mark in
                        GmailMarkView(mark: mark)
                    }
                }
                .padding(.leading, 2)
                .fixedSize()
                .layoutPriority(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    @ViewBuilder
    private var titleAccessoryView: some View {
        let accessory = row.accessoryText ?? ""
        let isStale = accessory == CaptureAgendaPresentation.staleSuffix
            || accessory.hasSuffix(titleStaleSuffix)
        let summary: String? = {
            guard !accessory.isEmpty, accessory != CaptureAgendaPresentation.staleSuffix else {
                return nil
            }
            if accessory.hasSuffix(titleStaleSuffix) {
                let cut = accessory.index(
                    accessory.endIndex,
                    offsetBy: -titleStaleSuffix.count
                )
                return String(accessory[..<cut])
            }
            return accessory
        }()
        if summary != nil || row.titleOffClockText != nil || isStale {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let summary, !summary.isEmpty {
                    if let titleSummary = row.titleSummary {
                        workedSummaryText(titleSummary)
                            .lineLimit(1)
                    } else {
                        Text(summary)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                if let offClockText = row.titleOffClockText {
                    Text(offClockText)
                        .lineLimit(1)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(
                            Capsule()
                                .stroke(
                                    style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                                )
                                .foregroundStyle(.secondary)
                        )
                        .accessibilityHidden(true)
                }
                if isStale {
                    // Its icon still says "stale" when the caption shortens.
                    staleMarkerView()
                        .layoutPriority(-1)
                }
            }
        }
    }

    private func workedSummaryText(_ summary: CaptureAgendaTitleSummary) -> Text {
        let label = Text(
            summary.workedText == nil ? summary.doneText : "\(summary.doneText) ·"
        )
        .font(CaptureDayMetricStyle.labelFont)
        .foregroundColor(.secondary)
        guard let workedText = summary.workedText else {
            return label
        }
        let figure = Text(workedText)
            .font(CaptureDayMetricStyle.figureFont)
            .foregroundColor(
                CaptureDayMetricStyle.ink(
                    .worked,
                    scheme: colorScheme,
                    contrast: colorSchemeContrast
                )
            )
        return Text("\(label) \(figure)")
    }

    private var titleStaleSuffix: String {
        " · \(CaptureAgendaPresentation.staleSuffix)"
    }

    private func staleMarkerView() -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "clock.badge.exclamationmark")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(CaptureAgendaPresentation.staleSuffix)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var titleLeadingView: some View {
        // "Today" reads semibold primary; the date and running note
        // stay secondary. The split is on display text, never JSON.
        let parts = row.text.split(separator: "·", maxSplits: 1)
        let head = parts.first.map(String.init) ?? row.text
        let rest = parts.count > 1 ? "·\(parts[1])" : ""
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(head.trimmingCharacters(in: .whitespaces))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                // A crowded title drops the secondary text first, then
                // shortens the stale caption. "Today" always stays whole.
                .fixedSize()
            if !rest.isEmpty {
                Text(rest)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Daily Headline

    /// The Daily Headline directly under the Today title: a run-in
    /// small-caps HEADLINE label leads the headline's first line, with
    /// wrapped text hanging under the headline, never under the label.
    private var dailyHeadlineView: some View {
        HStack(
            alignment: .firstTextBaseline,
            spacing: CGFloat(CaptureAgendaLayoutMetrics.dailyHeadlineLabelSpacing)
        ) {
            // The TODAY badge's small-caps recipe, unboxed and secondary.
            Text(CaptureAgendaPresentation.headlineLabel)
                .font(.callout.weight(.semibold).smallCaps().uppercaseSmallCaps())
                .tracking(0.5)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            Text(row.text)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(row.lineLimit)
                .truncationMode(.tail)
        }
        .help(row.text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    // MARK: - Quiet lines

    private var quietLineView: some View {
        Text(row.text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(row.lineLimit)
            .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    private var warningLineView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            CaptureAgendaRowInlineText.text(row.text, base: .callout, color: .primary)
                .lineLimit(row.lineLimit)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    private func bulletLineView(base: Font, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("•")
                .font(base)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            CaptureAgendaRowInlineText.text(
                row.text, marks: row.todoMarks, base: base, color: color
            )
            .lineLimit(row.lineLimit)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    private func inlineLineView(
        base: Font,
        color: Color,
        italic: Bool,
        glyph: String?
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let req = row.req {
                RequirementMark(state: req.state)
                    .accessibilityHidden(true)
            } else if let glyph, !glyph.isEmpty {
                CaptureAgendaStatusGlyph(symbol: glyph, base: base)
            } else if row.kind == .childLine {
                Text("•")
                    .font(base)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            styledInlineText(base: base, color: color, italic: italic)
                .lineLimit(row.lineLimit)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    private func styledInlineText(base: Font, color: Color, italic: Bool) -> Text {
        let ink: Color = row.req?.state.textIsMuted == true ? .secondary : color
        var text = CaptureAgendaRowInlineText.text(
            row.text, marks: row.todoMarks, base: base, color: ink
        )
        if row.req?.state == .dropped {
            text = text.strikethrough()
        }
        if italic {
            text = text.italic()
        }
        return text
    }

    // MARK: - Header

    @ViewBuilder
    private var headerView: some View {
        if role == .current, let countdown = headerCountdownText {
            headerStack
                .accessibilityElement(children: .combine)
                .accessibilityLabel(row.accessibilityLabel ?? row.text)
                .accessibilityValue(countdown)
        } else {
            headerStack
                .accessibilityElement(children: .combine)
                .accessibilityLabel(row.accessibilityLabel ?? row.text)
        }
    }

    private var headerStack: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            headerGlyphView
            if row.themeRefs.isEmpty {
                Text(row.text)
                    .font(
                        row.nameIsDerived
                            ? .subheadline : .subheadline.weight(.semibold)
                    )
                    .foregroundStyle(row.nameIsDerived ? .secondary : .primary)
                    .tracking(row.nameIsDerived ? 0 : 0.3)
                    .lineLimit(row.lineLimit)
            } else {
                // Named entries wear one pill per theme component (PT6);
                // the `+` stays neutral and home dots stay as they are.
                PomodoroThemeNamePillsView(
                    names: row.themeRefs.map(\.name),
                    swatches: row.themeSwatches
                )
                .lineLimit(row.lineLimit)
            }
            if let chip = row.homeChip {
                PomodoroHomeChipView(chip: chip, hue: row.homeHue, hollow: row.homeIsForecast)
            }
            if row.sessionOffClock {
                Text("off-clock")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(
                        Capsule()
                            .stroke(
                                style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                            )
                            .foregroundStyle(.secondary)
                    )
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 12)
            headerAccessoryView
        }
    }

    /// The Now countdown ("12m left", "ending now", "overdue 8m") read
    /// as the header's accessibility value, so it is not re-announced
    /// every minute. Split from display text, never JSON.
    private var headerCountdownText: String? {
        guard role == .current, let accessory = row.accessoryText else {
            return nil
        }
        let parts = accessory.split(separator: "·")
        guard parts.count > 1 else {
            return nil
        }
        let countdown = parts[1].trimmingCharacters(in: .whitespaces)
        return countdown.isEmpty ? nil : countdown
    }

    @ViewBuilder
    private var headerGlyphView: some View {
        switch role {
        case .current:
            Image(systemName: "play.circle.fill")
                .foregroundStyle(CaptureEditorPalette.color(for: .pomodoroStart))
                .accessibilityHidden(true)
        case .open:
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
        case .next:
            Image(systemName: "circle.dashed")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        case .later, .completed, .other:
            Image(systemName: "circle.dashed")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var headerAccessoryView: some View {
        if let chip = row.notesChip {
            HStack(spacing: 6) {
                plainHeaderAccessoryView
                chipButton(text: chip, label: "Show \(chip)")
            }
        } else if expands {
            chipButton(
                text: row.accessoryText ?? "",
                label: row.accessoryAccessibilityLabel ?? row.accessoryText ?? ""
            )
        } else {
            plainHeaderAccessoryView
        }
    }

    @ViewBuilder
    private var plainHeaderAccessoryView: some View {
        if role == .next, row.accessoryText == "= starts it" {
            HStack(spacing: 0) {
                Text("= ")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(
                        CaptureEditorPalette.color(for: .pomodoroStart)
                    )
                Text("starts it")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        } else if role == .open, let accessory = row.accessoryText {
            HStack(spacing: 6) {
                Text("Open")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
                if accessory != "Open" {
                    Text(openRangeText(accessory))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } else if let accessory = row.accessoryText {
            headerTimeView(accessory, hintDimmed: row.hintDimmed)
        }
    }

    private func openRangeText(_ accessory: String) -> String {
        if accessory.hasPrefix("Open · ") {
            return String(accessory.dropFirst(7))
        }
        return accessory
    }

    private func headerTimeView(_ accessory: String, hintDimmed: Bool) -> some View {
        // The current entry joins "range · countdown"; an overdue
        // countdown reads orange. Later start hints dim from
        // `row.hintDimmed`, never from the token prefix.
        let parts = accessory.split(separator: "·")
        let first = parts.first.map { $0.trimmingCharacters(in: .whitespaces) } ?? accessory
        let second = parts.count > 1
            ? parts[1].trimmingCharacters(in: .whitespaces)
            : nil
        let overdue = second?.hasPrefix("overdue") == true
        return HStack(spacing: 4) {
            Text(first)
                .font(.callout.monospacedDigit())
                .foregroundStyle(hintDimmed ? .tertiary : .secondary)
                .lineLimit(1)
            if let second {
                Text("· \(second)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(overdue ? .orange : .secondary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Task headline

    private var headlineView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            CaptureAgendaBadge(number: row.numberBadge)
            statusGlyphView(size: .callout)
            CaptureAgendaRowInlineText.text(
                row.text, marks: row.todoMarks, base: .callout, color: .primary
            )
            .lineLimit(row.lineLimit)
            todoPillView()
            Spacer(minLength: 12)
            headlineAccessoryView
            if let woke = row.woke {
                HStack(spacing: 4) {
                    Image(systemName: "alarm")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text("woke \(woke.timeText)")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    /// The task's TODO pill, right behind its title.
    @ViewBuilder
    private func todoPillView(gap: CGFloat = 6) -> some View {
        if let todo = row.todo {
            CaptureTodoPillView(pill: todo, gap: gap)
        }
    }

    @ViewBuilder
    private var headlineAccessoryView: some View {
        if expands {
            chipButton(
                text: row.accessoryText ?? "",
                label: row.accessoryAccessibilityLabel ?? row.accessoryText ?? ""
            )
        } else if let accessory = row.accessoryText {
            Text(accessory)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var duplicateTextView: some View {
        // "title ↑ in GROUP": the title reads primary, the pointer
        // secondary. The split is on display text, never JSON.
        if let range = row.text.range(of: " ↑ in ", options: .backwards) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                CaptureAgendaRowInlineText.text(
                    String(row.text[..<range.lowerBound]),
                    marks: row.todoMarks,
                    base: .callout,
                    color: .primary
                )
                todoPillView()
                Text(String(row.text[range.lowerBound...]))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                CaptureAgendaRowInlineText.text(
                    row.text,
                    marks: row.todoMarks,
                    base: .callout,
                    color: .primary
                )
                todoPillView()
            }
        }
    }

    // MARK: - One-row summary and strip

    private var oneRowView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "circle.dashed")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            // The one-row fold wears swatches, not pills (PT6).
            if !row.themeSwatches.isEmpty {
                HStack(spacing: 3) {
                    ForEach(Array(row.themeSwatches.enumerated()), id: \.offset) { _, swatch in
                        PomodoroThemeSwatchView(swatch: swatch, size: 8)
                    }
                }
            }
            CaptureAgendaRowInlineText.text(
                row.text,
                base: .callout,
                color: row.nameIsDerived ? .secondary : .primary
            )
            .lineLimit(row.lineLimit)
            if let chip = row.homeChip {
                PomodoroHomeChipView(chip: chip, hue: row.homeHue, hollow: row.homeIsForecast)
            }
            Spacer(minLength: 12)
            chipButton(
                text: row.accessoryText ?? "",
                label: row.accessibilityLabel ?? row.text
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    private var stripView: some View {
        CaptureAgendaChipButton(
            text: row.text,
            accessibilityLabel: row.accessibilityLabel ?? row.text,
            font: .footnote.weight(.medium),
            action: { [chipUnit, onExpand] in
                if let chipUnit {
                    onExpand(chipUnit)
                }
            }
        )
    }

    // MARK: - Calendar band

    private var calendarHeaderView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "calendar")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(row.text)
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(row.lineLimit)
            Spacer(minLength: 12)
            if let accessory = row.accessoryText {
                Text(accessory)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    private var calendarRailView: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.2))
                    .frame(height: 2)
                    .offset(y: 10)
                if let rail = row.calendarRail {
                    ForEach(Array(rail.events.enumerated()), id: \.offset) { _, event in
                        if let leading = event.leadingWing, leading.end - leading.start > 0.004
                        {
                            railWingView(leading, event: event, width: width)
                        }
                        railEventCapsule(event, width: width)
                        if let trailing = event.trailingWing,
                            trailing.end - trailing.start > 0.004
                        {
                            railWingView(trailing, event: event, width: width)
                        }
                    }
                    if let session = rail.runningSession {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(CaptureEditorPalette.color(for: .pomodoroStart))
                            .frame(width: railWidth(session, width: width), height: 2)
                            .position(
                                x: railX((session.start + session.end) / 2, width: width),
                                y: 14
                            )
                    }
                    Canvas { context, size in
                        let measuringContext = context
                        var candidates: [TimelineLabelLayout.Input] = rail.ticks.enumerated().map {
                            index, tick in
                            let text = Text(tick.label)
                                .font(.system(size: 7, weight: .regular, design: .monospaced))
                                .foregroundColor(Color(nsColor: .tertiaryLabelColor))
                            let measured = measuringContext.resolve(text).measure(
                                in: CGSize(width: size.width, height: size.height)
                            )
                            return TimelineLabelLayout.Input(
                                id: "tick-\(index)",
                                text: tick.label,
                                centerX: EventTimeRailGeometry.x(
                                    tick.position,
                                    totalWidth: Double(size.width)
                                ),
                                width: Double(measured.width),
                                priority: 20,
                                edgeAlignment: tick.position <= 0
                                    ? .leading
                                    : (tick.position >= 1 ? .trailing : .center)
                            )
                        }
                        if let gap = rail.firstGap, gap.end - gap.start > 0.08 {
                            let text = "\(gap.minutes)m"
                            let measured = measuringContext.resolve(
                                Text(text)
                                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                                    .foregroundColor(.secondary)
                            ).measure(in: CGSize(width: size.width, height: size.height))
                            candidates.append(
                                TimelineLabelLayout.Input(
                                    id: "free-gap",
                                    text: text,
                                    centerX: EventTimeRailGeometry.x(
                                        (gap.start + gap.end) / 2,
                                        totalWidth: Double(size.width)
                                    ),
                                    width: Double(measured.width),
                                    priority: 1_000
                                )
                            )
                        }
                        let placements = TimelineLabelLayout.layout(
                            candidates,
                            width: Double(size.width),
                            spacing: 6
                        )
                        for tick in rail.ticks {
                            let x = EventTimeRailGeometry.x(
                                tick.position,
                                totalWidth: Double(size.width)
                            )
                            context.fill(
                                Path(CGRect(x: x - 0.5, y: 8, width: 1, height: 4)),
                                with: .color(Color.secondary.opacity(0.45))
                            )
                        }
                        for placement in placements {
                            let isGap = placement.id == "free-gap"
                            let text = Text(placement.text)
                                .font(
                                    .system(
                                        size: isGap ? 8 : 7,
                                        weight: isGap ? .medium : .regular,
                                        design: .monospaced
                                    )
                                )
                                .foregroundColor(
                                    Color(
                                        nsColor: isGap
                                            ? .secondaryLabelColor
                                            : .tertiaryLabelColor
                                    )
                                )
                            context.draw(
                                context.resolve(text),
                                at: CGPoint(x: placement.x, y: 0),
                                anchor: .topLeading
                            )
                        }
                    }
                    .accessibilityHidden(true)
                    Rectangle()
                        .fill(Color.primary.opacity(0.8))
                        .frame(
                            width: 1,
                            height: CGFloat(CaptureAgendaLayoutMetrics.calendarRailHeight)
                        )
                        .position(x: railX(rail.now, width: width), y: 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
        }
        .frame(height: CGFloat(CaptureAgendaLayoutMetrics.calendarRailHeight))
        .accessibilityHidden(true)
    }

    private func railEventCapsule(
        _ event: CaptureAgendaRailEvent,
        width: CGFloat
    ) -> some View {
        let capsuleWidth = railWidth(event, width: width)
        return SharedRailCapsule(
            hue: event.hue,
            offClock: event.offClock,
            maybe: event.maybe
        )
        .frame(width: capsuleWidth, height: 5)
        .position(
            x: railX((event.start + event.end) / 2, width: width),
            y: 10
        )
        .accessibilityHidden(true)
    }

    private func railWidth(_ event: CaptureAgendaRailEvent, width: CGFloat) -> CGFloat {
        railSpanWidth(start: event.start, end: event.end, width: width)
    }

    private func railSpanWidth(start: Double, end: Double, width: CGFloat) -> CGFloat {
        max(
            2,
            EventTimeRailGeometry.spanWidth(
                start: start,
                end: end,
                totalWidth: Double(width)
            )
        )
    }

    /// A buffer wing fused to a rail capsule. The hatched fill lives in
    /// `SharedRailWing`; this wrapper keeps the agenda's thinner wing
    /// size and row position.
    private func railWingView(
        _ wing: CaptureAgendaRailWing,
        event: CaptureAgendaRailEvent,
        width: CGFloat
    ) -> some View {
        SharedRailWing(
            hue: event.hue,
            offClock: event.offClock,
            maybe: event.maybe,
            active: wing.active
        )
        .frame(
            width: railSpanWidth(start: wing.start, end: wing.end, width: width),
            height: 3
        )
        .position(
            x: railX((wing.start + wing.end) / 2, width: width),
            y: 10
        )
        .accessibilityHidden(true)
    }

    private func railX(_ position: Double, width: CGFloat) -> CGFloat {
        CGFloat(EventTimeRailGeometry.x(position, totalWidth: Double(width)))
    }

    private var calendarRowView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let data = row.calendar {
                Text(data.timeText)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                calendarDotView(data: data)
                if data.dimmed {
                    Text(row.text)
                        .font(.callout.italic())
                        .foregroundStyle(.secondary)
                        .lineLimit(row.lineLimit)
                } else {
                    CaptureAgendaRowInlineText.text(row.text, base: .callout, color: .primary)
                        .lineLimit(row.lineLimit)
                }
                if data.offClock {
                    Text("off-clock")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(
                            Capsule()
                                .stroke(
                                    style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                                )
                                .foregroundStyle(.secondary)
                        )
                }
                if let bufferLabel = data.bufferLabel, !bufferLabel.isEmpty {
                    Text(bufferLabel)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(
                            data.bufferActive
                                ? PomodoroHomeColor.color(
                                    for: data.hue, scheme: colorScheme)
                                : .secondary
                        )
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(
                            Capsule()
                                .stroke(style: StrokeStyle(lineWidth: 1))
                                .foregroundStyle(
                                    data.bufferActive
                                        ? PomodoroHomeColor.color(
                                            for: data.hue, scheme: colorScheme)
                                        : .secondary
                                )
                        )
                }
                Spacer(minLength: 12)
                if let hint = data.startHint, !hint.isEmpty {
                    Text(hint)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
                if let raw = data.joinURL, let url = Self.joinableURL(raw) {
                    Button {
                        onJoinEvent(url)
                    } label: {
                        Image(systemName: "video.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityLabel("Join \(row.text)")
                }
                Button {
                    onOpenEventNote(data.eventNoteURL)
                } label: {
                    Image(systemName: "note.text")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($eventNoteButtonIsFocused)
                .accessibilityLabel("Open event note for \(row.text)")
                .accessibilityHint(data.eventNoteURL == nil
                    ? "Opens the event picker because this row has no calendar URL."
                    : "Opens the private event note for this calendar event.")
                if data.offersMeetingNotes, meetingNotesActionsEnabled {
                    Button {
                        onOpenMeetingNotes(data.eventMeetingRef)
                    } label: {
                        Text("Notes")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .focused($meetingNotesButtonIsFocused)
                    .accessibilityLabel("File meeting notes for \(row.text)")
                    .accessibilityHint("Opens the Meeting Notes sheet for this event.")
                }
                if let countdown = data.countdownText {
                    Text(countdown)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let symbol = row.statusGlyph, !symbol.isEmpty {
                    CaptureAgendaStatusGlyph(symbol: symbol, base: .callout)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    @ViewBuilder
    private func calendarDotView(data: CaptureAgendaCalendarRowData) -> some View {
        Group {
            if data.offClock {
                Circle()
                    .stroke(
                        PomodoroHomeColor.color(for: data.hue, scheme: colorScheme),
                        style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])
                    )
            } else {
                Circle()
                    .fill(PomodoroHomeColor.color(for: data.hue, scheme: colorScheme))
            }
        }
        .frame(width: 7, height: 7)
        .accessibilityHidden(true)
    }

    /// Only http(s) join URLs become buttons; anything else stays text.
    private static func joinableURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw),
            let scheme = url.scheme?.lowercased(),
            scheme == "https" || scheme == "http"
        else {
            return nil
        }
        return url
    }

    // MARK: - Later today band

    private var snoozedHeaderView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "alarm")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(row.text)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(row.lineLimit)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    private var snoozedRowView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "alarm")
                .foregroundStyle(snoozedIconColor)
                .accessibilityHidden(true)
            if let data = row.snoozed, !data.timeText.isEmpty {
                Text(data.timeText)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            CaptureAgendaRowInlineText.text(
                row.text, marks: row.todoMarks, base: .callout, color: .primary
            )
            .lineLimit(row.lineLimit)
            // The row already spaces its parts by the pill's own gap.
            todoPillView(gap: 0)
            Spacer(minLength: 12)
            if let data = row.snoozed {
                if let countdown = data.countdownText {
                    Text(countdown)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let trailing = data.trailingText {
                    Text(trailing)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(snoozedTrailingColor)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel ?? row.text)
    }

    private var snoozedIconColor: Color {
        guard let data = row.snoozed else {
            return .secondary
        }
        switch data.state {
        case .asleep:
            return .indigo.opacity(0.7)
        case .due:
            return .orange
        case .blocked, .other:
            return .secondary
        }
    }

    private var snoozedTrailingColor: Color {
        guard let data = row.snoozed else {
            return .secondary
        }
        switch data.state {
        case .due:
            return .orange
        case .blocked, .asleep, .other:
            return .secondary
        }
    }

    // MARK: - Shared pieces

    private func statusGlyphView(size: Font) -> some View {
        Group {
            if let symbol = row.statusGlyph, !symbol.isEmpty {
                CaptureAgendaStatusGlyph(symbol: symbol, base: size)
                    .frame(
                        width: CGFloat(CaptureAgendaLayoutMetrics.glyphColumnWidth),
                        alignment: .center
                    )
            } else {
                Color.clear.frame(
                    width: CGFloat(CaptureAgendaLayoutMetrics.glyphColumnWidth),
                    height: 1
                )
            }
        }
        .accessibilityHidden(true)
    }

    private func chipButton(text: String, label: String) -> some View {
        CaptureAgendaChipButton(
            text: text,
            accessibilityLabel: label,
            action: { [chipUnit, onExpand] in
                if let chipUnit {
                    onExpand(chipUnit)
                }
            }
        )
    }

    /// The collapsed Later today band: the alarm glyph beside the
    /// summary text in the shared chip capsule. The button action,
    /// accessibility label, and subdued styling match the other chips;
    /// only this band renders the icon instead of the literal word.
    /// The row measurer renders this same view, so the icon width and
    /// the row height agree between measuring and layout.
    private var snoozedSummaryChip: some View {
        CaptureAgendaChipButton(
            text: row.text,
            accessibilityLabel: row.accessibilityLabel ?? row.text,
            systemImage: "alarm",
            action: { [chipUnit, onExpand] in
                if let chipUnit {
                    onExpand(chipUnit)
                }
            }
        )
    }
}

/// The title-row selector glyphs: a fixed monospaced letter with a small
/// tier dot, plus Bob's optional `s`/`t`/`w`/`a`/`b` count. This view has no
/// controls or VoiceOver children; the title row speaks the full Bob-provided
/// labels.
private struct WalkMarksView: View {
    let marks: [CaptureAgendaWalkMark]

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var increaseContrast: Bool {
        colorSchemeContrast == .increased
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(marks, id: \.family) { mark in
                markCell(mark)
                    .transition(
                        reduceMotion
                            ? .identity
                            : .opacity.combined(
                                with: .scale(scale: 0.6, anchor: .topTrailing)
                            )
                    )
            }
        }
        .fixedSize()
        .help(marks.map(\.label).joined(separator: "\n"))
        .accessibilityHidden(true)
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.16),
            value: marks
        )
    }

    private func markCell(_ mark: CaptureAgendaWalkMark) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            ZStack(alignment: .topTrailing) {
                Text(mark.family)
                    .font(.system(.caption, design: .monospaced))
                    .fontWeight(.medium)
                    .foregroundStyle(increaseContrast ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Circle()
                    .fill(tierColor(mark.tier))
                    .frame(width: increaseContrast ? 6 : 5, height: increaseContrast ? 6 : 5)
                    .overlay {
                        if increaseContrast {
                            Circle()
                                .stroke(Color.primary.opacity(0.35), lineWidth: 0.5)
                        }
                    }
                    .offset(x: 1, y: -1)
                    .accessibilityHidden(true)
            }
            .frame(width: 13, height: 15)
            if let count = mark.count {
                Text(String(count))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .fixedSize()
    }

    private func tierColor(_ tier: String) -> Color {
        let hex =
            colorScheme == .dark
            ? WalkAttentionTone.darkHex(for: tier)
            : WalkAttentionTone.lightHex(for: tier)
        guard let hex else {
            return .accentColor
        }
        let digits = hex.dropFirst()
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else {
            return .accentColor
        }
        return Color(
            .sRGB,
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255,
            opacity: 1
        )
    }
}

/// The capsule a read-only title-row mark is drawn in: an icon with an
/// optional count. The Keep and Gmail marks share it, so they have one
/// height, padding, type size, and transition. The title row speaks for them.
private struct TitleMarkCapsule: View {
    let symbol: String
    let count: Int?
    let ink: Color
    let fill: Color
    let stroke: Color
    let isDashed: Bool
    let help: [String]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(.caption, weight: .semibold))
            if let count {
                Text(String(count))
                    .font(.system(.caption, design: .default).monospacedDigit().weight(.semibold))
                    .contentTransition(
                        reduceMotion ? .identity : .numericText(value: Double(count))
                    )
            }
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 5)
        .frame(height: 15)
        .background {
            Capsule()
                .fill(fill)
        }
        .overlay {
            Capsule()
                .stroke(
                    stroke,
                    style: StrokeStyle(lineWidth: 1, dash: isDashed ? [3, 2] : [])
                )
        }
        .fixedSize()
        .help(help.joined(separator: "\n"))
        .accessibilityHidden(true)
        .transition(
            reduceMotion
                ? .identity
                : .opacity.combined(with: .scale(scale: 0.6, anchor: .topTrailing))
        )
    }

    /// An sRGB color from a pinned `#RRGGBB` tone.
    static func color(hex: String) -> Color {
        let digits = hex.dropFirst()
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else {
            return .yellow
        }
        return Color(
            .sRGB,
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255,
            opacity: 1
        )
    }
}

/// Bob's read-only Google Keep mark. The status, tone, count, and copy
/// come directly from `keep.indicator`; this view only paints them.
private struct KeepMarkView: View {
    let mark: CaptureAgendaKeepMark

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var increaseContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var ink: Color {
        let hex: String
        switch (colorScheme == .dark, increaseContrast) {
        case (false, false):
            hex = KeepMarkTone.lightInkHex
        case (true, false):
            hex = KeepMarkTone.darkInkHex
        case (false, true):
            hex = KeepMarkTone.increasedContrastLightInkHex
        case (true, true):
            hex = KeepMarkTone.increasedContrastDarkInkHex
        }
        return TitleMarkCapsule.color(hex: hex)
    }

    private var symbol: String {
        switch mark.tone {
        case .fresh:
            "lightbulb"
        case .stale:
            "lightbulb"
        case .signin:
            "lightbulb.slash"
        }
    }

    private var surface: Color {
        let hex: String =
            colorScheme == .dark
            ? KeepMarkTone.darkSurfaceHex : KeepMarkTone.lightSurfaceHex
        return TitleMarkCapsule.color(hex: hex)
    }

    var body: some View {
        TitleMarkCapsule(
            symbol: symbol,
            count: mark.count,
            ink: mark.tone == .fresh ? ink : Color.secondary,
            fill: mark.tone == .fresh ? surface.opacity(freshFillOpacity) : .clear,
            stroke: increaseContrast
                ? Color.primary.opacity(KeepMarkTone.increasedContrastStrokeOpacity)
                : surface.opacity(strokeOpacity),
            isDashed: mark.tone != .fresh,
            help: mark.help
        )
    }

    private var freshFillOpacity: Double {
        if increaseContrast {
            KeepMarkTone.freshFillOpacityIncreasedContrast
        } else if colorScheme == .dark {
            KeepMarkTone.freshFillOpacityDark
        } else {
            KeepMarkTone.freshFillOpacityLight
        }
    }

    private var strokeOpacity: Double {
        mark.tone == .fresh
            ? KeepMarkTone.freshStrokeOpacity
            : KeepMarkTone.staleStrokeOpacity
    }
}

/// One of Obsidian's envelope pills. The count and copy come directly from
/// `gmail_tasks`; this view only paints them.
private struct GmailMarkView: View {
    let mark: CaptureAgendaGmailMark

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var increaseContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var ink: Color {
        let hex: String
        switch (colorScheme == .dark, increaseContrast) {
        case (false, false):
            hex = GmailMarkTone.lightInkHex(for: mark.kind)
        case (true, false):
            hex = GmailMarkTone.darkInkHex(for: mark.kind)
        case (false, true):
            hex = GmailMarkTone.increasedContrastLightInkHex(for: mark.kind)
        case (true, true):
            hex = GmailMarkTone.increasedContrastDarkInkHex(for: mark.kind)
        }
        return TitleMarkCapsule.color(hex: hex)
    }

    private var surface: Color {
        let tone = GmailMarkTone.surface(for: mark.kind)
        return TitleMarkCapsule.color(hex: colorScheme == .dark ? tone.darkHex : tone.lightHex)
    }

    private var newsFillOpacity: Double {
        if increaseContrast {
            GmailMarkTone.newsFillOpacityIncreasedContrast
        } else if colorScheme == .dark {
            GmailMarkTone.newsFillOpacityDark
        } else {
            GmailMarkTone.newsFillOpacityLight
        }
    }

    var body: some View {
        let isNews = mark.kind == .news
        TitleMarkCapsule(
            symbol: isNews ? "envelope" : "envelope.open",
            count: mark.count,
            ink: ink,
            fill: isNews ? surface.opacity(newsFillOpacity) : .clear,
            stroke: increaseContrast
                ? Color.primary.opacity(GmailMarkTone.increasedContrastStrokeOpacity)
                : surface.opacity(
                    isNews ? GmailMarkTone.newsStrokeOpacity : GmailMarkTone.dueStrokeOpacity),
            isDashed: !isNews,
            help: mark.help
        )
    }
}

/// Plain chip buttons that never take focus, with a hover highlight.
/// Tapping expands the unit in place; the model returns focus to the
/// editor, so keyboard focus never leaves the editor in v1.
@available(macOS 26.0, *)
struct CaptureAgendaChipButton: View {
    let text: String
    let accessibilityLabel: String
    var font: Font = .caption2.weight(.medium)
    /// Optional leading SF Symbol (the collapsed snooze summary's
    /// alarm glyph). Nil keeps the plain text chip; when set, the icon
    /// renders beside the text in the same capsule and styling.
    var systemImage: String? = nil
    var action: () -> Void = {}
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .accessibilityHidden(true)
                }
                Text(text)
                    .lineLimit(1)
            }
            .font(font)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(hovered ? .tertiary : .quaternary, in: Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovered = $0 }
        .accessibilityLabel(accessibilityLabel)
    }
}

/// The fixed-width leading number badge: `N.circle` through 50, then
/// monospaced digits in a capsule. Mirrors the start/close badges;
/// unnumbered rows keep a clear spacer so text stays aligned.
@available(macOS 26.0, *)
struct CaptureAgendaBadge: View {
    let number: Int?

    var body: some View {
        Group {
            if let number, number > 50 {
                Text("\(number)")
                    .font(.system(.caption, design: .monospaced))
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
                    .frame(
                        width: CGFloat(CaptureAgendaLayoutMetrics.badgeColumnWidth) + 14,
                        alignment: .center
                    )
            } else if let number {
                Image(systemName: "\(number).circle")
                    .foregroundStyle(.secondary)
                    .frame(
                        width: CGFloat(CaptureAgendaLayoutMetrics.badgeColumnWidth),
                        alignment: .center
                    )
            } else {
                Color.clear.frame(
                    width: CGFloat(CaptureAgendaLayoutMetrics.badgeColumnWidth),
                    height: 1
                )
            }
        }
        .accessibilityHidden(true)
    }
}

/// A checkbox status symbol: single characters reuse the editor
/// palette's checkbox colors, and SF Symbol names render directly.
@available(macOS 26.0, *)
struct CaptureAgendaStatusGlyph: View {
    let symbol: String
    let base: Font

    var body: some View {
        Group {
            if symbol.count == 1, let first = symbol.first {
                Text(symbol)
                    .font(base)
                    .foregroundStyle(CaptureEditorPalette.checkboxSymbolColor(first))
            } else {
                Image(systemName: symbol)
                    .font(base)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Inline display text: code spans read monospaced, wikilink display
/// text and icon-link glyphs read link-tinted and never
/// clickable, strong and emphasis use their intents, and fields and
/// tags read dimmed. Unmatched delimiters remain visible as authored, as the parser
/// guarantees. `marks` are Bob's TODOs: a header is bold navy on gold, and the
/// text after it warm italic, as in Obsidian.
@available(macOS 26.0, *)
enum CaptureAgendaRowInlineText {
    static func text(
        _ raw: String, marks: [CaptureTodoMark] = [], base: Font, color: Color
    ) -> Text {
        let parsed = CaptureAgendaInlineText(parsing: raw, marks: marks)
        let chars = Array(parsed.text)
        var result = Text("")
        for segment in parsed.segments {
            let slice = String(chars[segment.range])
            result = result + styledSlice(slice, segment: segment)
        }
        return result.font(base).foregroundStyle(color)
    }

    private static func styledSlice(
        _ slice: String,
        segment: CaptureAgendaInlineSegment
    ) -> Text {
        switch (segment.todo, segment.kind) {
        case (.header(let faded), _):
            return Text(AttributedString(slice, attributes: todoHeaderAttributes(faded: faded)))
        case (.body(let faded), .plain), (.body(let faded), .emphasis),
            (.body(let faded), .strong):
            return todoBody(slice, strong: segment.kind == .strong, faded: faded)
        case (_, .plain):
            return Text(slice)
        case (_, .code):
            return Text(AttributedString(slice, attributes: inlineCodeAttributes))
        case (_, .link):
            return Text(slice)
                .foregroundStyle(CaptureEditorPalette.color(for: .link))
        case (_, .strong):
            return Text(AttributedString(slice, attributes: strongAttributes))
        case (_, .emphasis):
            return Text(AttributedString(slice, attributes: emphasisAttributes))
        case (_, .field), (_, .tag):
            return Text(slice).foregroundStyle(.secondary)
        }
    }

    private static func todoHeaderAttributes(faded: Bool) -> AttributeContainer {
        var container = AttributeContainer()
        guard !faded else {
            container.swiftUI.foregroundColor = .secondary
            container.swiftUI.backgroundColor = TodoMarkPalette.background.opacity(
                TodoMarkTone.fadedBackgroundOpacity)
            return container
        }
        container.inlinePresentationIntent = .stronglyEmphasized
        container.swiftUI.foregroundColor = TodoMarkPalette.ink
        container.swiftUI.backgroundColor = TodoMarkPalette.background
        return container
    }

    private static func todoBody(_ slice: String, strong: Bool, faded: Bool) -> Text {
        var container = AttributeContainer()
        container.inlinePresentationIntent =
            strong ? [.emphasized, .stronglyEmphasized] : .emphasized
        container.swiftUI.foregroundColor = faded ? .secondary : TodoMarkPalette.body
        return Text(AttributedString(slice, attributes: container))
    }

    private static var inlineCodeAttributes: AttributeContainer {
        var container = AttributeContainer()
        container.inlinePresentationIntent = .code
        return container
    }

    private static var strongAttributes: AttributeContainer {
        var container = AttributeContainer()
        container.inlinePresentationIntent = .stronglyEmphasized
        return container
    }

    private static var emphasisAttributes: AttributeContainer {
        var container = AttributeContainer()
        container.inlinePresentationIntent = .emphasized
        return container
    }
}
