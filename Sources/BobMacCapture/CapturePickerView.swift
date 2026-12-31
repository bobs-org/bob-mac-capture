import CaptureCore
import SwiftUI

/// Layout constants for the capture picker card. They live on
/// `CapturePanelLayout` so the card, the height policy, and the panel metrics
/// share one source of truth.
extension CapturePanelLayout {
    /// Height of the filter bar (scope token, filter field, count).
    static let pickerFilterBarHeight: CGFloat = 46
    /// Fixed height of one picker row.
    static let pickerRowHeight: CGFloat = 34
    /// Fixed height of one dim "In use" info row inside the New ID composer.
    /// Info rows live inside the fixed viewport, so the budget is unchanged.
    static let pickerInfoRowHeight: CGFloat = 28
    /// Fixed height of one section header.
    static let pickerSectionHeaderHeight: CGFloat = 26
    /// Fixed height of the detail strip.
    static let pickerDetailStripHeight: CGFloat = 80
    /// Padding inside the scrollable list.
    static let pickerListPadding: CGFloat = 6
    /// Visible-row budget bounds. The presentation clamps the grouped
    /// rows-plus-headers count into this range once at open; filtering never
    /// resizes the panel.
    static let pickerMaxRows = 11
    static let pickerMinRows = 3
    /// Corner radius of the picker card.
    static let pickerCornerRadius: CGFloat = 12
}

/// Fixed-height sizing policy for the capture picker card. The budget is
/// fixed at open from the grouped presentation, so filtering never resizes
/// the panel. On short screens the card shrinks to its minimum (filter bar,
/// up to three rows, detail strip) and the list scrolls.
struct CapturePickerHeightPolicy: Equatable {
    var visibleRowBudget: Int
    var tipRowHeight: CGFloat = 0
    var displayScale: CGFloat = 1

    /// The budget clamped to the card's row bounds.
    var clampedBudget: Int {
        min(max(visibleRowBudget, 1), CapturePanelLayout.pickerMaxRows)
    }

    /// Rows kept visible in the minimum (short-screen) height.
    var minimumRowCount: Int {
        min(CapturePanelLayout.pickerMinRows, clampedBudget)
    }

    private func listViewportHeight(forRowCount rows: Int) -> CGFloat {
        return roundedToPixel(
            CapturePanelLayout.pickerListPadding * 2
                + CapturePanelLayout.pickerRowHeight * CGFloat(rows)
        )
    }

    var listViewportHeight: CGFloat {
        listViewportHeight(forRowCount: clampedBudget)
    }

    var idealHeight: CGFloat {
        let tipHostHeight = tipRowHeight > 0
            ? CapturePanelLayout.aliasTipHairlineHeight + tipRowHeight
            : 0
        return roundedToPixel(
            CapturePanelLayout.pickerFilterBarHeight
                + 1
                + listViewportHeight
                + 1
                + CapturePanelLayout.pickerDetailStripHeight
                + tipHostHeight
        )
    }

    var minimumVisibleHeight: CGFloat {
        // The optional tip is the last card row, so it yields before the
        // minimum candidate-row viewport on a short screen.
        roundedToPixel(
            CapturePanelLayout.pickerFilterBarHeight
                + 1
                + listViewportHeight(forRowCount: minimumRowCount)
                + 1
                + CapturePanelLayout.pickerDetailStripHeight
        )
    }

    var auxiliaryHeight: CapturePanelAuxiliaryHeight {
        CapturePanelAuxiliaryHeight(
            idealHeight: idealHeight,
            minimumVisibleHeight: minimumVisibleHeight
        )
    }

    private func roundedToPixel(_ value: CGFloat) -> CGFloat {
        let scale = max(displayScale, 1)
        return (value * scale).rounded(.up) / scale
    }
}

/// Builds the picker's rich text: per-segment styling (monospaced plus a faint
/// fill for code, accent tint for links) with semibold plus accent overlaid on
/// the fuzzy-match ranges.
enum CapturePickerRichText {
    static func displayText(
        _ text: String,
        segments: [TaskDisplaySegment],
        matches: [Range<Int>]
    ) -> AttributedString {
        let chars = Array(text)
        let matchedOffsets = Set(matches.flatMap { $0 })
        var result = AttributedString()
        let tiling: [TaskDisplaySegment]
        if segments.isEmpty, !chars.isEmpty {
            tiling = [TaskDisplaySegment(kind: .plain, range: 0..<chars.count)]
        } else {
            tiling = segments
        }
        for segment in tiling {
            let lower = max(segment.range.lowerBound, 0)
            let upper = min(segment.range.upperBound, chars.count)
            guard lower < upper else {
                continue
            }
            var run = lower
            while run < upper {
                let isMatch = matchedOffsets.contains(run)
                var end = run + 1
                while end < upper, matchedOffsets.contains(end) == isMatch {
                    end += 1
                }
                var part = AttributedString(String(chars[run..<end]))
                switch segment.kind {
                case .plain:
                    break
                case .code:
                    part.font = .system(.body, design: .monospaced)
                    part.backgroundColor = Color.primary.opacity(0.08)
                case .link:
                    part.foregroundColor = .accentColor
                }
                if isMatch {
                    part.inlinePresentationIntent = .stronglyEmphasized
                    part.foregroundColor = .accentColor
                }
                result += part
                run = end
            }
        }
        return result
    }
}

/// The agent beside a task row's title. At rest, live Bob marks draw through
/// `TaskMarksView` (or an older Bob's link words yield to the title). While a
/// filter matches one of the task's agent IDs, the ID follows the live robot
/// in place of `@machine` (or a plain robot when no live robot exists) at full
/// width, and the title gives way first.
@available(macOS 26.0, *)
struct CapturePickerAgentView: View {
    let agent: CapturePickerRowAgent
    var marks: [CaptureTaskMark] = []
    var em: CGFloat = TaskMarksMetrics.defaultEm

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var liveRobotMark: CaptureTaskMark? {
        marks.first { $0.kind == .agent && $0.glyph == .robot && $0.isDrawable }
    }

    private var armedAgentMark: CaptureTaskMark? {
        guard liveRobotMark == nil else { return nil }
        return marks.first { $0.kind == .agent && $0.isDrawable }
    }

    private var nonAgentMarks: [CaptureTaskMark] {
        marks.filter { $0.kind != .agent && $0.isDrawable }
    }

    var body: some View {
        if let match = agent.match {
            HStack(alignment: .firstTextBaseline, spacing: TaskMarksMetrics.markSpacing) {
                matchedIDChip(match)
                if !nonAgentMarks.isEmpty {
                    TaskMarksView(marks: nonAgentMarks, em: em)
                }
            }
            .fixedSize()
            .textSelection(.disabled)
            .transaction { transaction in
                transaction.animation = nil
            }
            .layoutPriority(2)
        } else if let label = agent.label {
            // Hidden, not cut to a sliver, when the title needs the room.
            ViewThatFits(in: .horizontal) {
                Text(label)
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
                    .fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
        }
    }

    @ViewBuilder
    private func matchedIDChip(_ match: CaptureAgentIDMatch) -> some View {
        let idText = Text(
            CapturePickerRichText.displayText(
                match.id, segments: [], matches: match.ranges)
        )
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)

        if let mark = liveRobotMark {
            let glyphInk = CaptureEditorPalette.taskMarkGlyphColor(
                tone: mark.tone,
                scheme: colorScheme,
                contrast: contrast
            )
            let badgeInk = CaptureEditorPalette.taskMarkGlyphColor(
                tone: mark.badgeTone ?? mark.tone,
                scheme: colorScheme,
                contrast: contrast
            )
            let content = HStack(alignment: .firstTextBaseline, spacing: 4) {
                RobotMarkGlyphView(
                    badge: mark.badge,
                    robotColor: glyphInk,
                    pipColor: badgeInk,
                    em: em
                )
                idText
            }
            if mark.style == .pill {
                let fillOpacity =
                    contrast == .increased
                    ? TaskMarkTone.pillFillOpacityIncreasedContrast
                    : TaskMarkTone.pillFillOpacity
                let fillColor: Color = mark.tone != nil ? glyphInk : Color.secondary
                content
                    .padding(.horizontal, 4)
                    .background {
                        Capsule()
                            .fill(fillColor.opacity(fillOpacity))
                            .padding(.vertical, -1)
                    }
                    .overlay {
                        if contrast == .increased {
                            Capsule()
                                .stroke(fillColor, lineWidth: 1)
                                .padding(.vertical, -1)
                        }
                    }
                    .help(mark.label)
            } else {
                content
                    .help(mark.label)
            }
        } else {
            let content = HStack(alignment: .firstTextBaseline, spacing: 4) {
                RobotMarkGlyphView(
                    badge: nil,
                    robotColor: .secondary,
                    pipColor: .clear,
                    em: em
                )
                idText
            }
            if let armed = armedAgentMark {
                content
                    .help(armed.label)
            } else {
                content
            }
        }
    }
}

/// The final capture picker card: filter bar, pinned section headers, rich
/// rows, detail strip, and warning states in one large elevated card that
/// spans the full auxiliary width. Renders any `CapturePickerPresentation`;
/// the open source supplies its strings through `CapturePickerSource`.
@available(macOS 26.0, *)
struct CapturePickerCard: View {
    @ObservedObject var model: CapturePanelModel

    @ObservedObject var completion: CaptureCompletionState

    init(model: CapturePanelModel) {
        self.model = model
        self.completion = model.completion
    }
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var budget: Int {
        completion.picker?.visibleRowBudget ?? 4
    }

    private var policy: CapturePickerHeightPolicy {
        CapturePickerHeightPolicy(
            visibleRowBudget: budget,
            tipRowHeight: completion.presentedAliasTip == nil
                ? 0
                : CapturePanelLayout.aliasTipRowHeight,
            displayScale: displayScale
        )
    }

    private var presentation: CapturePickerPresentation? {
        completion.pickerPresentation
    }

    private var source: CapturePickerSource {
        completion.picker?.source ?? .activeTask
    }

    var body: some View {
        VStack(spacing: 0) {
            CapturePickerFilterBar(model: model)
                .frame(height: CapturePanelLayout.pickerFilterBarHeight)

            if source.isRelationshipModifier {
                dependencyHeader
            } else if case .projectTaskMove(let context) = source {
                moveHeader(context: context)
            } else if case .parentTask(let context) = source,
                      let title = context.pickerTitle
            {
                parentTaskHeader(title: title)
            } else if case .parentTask(let context) = source, context.isOwnerMode,
                      let relationship = context.relationship
            {
                parentOwnerHeader(relationship: relationship)
            } else if case .blockID = source,
                      let status = presentation?.blockIDStatus,
                      let caption = status.ownerCaption
            {
                blockIDOwnerHeader(caption: caption, outcome: status.ownerOutcome)
            }

            Divider()

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        if let presentation {
                            ForEach(presentation.sections, id: \.id) { section in
                                Section {
                                    ForEach(section.rows, id: \.id) { row in
                                        CapturePickerRowView(
                                            model: model,
                                            row: row,
                                            showsChip: presentation.mode == .filtered
                                                || completion.picker?.source.isWikilinkTask == true
                                                || completion.picker?.includesClosedTasks == true
                                                || (row.chipText.map(CaptureClosedTaskBadge.isQuiet)
                                                    ?? false),
                                            isInfoRow: section.kind == .usedIDs
                                                || section.kind == .noteGotoHint
                                        )
                                        .id(row.id)
                                    }
                                } header: {
                                    if section.kind != .matches && section.kind != .noteGotoHint {
                                        CapturePickerSectionHeader(section: section)
                                    }
                                }
                            }
                        }
                        if let emptyState = presentation?.emptyState {
                            CapturePickerEmptyStateView(
                                emptyState: emptyState,
                                onToggleClosedScope: emptyState.offersClosedScopeToggle
                                    && source.supportsClosedTaskScope
                                    ? { model.togglePickerClosedTasks() } : nil
                            )
                            .padding(.vertical, 24)
                        }
                        listFooter
                    }
                    .padding(CapturePanelLayout.pickerListPadding)
                }
                .frame(height: policy.listViewportHeight)
                .opacity(
                    completion.pickerUpdatingCueVisible
                        ? CapturePreviewHold.dimmedOpacity : 1
                )
                .animation(
                    reduceMotion ? nil : .easeOut(duration: CapturePreviewHold.dimFadeSeconds),
                    value: completion.pickerUpdatingCueVisible
                )
                .onChange(of: completion.picker?.selectedRowID) { _, selectedID in
                    if let selectedID {
                        proxy.scrollTo(selectedID, anchor: nil)
                    }
                }
            }
            // A Control-F scope switch replaces the rows in place (about
            // 120 ms ease-out) instead of tearing the card down. Reduce
            // Motion swaps instantly.
            .id("picker-rows-\(source)")
            .transition(.opacity)

            Divider()

            CapturePickerDetailStrip(model: model)
                .frame(height: CapturePanelLayout.pickerDetailStripHeight, alignment: .top)

            if let tip = completion.presentedAliasTip {
                Divider()
                CaptureAliasTipRow(
                    presentation: CaptureAliasTipPresentation(tip: tip),
                    sigilColor: model.aliasTipSigilColor(for: tip)
                )
            }
        }
        // Scope swaps cross-fade the rows and capsule; Reduce Motion swaps
        // instantly. Typing never changes `source`, so filtering stays still.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: source)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: CapturePanelLayout.pickerCornerRadius))
        .capturePanelWellHairline(
            cornerRadius: CapturePanelLayout.pickerCornerRadius, inset: true
        )
        .shadow(radius: 18, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(cardAccessibilityLabel)
        .accessibilityHint(source.cardAccessibilityHint)
        .onAppear {
            if let presentation {
                postAnnouncement(appearedAnnouncement(source: source, presentation: presentation))
            }
        }
        .onChange(of: presentation?.matchCount) { _, matchCount in
            guard let presentation, presentation.mode == .filtered, let matchCount else {
                return
            }
            postAnnouncement(matchCount == 1 ? "1 match" : "\(matchCount) matches")
        }
        .onChange(of: completion.picker?.selectedRowID) { oldID, newID in
            guard oldID != nil,
                  let newID,
                  let row = presentation?.row(id: newID)
            else {
                return
            }
            postAnnouncement(row.accessibilityLabel)
        }
    }

    /// Direction-aware header for dependency and blocks picks.
    @ViewBuilder
    private var dependencyHeader: some View {
        let owner = completion.picker?.dependencyOwner
        let direction = source.dependencyDirection ?? .prerequisite
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .foregroundStyle(CaptureEditorPalette.color(for: .blockID))
                    .accessibilityHidden(true)
                Text(DependencyPickerIndex.headerTitle(
                    owner: owner,
                    dependentText: nil,
                    direction: direction
                ))
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if let subtitle = DependencyPickerIndex.headerSubtitle(
                owner: owner,
                dependentText: nil,
                direction: direction
            ) {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            DependencyPickerIndex.headerSubtitle(owner: owner, dependentText: nil, direction: direction)
                .map {
                    "\(DependencyPickerIndex.headerTitle(owner: owner, dependentText: nil, direction: direction)). \($0)"
                }
                ?? DependencyPickerIndex.headerTitle(owner: owner, dependentText: nil, direction: direction)
        )
    }

    /// Move-picker header: Bob's title (`Move into <dest>`) plus the
    /// trailing `from <parent> · <open> open` line. Section group headers
    /// come from the picker presentation.
    @ViewBuilder
    private func moveHeader(context: ProjectTaskMovePickerContext) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.right.square")
                    .foregroundStyle(CaptureEditorPalette.color(for: .blockID))
                    .accessibilityHidden(true)
                Text(context.pickerTitle)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Text(context.headerSuffix(openCount: context.openCount))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(context.pickerTitle). \(context.headerSuffix(openCount: context.openCount))")
    }

    /// Owner-mode `+` / `@route+` header from Bob's `picker.relationship`.
    @ViewBuilder
    private func parentOwnerHeader(relationship: CapturePickerRelationship) -> some View {
        let title = ParentTaskPickerIndex.headerTitle(relationship: relationship)
        HStack(spacing: 6) {
            Image(systemName: "link")
                .foregroundStyle(CaptureEditorPalette.color(for: .blockID))
                .accessibilityHidden(true)
            Text(title)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }

    /// Merge-in source picker header, keyed by the parsed task that will
    /// receive Bob's merge operation.
    @ViewBuilder
    private func parentTaskHeader(title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.down.to.line")
                .foregroundStyle(CaptureEditorPalette.color(for: .section))
                .accessibilityHidden(true)
            Text(title)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }

    /// Names the task a Project task ID prompt writes to when the prompt
    /// opened on one of that task's nested lines (`ID for ‘Fix flaky gkeep
    /// test’`), with what accepting does for it. Absent when the caret is on
    /// the task's own line.
    @ViewBuilder
    private func blockIDOwnerHeader(caption: String, outcome: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .foregroundStyle(CaptureEditorPalette.color(for: .blockID))
                    .accessibilityHidden(true)
                Text(caption)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if let outcome {
                Text(outcome)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(outcome.map { "\(caption). \($0)" } ?? caption)
    }

    @ViewBuilder
    private var listFooter: some View {
        let warnings = completion.picker?.warnings ?? []
        if let picker = completion.picker, picker.snapshotIsPartial {
            Text("Showing Bob's matches only")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.top, 6)
        }
        if let first = warnings.first {
            Text(warnings.count > 1 ? "\(first) (+\(warnings.count - 1) more)" : first)
                .font(.caption)
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.top, 2)
        }
        if let hint = source.operatorContinuationHint,
           model.pickerFilterIsEmpty
        {
            Text(hint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.top, 2)
        }
    }

    private func postAnnouncement(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }

    /// Open announcement: the task count for `^` and Link, the suggestion
    /// count for the New ID composer.
    private func appearedAnnouncement(
        source: CapturePickerSource,
        presentation: CapturePickerPresentation
    ) -> String {
        let announcement: String
        if case .blockID(let context) = source, context.isNewIDMode {
            let suggestions = presentation.sections
                .filter { $0.kind == .suggestions }
                .reduce(0) { $0 + $1.rows.count }
            let countText = suggestions == 1 ? "1 suggestion" : "\(suggestions) suggestions"
            announcement = "\(source.appearedAnnouncementPrefix), \(countText)"
        } else {
            // A card still loading, or one Bob cannot fill, has no count.
            let detail =
                presentation.countText.isEmpty
                ? presentation.emptyState?.title ?? "" : presentation.countText
            announcement = "\(source.appearedAnnouncementPrefix), \(detail)"
        }
        guard let tip = pickerTipAccessibilitySentence else {
            return announcement
        }
        return "\(announcement), \(tip)"
    }

    private var pickerTipAccessibilitySentence: String? {
        guard let tip = completion.presentedAliasTip,
            CaptureAliasLesson.host(for: tip.id) == .picker
        else {
            return nil
        }
        return CaptureAliasTipPresentation(tip: tip).accessibilityLabel
    }

    private var cardAccessibilityLabel: String {
        guard let tip = pickerTipAccessibilitySentence else {
            return source.cardAccessibilityLabel
        }
        return "\(source.cardAccessibilityLabel), \(tip)"
    }
}

/// Filter bar (46pt): scope token capsule, the AppKit-owned filter field, the
/// trailing count, and a spinner only while a snapshot fetch is pending. The
/// placeholder and labels come from the open source.
@available(macOS 26.0, *)
private struct CapturePickerFilterBar: View {
    @ObservedObject var model: CapturePanelModel

    @ObservedObject var completion: CaptureCompletionState
    @Environment(\.colorSchemeContrast) private var contrast

    init(model: CapturePanelModel) {
        self.model = model
        self.completion = model.completion
    }

    private var source: CapturePickerSource {
        completion.picker?.source ?? .activeTask
    }

    private var includesClosedTasks: Bool {
        completion.picker?.includesClosedTasks ?? false
    }

    private var includesArchivedNotes: Bool {
        completion.picker?.includesArchivedNotes ?? false
    }

    var body: some View {
        HStack(spacing: 8) {
            scopeCapsule
            // The scope capsule morphs across Tasks ⇄ Notes and Go To ⇄
            // Duplicate with the card's swap animation (instant under Reduce Motion).
            .id("goto-scope-capsule-\(source)-\(includesClosedTasks)")
            .transition(.opacity)

            CapturePickerFilterField(
                text: completion.picker?.filterText ?? "",
                placeholder: source.filterPlaceholder,
                accessibilityLabel: source.filterAccessibilityLabel,
                focusRequest: model.focusRequest,
                onTextChange: { model.updatePickerFilter($0) },
                makeField: { CaptureCaretAtEndNSTextField() }
            )
            .frame(maxWidth: .infinity)

            if completion.picker != nil, completion.pickerPresentation == nil {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Loading picker")
            } else if completion.pickerUpdatingCueVisible {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Updating picker")
            }
            filterBarTrailing
        }
        .padding(.horizontal, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(source.filterAccessibilityLabel)
    }

    @ViewBuilder
    private var scopeCapsule: some View {
        let caption = source.scopeCaption(
            includesClosedTasks: includesClosedTasks,
            includesArchivedNotes: includesArchivedNotes
        )
        let closedChrome = includesClosedTasks && source.supportsClosedTaskScope
        let content = HStack(spacing: 4) {
            Text(source.scopeSymbolText)
                .font(.system(.body, design: .monospaced).weight(.semibold))
                .foregroundStyle(CaptureEditorPalette.color(for: .route))
            if closedChrome {
                Image(systemName: "archivebox")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
            }
            Text(caption)
                .font(.caption.weight(.semibold))
                .foregroundStyle(
                    source.isProjectNoteScope
                        ? CaptureEditorPalette.color(for: .projectNoteName)
                        : Color.primary
                )
            if case .blockID = source, let line = completion.picker?.scopeLineNumber {
                Text("· line \(line)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            closedChrome
                ? Color.orange.opacity(contrast == .increased ? 0.30 : 0.14)
                : Color.clear,
            in: Capsule()
        )
        .background(.background.opacity(closedChrome ? 0 : 0.45), in: Capsule())

        if source.supportsClosedTaskScope {
            Button(action: { model.togglePickerClosedTasks() }) {
                content
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityLabel(caption)
            .accessibilityHint(
                includesClosedTasks ? "Show open tasks" : "Show closed tasks"
            )
        } else {
            content
        }
    }

    /// Trailing element: the task count for `^` and Link, the live
    /// availability badge capsule for the New ID composer.
    @ViewBuilder
    private var filterBarTrailing: some View {
        if case .blockID(let context) = source,
           context.isNewIDMode,
           let status = completion.pickerPresentation?.blockIDStatus
        {
            blockIDAvailabilityBadge(status: status)
        } else {
            Text(completion.pickerPresentation?.countText ?? "")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    /// Availability badge capsule for the New ID composer. The fixed width
    /// range keeps the filter field from jumping while typing.
    private func blockIDAvailabilityBadge(status: CapturePickerBlockIDStatus) -> some View {
        let content = badgeContent(status: status)
        return HStack(spacing: 4) {
            if let icon = content.icon {
                Image(systemName: icon)
            }
            Text(content.text)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(content.color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(content.color.opacity(0.12), in: Capsule())
        .frame(minWidth: 110, maxWidth: 190)
        .accessibilityLabel(content.accessibilityLabel)
    }

    private func badgeContent(status: CapturePickerBlockIDStatus) -> (
        text: String, icon: String?, color: Color, accessibilityLabel: String
    ) {
        let filter = completion.picker?.filterText ?? ""
        if status.isProjectNote {
            return ("Checked on capture", "questionmark.circle", .secondary, "ID checked on capture")
        }
        if filter.isEmpty {
            let text = status.usedCount == 1
                ? "1 ID in use"
                : "\(status.usedCount) IDs in use"
            return (text, nil, .secondary, text)
        }
        switch status.availability {
        case .available:
            return ("Available", "checkmark.circle.fill", .green, "\(filter) is available")
        case .unchecked:
            return ("Checked on capture", "questionmark.circle", .secondary, "ID checked on capture")
        case .taken(let line, _):
            if let line {
                return ("Used · line \(line)", "exclamationmark.triangle.fill", .orange, "\(filter) is already used on line \(line)")
            }
            return ("Used", "exclamationmark.triangle.fill", .orange, "\(filter) is already used")
        case .invalid(let description):
            return (description, "xmark.octagon.fill", .red, "\(filter) is invalid: \(description)")
        }
    }
}

/// One pinned section header (26pt). `^` buckets keep their Pomodoro
/// rendering (ordinal, title, time range, pink NOW pill, count, and the
/// "Not in a Pomodoro" subtitle). Block-ID sections render per kind: note
/// headings carry a `#` glyph in the section color, suggestions a `sparkles`
/// glyph in accent, and "In use" headers their similar count.
@available(macOS 26.0, *)
private struct CapturePickerSectionHeader: View {
    let section: CapturePickerSection

    var body: some View {
        // Task Wikilink sections (`wikilink-*`) never show the `^`
        // "Not in a Pomodoro" subtitle; they render title plus count.
        if section.id.hasPrefix("wikilink-") {
            return AnyView(taskCompleteFilteredHeader)
        }
        switch section.kind {
        case .noteGotoHint:
            return AnyView(EmptyView())
        case .noteHeading:
            return AnyView(noteHeadingHeader)
        case .suggestions:
            return AnyView(suggestionHeader)
        case .usedIDs:
            return AnyView(usedIDsHeader)
        case .taskCompleteFiltered, .thisNote, .inDraft:
            return AnyView(taskCompleteFilteredHeader)
        case .pomodoro, .unqueuedInProgress, .unqueuedNext, .other, .matches, .note,
            .noteGotoGroup:
            return AnyView(standardHeader)
        }
    }

    private var taskCompleteFilteredHeader: some View {
        HStack(spacing: 6) {
            Text(section.title)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Text(section.countText ?? "\(section.rows.count) task\(section.rows.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(height: CapturePanelLayout.pickerSectionHeaderHeight)
        .padding(.horizontal, 8)
        .background(.regularMaterial)
        .accessibilityAddTraits(.isHeader)
    }

    private var noteHeadingHeader: some View {
        HStack(spacing: 6) {
            Text("#")
                .font(.callout.weight(.bold))
                .foregroundStyle(CaptureEditorPalette.color(for: .section))
            Text(section.title)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Text(section.countText ?? "\(section.rows.count) task\(section.rows.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(height: CapturePanelLayout.pickerSectionHeaderHeight)
        .padding(.horizontal, 8)
        .background(.regularMaterial)
        .accessibilityAddTraits(.isHeader)
    }

    private var suggestionHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .foregroundStyle(Color.accentColor)
            Text(section.title)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
        }
        .frame(height: CapturePanelLayout.pickerSectionHeaderHeight)
        .padding(.horizontal, 8)
        .background(.regularMaterial)
        .accessibilityAddTraits(.isHeader)
    }

    private var usedIDsHeader: some View {
        HStack(spacing: 6) {
            Text(section.title)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if let countText = section.countText {
                Text(countText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(height: CapturePanelLayout.pickerSectionHeaderHeight)
        .padding(.horizontal, 8)
        .background(.regularMaterial)
        .accessibilityAddTraits(.isHeader)
    }

    private var standardHeader: some View {
        HStack(spacing: 6) {
            if section.ordinal > 0 {
                Text("\(section.ordinal)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if section.kind == .note, let icon = noteKindHeaderIcon {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
            }
            Text(section.title)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            if let timeRangeText = section.timeRangeText {
                Text(timeRangeText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if section.isCurrent {
                Text("NOW")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.pink, in: Capsule())
                    .accessibilityLabel("Current Pomodoro")
            }
            if section.showsDoneCapsule {
                Text("Done")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.secondary.opacity(0.15), in: Capsule())
                    .accessibilityLabel("Completed Pomodoro")
            }
            if section.kind == .note, let subtitle = section.subtitle, !subtitle.isEmpty {
                Text("· \(subtitle)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if section.kind != .pomodoro, section.kind != .note,
                section.kind != .noteGotoGroup
            {
                Text("Not in a Pomodoro")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(section.countText ?? "\(section.rows.count) task\(section.rows.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(height: CapturePanelLayout.pickerSectionHeaderHeight)
        .padding(.horizontal, 8)
        .background(.regularMaterial)
        .accessibilityAddTraits(.isHeader)
    }

    /// SF Symbol for a per-note `:` section, from its Inbox/Area/Project subtitle.
    private var noteKindHeaderIcon: String? {
        guard section.kind == .note else {
            return nil
        }
        switch section.subtitle {
        case "Inbox":
            return "tray"
        case "Area":
            return "square.stack"
        case "Project":
            return "folder"
        case "Notebook":
            return "book.closed"
        default:
            return "doc"
        }
    }
}

/// One picker row (34pt, single line): status glyph, rich display text with
/// match highlights, an optional chip in filtered mode, and the locator. A
/// tap selects and inserts. Informational rows render without the button.
@available(macOS 26.0, *)
private struct CapturePickerRowView: View {
    @ObservedObject var model: CapturePanelModel

    @ObservedObject var completion: CaptureCompletionState

    init(
        model: CapturePanelModel,
        row: CapturePickerRow,
        showsChip: Bool = false,
        isInfoRow: Bool = false
    ) {
        self.model = model
        self.completion = model.completion
        self.row = row
        self.showsChip = showsChip
        self.isInfoRow = isInfoRow
    }
    let row: CapturePickerRow
    var showsChip: Bool = false
    /// True for dim 28pt "In use" info rows, which are never selectable.
    var isInfoRow: Bool = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var isSelected: Bool {
        completion.picker?.selectedRowID == row.id
    }

    var body: some View {
        Group {
            if row.isSelectable {
                Button {
                    model.selectPickerRow(id: row.id)
                    CapturePickerUsageDidInsert(source: completion.picker?.source ?? .activeTask)
                    model.acceptPickerRow(id: row.id, submitAfterInsert: false)
                } label: {
                    rowContent
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction {
                    model.acceptPickerRow(id: row.id, submitAfterInsert: false)
                }
            } else {
                rowContent
            }
        }
        .onHover { isHovered = $0 }
        .opacity(row.isHidden ? 0.55 : (isInfoRow || row.isGuarded ? 0.8 : 1.0))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityHint(accessibilityHint)
    }

    private var isDuplicate: Bool { completion.picker?.source == .taskDuplicate }

    private var isBusy: Bool { completion.picker?.busyRowID == row.id }

    private var accessibilityHint: String {
        if isDuplicate { return isBusy ? "Copying" : CaptureTaskDuplicate.actionLine }
        return row.noteGotoDestination == nil ? "" : "Opens in Obsidian"
    }

    @ViewBuilder
    private var rowContent: some View {
        if case .noteGoto(let symbol, let hue) = row.glyph {
            noteGotoRowContent(symbol: symbol, hue: hue)
        } else if case .noteGotoHint = row.glyph {
            noteGotoHintRowContent
        } else {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 16)
                } else {
                    Image(systemName: statusStyle.symbol)
                        .foregroundStyle(statusStyle.color)
                        .frame(width: 16)
                }
                if let agent = row.agent, agent.match != nil {
                    Text(displayRichText)
                        .font(.body)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(1)
                    CapturePickerAgentView(agent: agent, marks: row.marks)
                } else if row.marks.contains(where: \.isDrawable) {
                    TaskTitleMarksRow(
                        marks: row.marks,
                        em: TaskMarksMetrics.defaultEm,
                        gap: TaskMarksMetrics.titleGap
                    ) {
                        Text(displayRichText)
                            .font(.body)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .layoutPriority(1)
                } else {
                    Text(displayRichText)
                        .font(.body)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(1)
                    if let agent = row.agent {
                        CapturePickerAgentView(agent: agent)
                    }
                }
                if showsChip, let chip = row.chipText {
                    // Hidden, Done, Cancelled, and Archived capsules are
                    // context, never a warning.
                    let isQuietChip = CaptureClosedTaskBadge.isQuiet(chip)
                    Text(chip)
                        .font(.caption2)
                        .foregroundStyle(isQuietChip ? Color.secondary : Color.pink)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isQuietChip
                                ? Color.secondary.opacity(0.15)
                                : Color.pink.opacity(0.12),
                            in: Capsule()
                        )
                        .help(row.badgeHelp ?? "")
                }
                if let position = row.positionText {
                    // Where the task sits in the draft, not a state.
                    Text(position)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.secondary.opacity(0.12), in: Capsule())
                }
                if let badge = row.badgeText {
                    Text(badge)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.background.opacity(0.6), in: Capsule())
                        .help(row.badgeHelp ?? "")
                }
                if let scheduled = row.scheduledText {
                    HStack(spacing: 2) {
                        Image(systemName: "calendar")
                        Text(scheduled)
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.secondary.opacity(0.12), in: Capsule())
                }
                Spacer(minLength: 8)
                if completion.picker?.source.isWikilinkTask == true {
                    CapturePickerLinkWidth { locatorText }
                } else {
                    locatorText
                        .frame(maxWidth: 260, alignment: .trailing)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(
                height: isInfoRow
                    ? CapturePanelLayout.pickerInfoRowHeight
                    : CapturePanelLayout.pickerRowHeight
            )
            .padding(.horizontal, 8)
            .padding(.leading, CGFloat(min(row.depth, 2)) * 14)
            .background(rowBackground)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func noteGotoRowContent(symbol: String, hue: PomodoroHomeHue?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(noteGotoHueColor(hue))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(displayRichText)
                        .font(.body)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(1)
                    if let status = row.chipText, !status.isEmpty {
                        Text(status)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.secondary.opacity(0.12), in: Capsule())
                    }
                    if let badge = row.badgeText {
                        Text(badge)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.background.opacity(0.6), in: Capsule())
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 4) {
                    if let detail = row.noteGotoSecondaryText, !detail.isEmpty {
                        Text(detail)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if let path = row.route, !path.isEmpty {
                        if let detail = row.noteGotoSecondaryText, !detail.isEmpty {
                            Text("·")
                        }
                        Text(
                            CapturePickerRichText.displayText(
                                path,
                                segments: [],
                                matches: row.routeMatchRanges
                            )
                        )
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .layoutPriority(1)
                    }
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(
            height: row.noteGotoSecondaryText == nil
                ? CapturePanelLayout.pickerRowHeight : CapturePanelLayout.pickerRowHeight + 8
        )
        .padding(.horizontal, 8)
        .padding(.leading, CGFloat(min(row.depth, 2)) * 14)
        .background(rowBackground)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var noteGotoHintRowContent: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(row.displayText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: CapturePanelLayout.pickerInfoRowHeight)
        .padding(.horizontal, 8)
        .padding(.leading, CGFloat(min(row.depth, 2)) * 14)
    }

    private func noteGotoHueColor(_ hue: PomodoroHomeHue?) -> Color {
        guard let hue else { return .secondary }
        if case .other = hue {
            return .secondary
        }
        return PomodoroHomeColor.color(for: hue, scheme: colorScheme)
    }

    private var statusStyle: (symbol: String, color: Color) {
        switch row.glyph {
        case .task(let status):
            return CaptureEditorPalette.taskStatus(status)
        case .anchor:
            return ("paragraphsign", .secondary)
        case .note:
            return ("book.closed", .secondary)
        case .noteGoto(let symbol, let hue):
            return (symbol, noteGotoHueColor(hue))
        case .noteGotoHint:
            return ("magnifyingglass", .secondary)
        case .newID(let availability):
            switch availability {
            case .available:
                return ("plus.circle.fill", .green)
            case .unchecked:
                return ("plus.circle", .accentColor)
            case .taken:
                return ("exclamationmark.triangle.fill", .orange)
            case .invalid:
                return ("xmark.octagon.fill", .red)
            }
        case .alternativeID:
            return ("plus.circle", .accentColor)
        case .suggestion:
            return ("sparkles", .accentColor)
        }
    }

    private var rowBackground: Color {
        if isSelected {
            return Color.accentColor.opacity(contrast == .increased ? 0.30 : 0.16)
        }
        if isHovered {
            return Color.primary.opacity(contrast == .increased ? 0.12 : 0.06)
        }
        return .clear
    }

    private var displayRichText: AttributedString {
        CapturePickerRichText.displayText(
            row.displayText,
            segments: row.textSegments,
            matches: row.textMatchRanges
        )
    }

    /// The separator between the route and the block ID comes from the picker's
    /// own marker (`:` or `^` or `+`), never a hard-coded `:` — a `^` session
    /// reads `route^id`, a parent-task session reads `route+id`, and a
    /// project-task session reads the bare `:id` / `^id`.
    private var locatorMarker: String {
        if row.positionText != nil, completion.picker?.source.isWikilinkTask != true {
            // `2 · bob ^design`: a draft row inserts `&^design`, not a route.
            // A `((` row inserts `[[bob#^design]]`, so it keeps `#^`.
            return " ^"
        }
        return completion.picker?.source.locatorMarker ?? ":"
    }

    private var locatorText: some View {
        // ID-less rows show `route` plus this session's marker (`:` / `^` /
        // `+`), a plus glyph, and the dim italic suggestion, middle-truncated
        // at 260 pt. The display route is the row locator; the pending route
        // is Bob's exact note path, used only for the ID assignment.
        // The Task Wikilink picker renders the link it will insert: the
        // target in the wikilink target color, `#^` in the delimiter color. A
        // draft task that Bob's edits will name reads like an ID-less row.
        let isWikilink = completion.picker?.source.isWikilinkTask == true
        let routeColor = isWikilink ? CaptureEditorPalette.color(for: .wikilinkTarget) : CaptureEditorPalette.color(for: .route)
        let markerColor = isWikilink ? CaptureEditorPalette.color(for: .wikilinkDelimiter) : .secondary
        let namedByEdits = isWikilink && row.draftSplice != nil
        if row.pendingBlockID != nil || namedByEdits {
            let displayRoute = row.route ?? row.pendingBlockID?.route ?? ""
            let suggestion = namedByEdits ? row.blockID : row.pendingBlockID?.suggestions.first
            return AnyView(HStack(spacing: 2) {
                if !displayRoute.isEmpty {
                    Text(
                        CapturePickerRichText.displayText(
                            displayRoute,
                            segments: [],
                            matches: row.routeMatchRanges
                        )
                    )
                    .foregroundStyle(routeColor)
                    Text(locatorMarker)
                        .foregroundStyle(markerColor)
                }
                Image(systemName: "plus.circle")
                    .foregroundStyle(.secondary)
                Text(CapturePickerRichText.displayText(
                    suggestion ?? "",
                    segments: [],
                    matches: namedByEdits ? row.blockIDMatchRanges : []
                ))
                .foregroundStyle(.secondary)
                .italic()
            }
            .font(.caption.monospaced())
            .lineLimit(1)
            .truncationMode(.middle))
        }
        return AnyView(HStack(spacing: 0) {
            if let route = row.route {
                Text(CapturePickerRichText.displayText(
                    route,
                    segments: [],
                    matches: row.routeMatchRanges
                ))
                .foregroundStyle(routeColor)
            }
            if row.blockID != nil {
                Text(locatorMarker)
                    .foregroundStyle(markerColor)
            }
            if let blockID = row.blockID {
                Text(CapturePickerRichText.displayText(
                    blockID,
                    segments: [],
                    matches: row.blockIDMatchRanges
                ))
                .foregroundStyle(CaptureEditorPalette.color(for: .blockID))
            }
        }
        .font(.caption.monospaced())
        .lineLimit(1)
        .truncationMode(.middle))
    }
}

/// Keeps the link on a `((` row readable beside a long title. The title has
/// layout priority, so without a floor it squeezes the link to a sliver.
@available(macOS 26.0, *)
struct CapturePickerLinkWidth: Layout {
    static let floor: CGFloat = 160
    static let ceiling: CGFloat = 260

    /// The proposed width, but never wider than the link itself and never
    /// below the floor while the link needs it.
    static func width(natural: CGFloat, proposed: CGFloat?) -> CGFloat {
        let most = min(natural, ceiling)
        return min(max(proposed ?? most, floor), most)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let link = subviews.first else {
            return .zero
        }
        let width = Self.width(
            natural: link.sizeThatFits(.unspecified).width, proposed: proposal.width)
        let height = link.sizeThatFits(ProposedViewSize(width: width, height: proposal.height)).height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        subviews.first?.place(
            at: CGPoint(x: bounds.maxX, y: bounds.midY),
            anchor: .trailing,
            proposal: ProposedViewSize(bounds.size)
        )
    }
}

/// Detail strip (80pt) for the selected row: full text wrapped to two lines,
/// a metadata line, and the insert hint. With no selection it shows the
/// empty-state guidance.
@available(macOS 26.0, *)
private struct CapturePickerDetailStrip: View {
    @ObservedObject var model: CapturePanelModel

    @ObservedObject var completion: CaptureCompletionState

    init(model: CapturePanelModel) {
        self.model = model
        self.completion = model.completion
    }

    private var source: CapturePickerSource {
        completion.picker?.source ?? .activeTask
    }

    /// Whether an insert already happened for this source. Read from the
    /// source's own defaults key (written by `CapturePickerUsageDidInsert`),
    /// so the `^` and Block ID teaching lines track first use independently.
    private var pickerWasUsed: Bool {
        UserDefaults.standard.bool(forKey: source.pickerUsedDefaultsKey)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if source == .taskDuplicate, let refusal = completion.picker?.duplicateRefusal {
                // Bob's reason must never truncate behind the metadata.
                if let row = model.selectedPickerRow {
                    Text(detailRichText(for: row))
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Label(refusal, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
            } else if let row = model.selectedPickerRow {
                Text(detailRichText(for: row))
                    .font(.callout)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if source.isWikilinkTask, row.positionText != nil {
                    // Return can change a second line too, so what it names
                    // must never truncate behind the metadata, and neither
                    // must Bob's reason on a disabled row. The task text
                    // gives up its second line first.
                    Group {
                        metadataText(for: row)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        insertionText(for: row)
                            .lineLimit(2)
                    }
                    .font(.caption)
                    .layoutPriority(1)
                } else {
                    HStack(spacing: 4) {
                        metadataText(for: row)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        insertionText(for: row)
                            .font(.caption)
                            .lineLimit(1)
                    }
                }
                if source == .taskLink, let pull = pullForwardLine(for: row) {
                    Text(pull)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if pickerWasUsed, let teaching = teachingLine(for: source) {
                    Text(teaching)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else if let emptyState = completion.pickerPresentation?.emptyState {
                Text(emptyState.title)
                    .font(.callout.weight(.semibold))
                Text(emptyState.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    private func detailRichText(for row: CapturePickerRow) -> AttributedString {
        var text = CapturePickerRichText.displayText(
            row.displayText,
            segments: row.textSegments,
            matches: row.textMatchRanges
        )
        let hasAgentMark = row.marks.contains { $0.kind == .agent && $0.isDrawable }
        if !hasAgentMark, row.agent?.match == nil, let label = row.agent?.label {
            var link = AttributedString(" \(label)")
            link.foregroundColor = .accentColor
            text += link
        }
        return text
    }

    private func metadataText(for row: CapturePickerRow) -> Text {
        let (label, icon) = noteLabel(for: row.detail.route)
        var result = Text("")
        var hasContent = false
        if let match = row.agent?.match {
            // First, so a long note or section never cuts it off.
            result = Text(
                AttributedString("🤖 ")
                    + CapturePickerRichText.displayText(
                        match.id, segments: [], matches: match.ranges))
            hasContent = true
        }
        if !row.detail.statusText.isEmpty {
            if hasContent {
                result = result + Text(" · ")
            }
            result = result + Text(row.detail.statusText)
            hasContent = true
        }
        if !label.isEmpty {
            if hasContent {
                result = result + Text(" · ")
            }
            result = result + Text(Image(systemName: icon)) + Text(" \(label)")
            hasContent = true
        }
        if let section = row.detail.section, !section.isEmpty {
            result = result + Text(" › \(section)")
            hasContent = true
        }
        if !row.detail.summary.isEmpty {
            if hasContent {
                result = result + Text(" · ")
            }
            result = result + Text(row.detail.summary)
        }
        return result
    }

    /// Note kind icon plus label from the capture-targets cache, falling back
    /// to `route.md` with a generic icon.
    private func noteLabel(for route: String?) -> (label: String, icon: String) {
        guard let route, !route.isEmpty else {
            return ("", "doc")
        }
        if let target = model.targetCacheSnapshot.targets?.targets.first(where: { $0.route == route }) {
            return (target.label, noteKindIcon(for: target.kind))
        }
        return ("\(route).md", "doc")
    }

    private func noteKindIcon(for kind: String) -> String {
        switch kind {
        case "inbox":
            return "tray"
        case "area":
            return "square.stack"
        case "project":
            return "folder"
        case "notebook":
            return "book.closed"
        default:
            return "doc"
        }
    }

    /// Follow-up keystrokes taught after the first insert, per source. A `:`
    /// ID takes `#name` or `=`; a `^` ID takes `@` for a project note (with
    /// `@#name` picking its Pomodoro). Project notes and project-task IDs
    /// need no follow-up. The Block ID lines live on `BlockIDPickerContext`.
    private func teachingLine(for source: CapturePickerSource) -> String? {
        switch source {
        case .activeTask:
            return "Then type #name, = to start, or =x to close"
        case .taskLink:
            // The panel phase owns the task-link teaching line.
            return nil
        case .taskGoto:
            return "Pick a task to open it in Obsidian — nothing is written"
        case .taskDuplicate:
            return "⌘Z takes the whole copy back out"
        case .noteGoto:
            return "Pick a note to open it in Obsidian — nothing is written"
        case .dependency, .blockedTask, .linksTo, .linkedFrom:
            // The detail strip teaches the direction-specific insertion token.
            return nil
        case .taskComplete:
            return nil
        case .wikilinkTask(_):
            return nil
        case .blockID(let context):
            return context.teachingLine
        case .parentTask:
            return nil
        case .projectTaskMove:
            return nil
        }
    }

    private func insertionText(for row: CapturePickerRow) -> Text {
        if source == .taskGoto {
            let line = row.taskGotoDestination?.actionLine ?? "Task location unavailable"
            return Text(line).foregroundColor(.secondary)
        }
        if source == .taskDuplicate {
            if completion.picker?.busyRowID == row.id {
                return Text("Copying…").foregroundColor(.secondary)
            }
            let line =
                row.taskGotoDestination == nil
                ? "Task location unavailable" : CaptureTaskDuplicate.actionLine
            return Text("\(Image(systemName: source.chipIcon)) \(line)")
                .foregroundColor(.secondary)
        }
        // A block-ID Go To browse row lands read-only like a Go To row; Tab
        // (not Return) is the path that inserts, so the strip names opening.
        if case .blockID = source, let destination = row.taskGotoDestination {
            return Text(destination.actionLine).foregroundColor(.secondary)
        }
        if source == .noteGoto {
            let line = model.pickerActionLine(for: row) ?? "Note location unavailable"
            return Text(line).foregroundColor(.secondary)
        }
        if source == .taskLink {
            if let insertion = row.insertion {
                return Text("↩ inserts \(insertion) · ⇧↩ adds = to start it")
                    .foregroundColor(.secondary)
            }
            if let pending = row.pendingBlockID {
                if let first = pending.suggestions.first {
                    return Text("↩ adds ^\(first) to \(pending.route).md, then inserts @\(pending.route):\(first)")
                        .foregroundColor(.secondary)
                }
                return Text("↩ names this task, then inserts its link")
                    .foregroundColor(.secondary)
            }
        }
        if source == .taskComplete {
            return Text(TaskCompletePickerIndex.actionLine(for: row)).foregroundColor(.secondary)
        }
        if source.isWikilinkTask {
            // Identified action line renders link-colored like the editor's
            // wikilink spans; guarded and ID-less rows keep the secondary
            // detail copy from Bob.
            if row.insertion != nil {
                return Text(WikilinkTaskPickerIndex.actionLine(for: row)).foregroundColor(
                    CaptureEditorPalette.color(for: .wikilinkTarget)
                )
            }
            return Text(WikilinkTaskPickerIndex.actionLine(for: row)).foregroundColor(.secondary)
        }
        if source.isRelationshipModifier,
           let actionLine = model.pickerActionLine(for: row)
        {
            return Text(actionLine).foregroundColor(.secondary)
        }
        if case .parentTask = source,
           let actionLine = model.pickerActionLine(for: row)
        {
            return Text(actionLine).foregroundColor(.secondary)
        }
        if case .projectTaskMove = source,
           let actionLine = model.pickerActionLine(for: row)
        {
            return Text(actionLine).foregroundColor(.secondary)
        }
        return Text("\(Text("↩ inserts ").foregroundStyle(.secondary))\(Text(row.detail.insertionPrefix).foregroundStyle(.primary))\(locatorInsertionText(for: row))")
    }

    private func pullForwardLine(for row: CapturePickerRow) -> String? {
        guard row.pullsForward, let scheduled = row.scheduledText else {
            return nil
        }
        return "Scheduled \(scheduled) — linking pulls it forward"
    }

    /// The `↩ inserts …` locator mirrors the row locator: the route (absent
    /// for project-task rows), then the session's own marker, then the ID.
    /// The Task Wikilink picker renders the link it will insert: the target
    /// in the wikilink target color, `#^` in the delimiter color, and the
    /// block ID in the block-ID color.
    private func locatorInsertionText(for row: CapturePickerRow) -> Text {
        if source.isWikilinkTask {
            var targetPart = Text("")
            if let route = row.route {
                targetPart = Text(route).foregroundStyle(CaptureEditorPalette.color(for: .wikilinkTarget))
            }
            var markerPart = Text("")
            if row.blockID != nil {
                markerPart = Text("#^").foregroundStyle(CaptureEditorPalette.color(for: .wikilinkDelimiter))
            }
            var blockPart = Text("")
            if let blockID = row.blockID {
                blockPart = Text(blockID).foregroundStyle(CaptureEditorPalette.color(for: .blockID))
            }
            var idPart = Text("")
            if row.route == nil, row.blockID == nil {
                idPart = Text(row.id).foregroundStyle(.primary)
            }
            return Text("\(targetPart)\(markerPart)\(blockPart)\(idPart)")
        }
        let marker = source.locatorMarker
        var routePart = Text("")
        if let route = row.route {
            routePart = Text(route).foregroundStyle(CaptureEditorPalette.color(for: .route))
        }
        var markerPart = Text("")
        if row.blockID != nil {
            markerPart = Text(marker).foregroundStyle(.secondary)
        }
        var blockPart = Text("")
        if let blockID = row.blockID {
            blockPart = Text(blockID).foregroundStyle(CaptureEditorPalette.color(for: .blockID))
        }
        var idPart = Text("")
        if row.route == nil, row.blockID == nil {
            idPart = Text(row.id).foregroundStyle(.primary)
        }
        return Text("\(routePart)\(markerPart)\(blockPart)\(idPart)")
    }
}

/// Empty states: no active tasks, or no matches for the current filter.
/// A scope-miss message renders its toggle half as a focus-safe button that
/// never leaves the filter field.
@available(macOS 26.0, *)
private struct CapturePickerEmptyStateView: View {
    let emptyState: CapturePickerEmptyState
    var onToggleClosedScope: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 4) {
            Text(emptyState.title)
                .font(.headline)
            if let onToggleClosedScope, emptyState.offersClosedScopeToggle {
                Button(action: onToggleClosedScope) {
                    Text(emptyState.message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityHint("Toggles the task scope")
            } else {
                Text(emptyState.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(emptyState.title). \(emptyState.message)")
    }
}

/// Compact capsule button shown instead of the picker: after a two-stage
/// Escape cancel, after a caret-only move into a picker's token, or while
/// auto-open is suppressed for the token. Label and icon come from the
/// chip's source.
@available(macOS 26.0, *)
struct CapturePickerChip: View {
    @ObservedObject var model: CapturePanelModel

    @ObservedObject var completion: CaptureCompletionState

    init(model: CapturePanelModel) {
        self.model = model
        self.completion = model.completion
    }

    private var source: CapturePickerSource {
        completion.pickerChip?.source ?? .activeTask
    }

    var body: some View {
        Button {
            model.openPickerFromChip()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: source.chipIcon)
                Text(source.chipLabel)
                Text("⇥")
                    .font(.caption.monospaced())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .help(source.chipHelp)
        .accessibilityLabel(source.chipAccessibilityLabel)
        .accessibilityHint(source.chipAccessibilityHint)
    }
}

/// Footer key hints shown while the picker is open, at the same footer height
/// path so panel metrics keep working. Items come from the open source.
@available(macOS 26.0, *)
struct CapturePickerKeyHints: View {
    var source: CapturePickerSource = .activeTask
    var showOperatorHint = false
    var includesClosedTasks = false
    var includesArchivedNotes = false
    var onToggleClosedScope: (() -> Void)? = nil

    /// Keycap plus action pairs, in display order. Kept static so tests can
    /// assert the documented keyboard contract without rendering.
    static func items(
        for source: CapturePickerSource,
        includesClosedTasks: Bool = false,
        includesArchivedNotes: Bool = false
    ) -> [(keys: String, action: String)] {
        source.keyHintItems(
            includesClosedTasks: includesClosedTasks,
            includesArchivedNotes: includesArchivedNotes
        )
    }

    private var hintVariants: [[(keys: String, action: String)]] {
        source.keyHintVariants(
            includesClosedTasks: includesClosedTasks,
            includesArchivedNotes: includesArchivedNotes
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    hintRow(items: hintVariants[0])
                    if hintVariants.count > 1 {
                        hintRow(items: hintVariants[1])
                    }
                }
                Spacer(minLength: 12)
            }
            if showOperatorHint, let hint = source.operatorContinuationHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            source.keyHintsAccessibilityLabel(
                includesClosedTasks: includesClosedTasks,
                includesArchivedNotes: includesArchivedNotes
            )
        )
    }

    private func hintRow(items: [(keys: String, action: String)]) -> some View {
        HStack(spacing: 12) {
            ForEach(0..<items.count, id: \.self) { index in
                let item = items[index]
                if item.keys == "⌘X", let onToggleClosedScope {
                    Button(action: onToggleClosedScope) {
                        HStack(spacing: 4) {
                            CaptureKeycap(keys: item.keys)
                            Text(item.action)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityHint("Toggles the task scope")
                } else {
                    HStack(spacing: 4) {
                        CaptureKeycap(keys: item.keys)
                        Text(item.action)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// Records a view-driven insert so the detail strip can teach follow-up
/// keystrokes after the first use.
@available(macOS 26.0, *)
private func CapturePickerUsageDidInsert(source: CapturePickerSource) {
    UserDefaults.standard.set(true, forKey: source.pickerUsedDefaultsKey)
}
