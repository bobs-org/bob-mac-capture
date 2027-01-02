import AppKit
import CaptureCore
import Combine
import SwiftUI

enum CapturePanelLayout {
    static let rootPadding: CGFloat = 18
    static let titlebarDragInset: CGFloat = 28
    static let sectionSpacing: CGFloat = 12
    static let titleGlyphPointSize: CGFloat = 14
    static let titleFontSize: CGFloat = 11
    static let titleLabelFontSize: CGFloat = 9.5
    static let titleGlyphSpacing: CGFloat = 5
    static let titleLabelSpacing: CGFloat = 3
    /// The capacity gauge at the right end of the title bar.
    static let titleGaugeHeight: CGFloat = 20
    static let titleGaugePadding: CGFloat = 9
    static let titleGaugeSpacing: CGFloat = 6
    static let titleGaugeFontSize: CGFloat = 12
    static let titleGaugeLabelFontSize: CGFloat = 8.5
    static let titleGaugeLabelTracking: CGFloat = 0.5
    static let titleNoteFontSize: CGFloat = 10.5
    static let titleNoteSpacing: CGFloat = 7
    /// A wider note loses the machine's name, which leaves the version more room at
    /// `panelMinimumContentWidth`.
    static let titleNoteMaximumWidth: CGFloat = 120

    static let panelInitialContentWidth: CGFloat = 760
    static let panelMinimumContentWidth: CGFloat = 620

    static let editorContentPadding: CGFloat = 10
    /// AppKit's default `NSTextContainer.lineFragmentPadding`, which SwiftUI's
    /// `TextEditor` keeps on its backing `NSTextView`: glyphs sit this far inside
    /// each side of the editor's text container.
    static let editorLineFragmentPadding: CGFloat = 5
    /// Trailing width SwiftUI's `TextEditor` keeps off the backing `NSTextView`
    /// relative to the padded editor frame. CI measured 704 − 687 at the default
    /// panel and 564 − 547 at the minimum panel. The sizer must wrap this
    /// narrower width: a line that fits a 694-pt sizer wraps in the 687-pt
    /// NSTextView and the box stays one line high.
    static let editorTextViewGutterWidth: CGFloat = 17
    static let editorLineHeight: CGFloat = 22

    /// Width at which the editor's `NSTextView` wraps a line, for an editor
    /// `editorWidth` points wide. The hidden sizing text must wrap here too: if it
    /// wraps wider, a line that just fits the sizer soft-wraps in the editor and
    /// the box clips one line.
    static func editorTextWrapWidth(editorWidth: CGFloat) -> CGFloat {
        max(
            1,
            editorWidth
                - (editorContentPadding + editorLineFragmentPadding) * 2
                - editorTextViewGutterWidth
        )
    }
    static let completionVisibleRows = 5
    static let completionRowHeight: CGFloat = 48
    static let completionViewportHeight = completionRowHeight * CGFloat(completionVisibleRows) + 12
    /// Wide enough for a label, its inverse, and both effect badges on one
    /// line, and inside the panel's minimum content width.
    static let relationLabelCardWidth: CGFloat = 520
    /// Pinned "Next time" row at the foot of the completion list or picker.
    static let aliasTipRowHeight: CGFloat = 24
    static let aliasTipHairlineHeight: CGFloat = 1
    static let aliasTipHostHeight = aliasTipRowHeight + aliasTipHairlineHeight
    static let taskTypeVisibleRows = 8
    static let taskTypeRowHeight: CGFloat = 30
    static let taskTypeHeaderHeight: CGFloat = 22
    static let taskTypeFooterHeight: CGFloat = 28
    static func taskTypeViewportHeight(rowCount: Int) -> CGFloat {
        let rows = min(max(rowCount, 1), taskTypeVisibleRows)
        return 12 + taskTypeHeaderHeight + CGFloat(rows) * taskTypeRowHeight + taskTypeFooterHeight
    }
    static let saseVisibleRows = 8
    static let saseRowHeight: CGFloat = 28
    static let saseFooterHeight: CGFloat = 24
    static let saseDocumentationLines = 6
    /// The rows scroll here. Documentation and the footer stay below them.
    static func saseRowsViewportHeight(rowCount: Int) -> CGFloat {
        CGFloat(min(max(rowCount, 1), saseVisibleRows)) * saseRowHeight + 8
    }
    /// Room for the tallest menu: eight rows, six lines of documentation, footer.
    static let saseViewportHeight =
        saseRowsViewportHeight(rowCount: saseVisibleRows)
        + CGFloat(saseDocumentationLines) * 16 + 14 + saseFooterHeight + 2
    /// `%o:` TAGS menu metrics: Bob-portable policy in
    /// `CaptureTaskTagMenuLayout` (pinned header and footer, a row viewport
    /// that scrolls past six compact rows).
    static let taskTagRowHeight = CGFloat(CaptureTaskTagMenuLayout.rowHeight)
    static let taskTagRowSpacing = CGFloat(CaptureTaskTagMenuLayout.rowSpacing)
    static let taskTagHeaderHeight = CGFloat(CaptureTaskTagMenuLayout.headerHeight)
    static let taskTagFooterHeight = CGFloat(CaptureTaskTagMenuLayout.footerHeight)
    static let taskTagVerticalPadding = CGFloat(CaptureTaskTagMenuLayout.verticalPadding)
    static func taskTagRowsViewportHeight(rowCount: Int) -> CGFloat {
        CGFloat(CaptureTaskTagMenuLayout.rowsViewportHeight(rowCount: rowCount))
    }
    static func taskTagViewportHeight(rowCount: Int) -> CGFloat {
        CGFloat(CaptureTaskTagMenuLayout.viewportHeight(rowCount: rowCount))
    }
    static let placeMenuVisibleRows = 8
    static let placeMenuRowHeight: CGFloat = 28
    static let placeMenuHeaderHeight: CGFloat = 22
    static let placeMenuGroupHeaderHeight: CGFloat = 20
    static let placeMenuFooterHeight: CGFloat = 28
    static func placeMenuViewportHeight(
        rowCount: Int,
        groupHeaderCount: Int,
        showsEmptyHint: Bool
    ) -> CGFloat {
        let showingEmptyHint = showsEmptyHint && rowCount == 0
        let rows = showingEmptyHint ? 1 : min(max(rowCount, 1), placeMenuVisibleRows)
        let rowHeight = showingEmptyHint ? completionRowHeight : placeMenuRowHeight
        return 12 + placeMenuHeaderHeight + CGFloat(groupHeaderCount) * placeMenuGroupHeaderHeight
            + CGFloat(rows) * rowHeight + placeMenuFooterHeight
    }
    /// Directive (`%`) menu metrics. A directive row carries a token/name line,
    /// a summary line, and a detail line, so rows are taller than the generic
    /// five-row viewport assumes.
    static let directiveRowHeight: CGFloat = 60
    static let directiveTitleHeight: CGFloat = 22
    static let directiveGroupHeaderHeight: CGFloat = 20
    static let directiveListPadding: CGFloat = 12
    static let directiveFooterHeight: CGFloat = 28
    static let directiveRowSpacing: CGFloat = 2
    static let stashVisibleRows = 5
    static let stashListPadding: CGFloat = 6
    static let stashRowSpacing: CGFloat = 2
    static let stashRowContentMinimumHeight: CGFloat = 50
    static let stashRowHorizontalPadding: CGFloat = 8
    static let stashRowVerticalPadding: CGFloat = 6
    static let stashRowHeight = stashRowContentMinimumHeight + stashRowVerticalPadding * 2
    static let stashViewportHeight = stashListPadding * 2
        + stashRowHeight * CGFloat(stashVisibleRows)
        + stashRowSpacing * CGFloat(stashVisibleRows - 1)
    static let stashPickerContentSpacing: CGFloat = 4
    static let stashPickerPadding: CGFloat = 6
    static let stashClearButtonKeyWidth: CGFloat = 58
    static let stashClearButtonKeyHeight: CGFloat = 22
    static let stashClearButtonHorizontalPadding: CGFloat = 8
    static let stashClearButtonVerticalPadding: CGFloat = 5
    static let stashClearButtonHeight = stashClearButtonKeyHeight + stashClearButtonVerticalPadding * 2
    /// Template rows show a parent line, optional child, and metadata, so they
    /// are taller than stash rows. Five visible rows, then scroll.
    static let templateShelfRowContentMinimumHeight: CGFloat = 72
    static let templateShelfRowHeight = templateShelfRowContentMinimumHeight + stashRowVerticalPadding * 2
    static let templateShelfViewportHeight = stashListPadding * 2
        + templateShelfRowHeight * CGFloat(stashVisibleRows)
        + stashRowSpacing * CGFloat(stashVisibleRows - 1)
    static let templateShelfGroupHeaderHeight: CGFloat = 20
    /// A named template has a title line and one line for each task.
    static let templateShelfNamedTitleHeight: CGFloat = 22
    static let templateShelfNamedLineHeight: CGFloat = 18
    static func templateShelfNamedRowHeight(lineCount: Int) -> CGFloat {
        templateShelfNamedTitleHeight + templateShelfNamedLineHeight * CGFloat(lineCount)
            + stashRowVerticalPadding * 2
    }
    static let templateShelfHintKeyHeight: CGFloat = 22
    static let templateShelfSlotDotSize: CGFloat = 7
    /// Floor for the live-preview card. The pane always takes its natural height;
    /// this only keeps a tiny preview or the first-session spinner from collapsing.
    static let previewMinimumHeight: CGFloat = 92

    /// First-frame fallback used only until SwiftUI reports rendered editor/footer
    /// metrics. The steady-state panel size is always measured, not inferred.
    static let panelFallbackContentHeight: CGFloat = 160

    /// Hard floor guarding only against a degenerate measurement; deliberately below the
    /// real compact height so a correct measurement is never inflated.
    static let panelMinimumContentHeight: CGFloat = 96
    /// Fallback content-height ceiling used only when no screen is known (headless
    /// tests, a panel that has not yet been placed). A live panel on a real screen is
    /// limited solely by that screen's visible frame minus `panelScreenMargin`.
    static let panelMaximumContentHeight: CGFloat = 720
    static let panelScreenMargin: CGFloat = 24
    /// Minimum height reserved for the auxiliary region (completion, destination,
    /// preview, error) when the editor budget binds. Roughly a two-line destination
    /// summary plus spacing; a shorter auxiliary never over-reserves, and the stash
    /// picker keeps its own `minimumVisibleHeight` floor.
    static let auxiliaryReservedHeight: CGFloat = 88

    static let panelInitialContentSize = CGSize(
        width: panelInitialContentWidth,
        height: panelFallbackContentHeight
    )
    static let panelMinimumContentSize = CGSize(width: panelMinimumContentWidth, height: panelMinimumContentHeight)
}

@available(macOS 26.0, *)
struct CaptureNotePullPreviewCard: View {
    let presentation: CaptureNotePullPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .foregroundStyle(CaptureEditorPalette.checkboxSymbolColor("*"))
                    .accessibilityHidden(true)
                Text(presentation.title)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                    .lineLimit(1)
                Text(presentation.tag)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            ForEach(Array(presentation.rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(row.number))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 14, alignment: .trailing)
                    TaskTitleMarksRow(marks: row.marks) {
                        Text(row.text)
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(row.lane)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                        .fixedSize()
                    if let destination = row.destination {
                        CapturePullInDestinationCapsule(text: destination, isEffective: false)
                            .fixedSize()
                    }
                }
            }
            if presentation.moreCount > 0 {
                Text("+\(presentation.moreCount) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let foldLine = presentation.foldLine {
                Text(foldLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(presentation.hintText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.previewAccessibilitySummary)
    }
}

@available(macOS 26.0, *)
struct CaptureNotePullEmptyCard: View {
    let presentation: CaptureNotePullEmptyPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(presentation.title, systemImage: "tray.and.arrow.down.fill")
                .font(.system(.callout, design: .monospaced))
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            if let foldLine = presentation.foldLine {
                Text(foldLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.accessibilitySummary)
    }
}

struct CaptureEditorHeightPolicy: Equatable {
    var lineHeight: CGFloat = CapturePanelLayout.editorLineHeight
    var verticalPadding: CGFloat = CapturePanelLayout.editorContentPadding * 2
    /// Injected ceiling. `nil` means unbounded; `CapturePanelView` always supplies a
    /// screen-derived (or no-screen fallback) budget so the live editor is never
    /// unbounded.
    var maximumHeight: CGFloat? = nil
    var displayScale: CGFloat = 1

    var minimumHeight: CGFloat {
        roundedToPixel(lineHeight + verticalPadding)
    }

    func resolvedHeight(forMeasuredTextHeight measuredTextHeight: CGFloat) -> CGFloat {
        let measuredHeight = max(measuredTextHeight, lineHeight)
        let unclampedHeight = measuredHeight + verticalPadding
        let floored = max(unclampedHeight, minimumHeight)
        let rounded = roundedToPixel(floored)
        guard let maximumHeight else {
            return rounded
        }
        // Never clamp below the one-line minimum, even if the injected ceiling is
        // smaller than that minimum (a degenerate short-screen budget).
        let ceiling = max(maximumHeight, minimumHeight)
        return min(rounded, ceiling)
    }

    private func roundedToPixel(_ value: CGFloat) -> CGFloat {
        let scale = max(displayScale, 1)
        return (value * scale).rounded(.up) / scale
    }
}

struct CapturePanelContentMetrics: Equatable {
    var idealContentHeight: CGFloat
    var minimumVisibleContentHeight: CGFloat

    var isValid: Bool {
        idealContentHeight.isFinite
            && minimumVisibleContentHeight.isFinite
            && idealContentHeight > 1
            && minimumVisibleContentHeight > 1
    }
}

struct CapturePanelAuxiliaryHeight: Equatable {
    var idealHeight: CGFloat
    var minimumVisibleHeight: CGFloat

    static func overflow(idealHeight: CGFloat) -> Self {
        Self(idealHeight: idealHeight, minimumVisibleHeight: 0)
    }
}

struct CanceledDraftStashPickerHeightPolicy: Equatable {
    var entryCount: Int
    var visibleRowLimit: Int = CapturePanelLayout.stashVisibleRows
    var displayScale: CGFloat = 1

    var visibleRowCount: Int {
        min(max(entryCount, 0), max(visibleRowLimit, 0))
    }

    var rowViewportHeight: CGFloat {
        let rows = visibleRowCount
        let rowHeight = CapturePanelLayout.stashRowHeight * CGFloat(rows)
        let spacingHeight = CapturePanelLayout.stashRowSpacing * CGFloat(max(rows - 1, 0))
        return roundedToPixel(CapturePanelLayout.stashListPadding * 2 + rowHeight + spacingHeight)
    }

    var actionChromeHeight: CGFloat {
        roundedToPixel(
            CapturePanelLayout.stashPickerPadding * 2
                + CapturePanelLayout.stashPickerContentSpacing
                + CapturePanelLayout.stashClearButtonHeight
        )
    }

    var idealHeight: CGFloat {
        roundedToPixel(rowViewportHeight + actionChromeHeight)
    }

    var minimumVisibleHeight: CGFloat {
        actionChromeHeight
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

struct SavedTemplateShelfPickerHeightPolicy: Equatable {
    /// How many task lines each named template shows.
    var namedLineCounts: [Int] = []
    var recentCount: Int
    var displayScale: CGFloat = 1

    /// Tall enough for every row, up to five recent ones. Then it scrolls.
    var rowViewportHeight: CGFloat {
        var heights: [CGFloat] = []
        if !namedLineCounts.isEmpty {
            heights.append(CapturePanelLayout.templateShelfGroupHeaderHeight)
            heights += namedLineCounts.map(CapturePanelLayout.templateShelfNamedRowHeight)
        }
        if recentCount > 0 {
            heights.append(CapturePanelLayout.templateShelfGroupHeaderHeight)
            heights += Array(
                repeating: CapturePanelLayout.templateShelfRowHeight, count: recentCount)
        }
        let content =
            CapturePanelLayout.stashListPadding * 2 + heights.reduce(0, +)
            + CapturePanelLayout.stashRowSpacing * CGFloat(max(heights.count - 1, 0))
        return roundedToPixel(min(content, CapturePanelLayout.templateShelfViewportHeight))
    }

    var actionChromeHeight: CGFloat {
        roundedToPixel(
            CapturePanelLayout.stashPickerPadding * 2
                + CapturePanelLayout.stashPickerContentSpacing
                + CapturePanelLayout.stashClearButtonHeight
        )
    }

    var idealHeight: CGFloat {
        roundedToPixel(rowViewportHeight + actionChromeHeight)
    }

    var minimumVisibleHeight: CGFloat {
        actionChromeHeight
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

/// Pure, unit-testable height policy for the `%` directive (CAPTURE AS) menu.
/// Bob authors every row; this policy only sizes the viewport so the whole
/// menu fits. The list frame stays a `maxHeight`, so a short menu stays
/// short and a tall menu caps at the screen ceiling and scrolls.
struct CaptureDirectiveMenuHeightPolicy: Equatable {
    var rowCount: Int
    var headerCount: Int
    /// Pixel-rounded measured height of the menu's scroll content (title,
    /// group headers, every row, footer, and padding). Nil until SwiftUI
    /// reports a measurement; the row-count estimate covers first frame.
    var measuredContentHeight: CGFloat?
    var availableScreenHeight: CGFloat?
    var editorHeight: CGFloat
    var footerHeight: CGFloat
    var safeAreaTopInset: CGFloat = 0
    var displayScale: CGFloat = 1
    /// The alias tip is hosted inside the directive menu and shares its
    /// screen-derived viewport ceiling.
    var tipHeight: CGFloat = 0

    /// First-frame estimate until a measurement lands. Uses the named
    /// directive-row constant plus the existing header/padding values so
    /// the first frame does not open at the legacy 252 pt and then jump.
    static func estimatedContentHeight(rowCount: Int, headerCount: Int) -> CGFloat {
        let rows = CGFloat(max(rowCount, 0)) * CapturePanelLayout.directiveRowHeight
        let headers =
            CGFloat(max(headerCount, 0)) * CapturePanelLayout.directiveGroupHeaderHeight
        let gaps =
            CGFloat(max(rowCount + headerCount, 0)) * CapturePanelLayout.directiveRowSpacing
        return CapturePanelLayout.directiveListPadding
            + CapturePanelLayout.directiveTitleHeight + headers + rows + gaps
            + CapturePanelLayout.directiveFooterHeight
    }

    var estimatedContentHeight: CGFloat {
        Self.estimatedContentHeight(rowCount: rowCount, headerCount: headerCount)
    }

    var naturalHeight: CGFloat {
        if let measured = measuredContentHeight,
            measured.isFinite,
            measured > 0
        {
            return measured
        }
        return estimatedContentHeight
    }

    /// Screen-derived ceiling: the menu, the measured editor, and the
    /// panel chrome must fit the screen. Never below the legacy viewport,
    /// so other menus' sizing is untouched. Without a known screen
    /// (headless tests, a panel not yet placed), the panel maximum stands
    /// in for the screen height.
    var ceilingHeight: CGFloat {
        let room = CapturePanelContentHeightPolicy(
            safeAreaTopInset: safeAreaTopInset,
            displayScale: displayScale
        ).auxiliaryRoom(
            availableScreenHeight: availableScreenHeight,
            editorHeight: editorHeight,
            footerHeight: footerHeight
        )
        return max(CapturePanelLayout.completionViewportHeight, room)
    }

    /// A short menu stays short (a one-row Stage-2 menu never grows to the
    /// legacy viewport); a tall menu caps at the ceiling and scrolls.
    var viewportHeight: CGFloat {
        let scale = max(displayScale, 1)
        let requestedHeight = naturalHeight + max(0, tipHeight)
        return (min(requestedHeight, ceilingHeight) * scale).rounded(.up) / scale
    }
}

/// How tall the relation card's label list may grow. Five two-line rows fit an
/// ordinary screen. On a short one the list gives up height, so the card's
/// field and keys stay on screen.
struct RelationLabelListHeightPolicy: Equatable {
    static let rowSpacing: CGFloat = 1
    static let padding: CGFloat = 3
    /// The list of one-line rows an older Bob still gets.
    static let oneLineViewportHeight: CGFloat = 156

    var hasTwoLineRows: Bool
    /// Room for the whole card, from the screen, editor, and footer.
    var cardRoom: CGFloat
    /// Measured height of the card without its list. Nil until it lands.
    var cardChromeHeight: CGFloat?

    var maximumHeight: CGFloat {
        let preferred =
            hasTwoLineRows
            ? CapturePanelLayout.completionViewportHeight : Self.oneLineViewportHeight
        guard let cardChromeHeight, cardChromeHeight > 0 else {
            return preferred
        }
        let oneRow = CapturePanelLayout.completionRowHeight + 2 * Self.padding
        return min(preferred, max(oneRow, cardRoom - cardChromeHeight))
    }
}

/// Which auxiliary section owns the initial reveal when completion or error
/// state changes. This policy is deliberately independent of SwiftUI so its
/// priority and anchors can be unit tested.
struct CaptureAuxiliaryRevealPolicy: Equatable {
    enum Target: Equatable {
        case completionTop
        case errorCenter
    }

    var completionVisible: Bool
    var taskIDPromptVisible: Bool
    var relationLabelPromptVisible: Bool
    var pomodoroNamePromptVisible: Bool
    var errorPresent: Bool

    var target: Target? {
        let promptShowingInPlaceOfCompletion =
            taskIDPromptVisible
            || relationLabelPromptVisible
            || pomodoroNamePromptVisible
        if completionVisible && !promptShowingInPlaceOfCompletion {
            return .completionTop
        }
        if errorPresent {
            return .errorCenter
        }
        return nil
    }
}

struct CapturePanelContentHeightPolicy: Equatable {
    var titlebarDragInset: CGFloat = CapturePanelLayout.titlebarDragInset
    var rootPadding: CGFloat = CapturePanelLayout.rootPadding
    var sectionSpacing: CGFloat = CapturePanelLayout.sectionSpacing
    /// Top safe-area inset imposed by the full-size-content panel's titlebar strip.
    /// Read from AppKit and published through the model; 0 until the controller
    /// observes a panel.
    var safeAreaTopInset: CGFloat = 0
    var displayScale: CGFloat = 1

    func metrics(
        editorHeight: CGFloat,
        auxiliaryHeight: CGFloat?,
        footerHeight: CGFloat
    ) -> CapturePanelContentMetrics {
        metrics(
            editorHeight: editorHeight,
            auxiliary: auxiliaryHeight.map { CapturePanelAuxiliaryHeight.overflow(idealHeight: $0) },
            footerHeight: footerHeight
        )
    }

    func metrics(
        editorHeight: CGFloat,
        auxiliary: CapturePanelAuxiliaryHeight?,
        footerHeight: CGFloat
    ) -> CapturePanelContentMetrics {
        let editorHeight = sanitizedHeight(editorHeight)
        let footerHeight = sanitizedHeight(footerHeight)
        let auxiliary = auxiliary.map(sanitizedAuxiliaryHeight)
        let persistentHeight = nonEditorChromeHeight(
            footerHeight: footerHeight,
            hasAuxiliary: auxiliary != nil
        ) + editorHeight
        let idealHeight = persistentHeight + (auxiliary?.idealHeight ?? 0)
        let minimumVisibleHeight = persistentHeight + (auxiliary?.minimumVisibleHeight ?? 0)

        return CapturePanelContentMetrics(
            idealContentHeight: roundedToPixel(idealHeight),
            minimumVisibleContentHeight: roundedToPixel(minimumVisibleHeight)
        )
    }

    /// Persistent chrome excluding the editor: titlebar safe-area inset, titlebar
    /// drag inset, inter-section spacing, footer, and root padding. Shared with
    /// `CaptureEditorHeightBudget` so the editor ceiling and the panel metrics
    /// agree on spacing count.
    func nonEditorChromeHeight(footerHeight: CGFloat, hasAuxiliary: Bool) -> CGFloat {
        let spacingCount = hasAuxiliary ? 2 : 1
        return sanitizedHeight(safeAreaTopInset)
            + titlebarDragInset
            + sectionSpacing * CGFloat(spacingCount)
            + sanitizedHeight(footerHeight)
            + rootPadding
    }

    /// Height the screen leaves for the auxiliary region beside an editor this
    /// tall. Without a known screen (headless tests, a panel not yet placed),
    /// the panel maximum stands in for it.
    func auxiliaryRoom(
        availableScreenHeight: CGFloat?,
        editorHeight: CGFloat,
        footerHeight: CGFloat
    ) -> CGFloat {
        let screenLimit =
            availableScreenHeight.map { max(1, $0 - 2 * CapturePanelLayout.panelScreenMargin) }
            ?? CapturePanelLayout.panelMaximumContentHeight
        return screenLimit - editorHeight
            - nonEditorChromeHeight(footerHeight: footerHeight, hasAuxiliary: true)
    }

    private func sanitizedHeight(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else {
            return 0
        }
        return max(0, value)
    }

    private func sanitizedAuxiliaryHeight(_ value: CapturePanelAuxiliaryHeight) -> CapturePanelAuxiliaryHeight {
        let minimumVisibleHeight = sanitizedHeight(value.minimumVisibleHeight)
        return CapturePanelAuxiliaryHeight(
            idealHeight: max(sanitizedHeight(value.idealHeight), minimumVisibleHeight),
            minimumVisibleHeight: minimumVisibleHeight
        )
    }

    private func roundedToPixel(_ value: CGFloat) -> CGFloat {
        let scale = max(displayScale, 1)
        return (value * scale).rounded(.up) / scale
    }
}

/// Screen-derived ceiling for the capture editor. Given the available screen height,
/// measured footer, and auxiliary state, answers how tall the editor may grow.
struct CaptureEditorHeightBudget: Equatable {
    var availableScreenHeight: CGFloat?
    var footerHeight: CGFloat
    var auxiliary: CapturePanelAuxiliaryHeight?
    var contentPolicy: CapturePanelContentHeightPolicy = CapturePanelContentHeightPolicy()
    var screenMargin: CGFloat = CapturePanelLayout.panelScreenMargin
    var auxiliaryReservedHeight: CGFloat = CapturePanelLayout.auxiliaryReservedHeight
    var minimumEditorHeight: CGFloat = CaptureEditorHeightPolicy().minimumHeight
    var fallbackMaximumContentHeight: CGFloat = CapturePanelLayout.panelMaximumContentHeight

    var maximumHeight: CGFloat {
        let screenLimit: CGFloat
        if let availableScreenHeight {
            screenLimit = max(1, availableScreenHeight - 2 * screenMargin)
        } else {
            screenLimit = fallbackMaximumContentHeight
        }

        let chrome = contentPolicy.nonEditorChromeHeight(
            footerHeight: footerHeight,
            hasAuxiliary: auxiliary != nil
        )
        let auxiliaryReserve: CGFloat
        if let auxiliary {
            let floor = max(auxiliaryReservedHeight, auxiliary.minimumVisibleHeight)
            auxiliaryReserve = min(max(auxiliary.idealHeight, 0), floor)
        } else {
            auxiliaryReserve = 0
        }

        return max(minimumEditorHeight, screenLimit - chrome - auxiliaryReserve)
    }
}

/// Steady-height policy for the live-preview card. A first-session spinner
/// would collapse the pane to its floor and regrow when the answer lands,
/// visibly resizing the window. While loading, the pane keeps its last
/// settled height so the window stays steady. A held `.updating` card keeps
/// its natural height like `.ready`.
struct CapturePreviewPaneHeightPolicy: Equatable {
    /// Returns the pane's minimum height for the given preview state and the
    /// last settled pane height. `.ready`, `.updating`, and `.failed` always
    /// return the floor; `.loading` holds the settled height when it exceeds
    /// the floor.
    static func minimumHeight(
        for state: CapturePreviewState,
        settledHeight: CGFloat?
    ) -> CGFloat {
        let floor = CapturePanelLayout.previewMinimumHeight
        switch state {
        case .loading:
            guard let settledHeight, settledHeight.isFinite else {
                return floor
            }
            return max(floor, settledHeight)
        case .idle, .ready, .updating, .failed:
            return floor
        }
    }
}

@available(macOS 26.0, *)
struct CapturePanelView: View {
    @ObservedObject var model: CapturePanelModel
    @ObservedObject var eventNotes: GcalNotePanelModel
    @ObservedObject var meetingNotes: MeetingNotesPanelModel
    var onContentMetricsChange: (CapturePanelContentMetrics) -> Void = { _ in }
    @FocusState private var focusedControl: CapturePanelFocusTarget?
    @AccessibilityFocusState private var errorIsFocused: Bool
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var measuredEditorHeight = CaptureEditorHeightPolicy().minimumHeight
    @State private var measuredAuxiliaryContentHeight: CGFloat = 0
    @State private var measuredFooterHeight: CGFloat = 0
    /// Measured height of the directive menu's scroll content. Cleared when
    /// the completion closes or leaves the `directive` context so a stale
    /// height never sizes another menu.
    @State private var measuredDirectiveMenuContentHeight: CGFloat = 0

    init(
        model: CapturePanelModel,
        eventNotes: GcalNotePanelModel? = nil,
        meetingNotes: MeetingNotesPanelModel? = nil,
        onContentMetricsChange: @escaping (CapturePanelContentMetrics) -> Void = { _ in }
    ) {
        self.model = model
        self.eventNotes = eventNotes ?? GcalNotePanelModel()
        self.meetingNotes = meetingNotes ?? MeetingNotesPanelModel()
        self.onContentMetricsChange = onContentMetricsChange
    }

    private var completionViewportHeight: CGFloat {
        let includesAliasTip =
            model.completionAliasTipForShell
            && model.completionListHostsAliasTip
        let base: CGFloat
        if model.saseMenuVisibleForShell {
            base = CapturePanelLayout.saseViewportHeight
        } else if model.completionContextForShell == "task_type" {
            base = CapturePanelLayout.taskTypeViewportHeight(
                rowCount: model.completionCountForShell
            )
        } else if model.taskTagMenuVisibleForShell {
            base = CapturePanelLayout.taskTagViewportHeight(
                rowCount: model.completionCountForShell
            )
        } else if model.placeMenuVisibleForShell {
            base = CapturePanelLayout.placeMenuViewportHeight(
                rowCount: model.placeMenuRowCountForShell,
                groupHeaderCount: model.placeMenuGroupHeaderCountForShell,
                showsEmptyHint: model.placeMenuShowsEmptyHintForShell
            )
        } else if model.completionContextForShell == "directive" {
            base = directiveViewportHeight(
                tipHeight: includesAliasTip ? CapturePanelLayout.aliasTipHostHeight : 0
            )
        } else {
            base = CapturePanelLayout.completionViewportHeight
        }
        if includesAliasTip, model.completionContextForShell != "directive" {
            return base + CapturePanelLayout.aliasTipHostHeight
        }
        return base
    }

    /// Resolved viewport for the `directive` context: the measured content
    /// height (or the row-count estimate before it lands), capped at the
    /// screen ceiling. Row content, order, tint, grouping, and the per-row
    /// "CAPTURE AS" label stay Bob's; only the viewport grows.
    private func directiveViewportHeight(tipHeight: CGFloat) -> CGFloat {
        let rowCount = model.completionCountForShell
        let measured: CGFloat? =
            measuredDirectiveMenuContentHeight > 0 ? measuredDirectiveMenuContentHeight : nil
        return CaptureDirectiveMenuHeightPolicy(
            rowCount: rowCount,
            headerCount: directiveHeaderCount,
            measuredContentHeight: measured,
            availableScreenHeight: model.availableScreenHeight,
            editorHeight: measuredEditorHeight,
            footerHeight: measuredFooterHeight,
            safeAreaTopInset: model.titlebarSafeAreaInset,
            displayScale: displayScale,
            tipHeight: tipHeight
        ).viewportHeight
    }

    private var relationLabelCardRoom: CGFloat {
        CapturePanelContentHeightPolicy(
            safeAreaTopInset: model.titlebarSafeAreaInset,
            displayScale: displayScale
        ).auxiliaryRoom(
            availableScreenHeight: model.availableScreenHeight,
            editorHeight: measuredEditorHeight,
            footerHeight: measuredFooterHeight
        )
    }

    private var completionShowingInAuxiliaryRegion: Bool {
        model.completionShellVisible
            && !model.taskIDPromptVisible
            && !model.relationLabelPromptVisible
            && !model.pomodoroNamePromptVisible
    }

    private var auxiliaryRevealTarget: CaptureAuxiliaryRevealPolicy.Target? {
        CaptureAuxiliaryRevealPolicy(
            completionVisible: completionShowingInAuxiliaryRegion,
            taskIDPromptVisible: model.taskIDPromptVisible,
            relationLabelPromptVisible: model.relationLabelPromptVisible,
            pomodoroNamePromptVisible: model.pomodoroNamePromptVisible,
            errorPresent: model.errorMessage != nil
        ).target
    }

    private var directiveHeaderCount: Int {
        model.directiveHeaderCountForShell
    }

    private var isDirectiveMenu: Bool {
        model.completionContextForShell == "directive"
            && !model.placeMenuVisibleForShell
    }

    var body: some View {
        eventNoteObservedContent
    }

    private var eventNoteObservedContent: some View {
        ZStack {
            agendaObservedContent
                .opacity(eventNotes.isPresented || meetingNotes.isPresented ? 0 : 1)
                .allowsHitTesting(!eventNotes.isPresented && !meetingNotes.isPresented)
                .accessibilityHidden(eventNotes.isPresented || meetingNotes.isPresented)
            if eventNotes.isPresented {
                GcalNotePickerView(model: eventNotes)
                    .frame(height: GcalNotePanelMetrics.resolved(
                        availableScreenHeight: model.availableScreenHeight,
                        editing: eventNotes.showsEditor
                    ).contentHeight)
            }
            if meetingNotes.isPresented {
                MeetingNotesPanelView(
                    model: meetingNotes,
                    onOpenNote: { notePath in
                        Self.openMeetingFiledNote(
                            notePath, vaultRootPath: model.agendaStore?.vaultRootPath ?? "")
                    }
                )
                .frame(height: MeetingNotesPanelMetrics.resolved(
                    availableScreenHeight: model.availableScreenHeight,
                    writing: meetingNotes.isWriting
                ).contentHeight)
            }
        }
        .overlay {
            panelTitleOverlay
        }
        .onChange(of: eventNotes.isPresented) { _, _ in
            reportContentMetrics()
        }
        .onChange(of: eventNotes.revision) { _, _ in
            reportContentMetrics()
        }
        .onChange(of: meetingNotes.isPresented) { _, _ in
            reportContentMetrics()
        }
        .onChange(of: meetingNotes.revision) { _, _ in
            reportContentMetrics()
        }
    }

    @ViewBuilder
    private var panelTitleOverlay: some View {
        if let store = model.bobVersionStore, let capacityStore = model.machineCapacityStore {
            GeometryReader { geo in
                CapturePanelTitleBarView(store: store, capacityStore: capacityStore)
                    .frame(width: geo.size.width)
                    .position(x: geo.size.width / 2, y: titleOverlayCenterY)
            }
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
    }

    private var titleOverlayCenterY: CGFloat {
        let y = model.titlebarControlsCenterY
        if y.isFinite, y > 0 {
            return y
        }
        let inset = model.titlebarSafeAreaInset
        if inset.isFinite, inset > 0 {
            return inset / 2
        }
        return 0
    }

    private var focusObservedContent: some View {
        content
            .onAppear {
                applyFocusRequest(model.focusRequest)
            }
            .onChange(of: model.focusRequest) { _, request in
                applyFocusRequest(request)
            }
    }

    private var visibilityObservedContent: some View {
        focusObservedContent
            .onChange(of: hasAuxiliaryContent) { _, hasContent in
                if !hasContent {
                    measuredAuxiliaryContentHeight = 0
                }
                reportContentMetrics()
            }
            .onChange(of: model.isStashPickerPresented) { _, _ in
                measuredAuxiliaryContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.isTemplateShelfPresented) { _, _ in
                measuredAuxiliaryContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.isSnippetPickerPresented) { _, _ in
                measuredAuxiliaryContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.snippetCardShellVisible) { _, _ in
                measuredAuxiliaryContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.pickerShellVisible) { _, _ in
                measuredAuxiliaryContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.moveChoiceVisible) { _, _ in
                measuredAuxiliaryContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.tookCardVisible) { _, _ in
                measuredAuxiliaryContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.pullInChoiceVisible) { _, _ in
                measuredAuxiliaryContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.inboxRouteChoiceVisible) { _, _ in
                measuredAuxiliaryContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.refParentPickerVisible) { _, _ in
                measuredAuxiliaryContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.completionContextForShell) { _, _ in
                measuredDirectiveMenuContentHeight = 0
                reportContentMetrics()
            }
            .onChange(of: model.completionShellVisible) { _, visible in
                if !visible {
                    measuredDirectiveMenuContentHeight = 0
                }
                reportContentMetrics()
            }
    }

    private var metricsObservedContent: some View {
        visibilityObservedContent
            .onChange(of: model.stashCount) { _, _ in
                reportContentMetrics()
            }
            .onChange(of: model.templateShelfCount) { _, _ in
                reportContentMetrics()
            }
            .onChange(of: displayScale) { _, _ in
                reportContentMetrics()
            }
            .onChange(of: model.availableScreenHeight) { _, _ in
                reportContentMetrics()
            }
            .onChange(of: model.titlebarSafeAreaInset) { _, _ in
                reportContentMetrics()
            }
            .onChange(of: measuredFooterHeight) { _, _ in
                reportContentMetrics()
            }
            .onChange(of: model.stillPicture == nil) { _, _ in
                reportContentMetrics()
            }
    }

    private var agendaObservedContent: some View {
        metricsObservedContent
            .onChange(of: model.agendaVisible) { oldVisible, newVisible in
                if oldVisible, !newVisible {
                    model.noteAgendaStoppedShowing()
                    measuredAuxiliaryContentHeight = 0
                }
                // When the agenda becomes visible the steady-state height
                // comes from the already-measured plan
                // (`currentAuxiliaryHeight`), not from a fresh geometry
                // callback: resetting to zero here would publish an
                // agenda height of zero while a positive-height plan owns
                // the region and clip the editor/footer until the next
                // callback fires (if one fires at all). Stale preview or
                // picker measurements are discarded structurally by the
                // plan-derived height, never reused as the agenda height.
                reportContentMetrics()
            }
            .onChange(of: model.agendaPlan) { _, _ in
                reportContentMetrics()
            }
            .onChange(of: model.similarTasks) { _, _ in
                reportContentMetrics()
            }
            .onChange(of: model.similarTasksParseItems) { _, _ in
                reportContentMetrics()
            }
    }

    private var editorHeightPolicy: CaptureEditorHeightPolicy {
        let contentPolicy = CapturePanelContentHeightPolicy(
            safeAreaTopInset: model.titlebarSafeAreaInset,
            displayScale: displayScale
        )
        let budget = CaptureEditorHeightBudget(
            availableScreenHeight: model.availableScreenHeight,
            footerHeight: measuredFooterHeight + spellingStripHeight + waitingRowHeight,
            auxiliary: currentAuxiliaryHeight,
            contentPolicy: contentPolicy,
            minimumEditorHeight: CaptureEditorHeightPolicy(displayScale: displayScale).minimumHeight
        )
        return CaptureEditorHeightPolicy(
            maximumHeight: budget.maximumHeight,
            displayScale: displayScale
        )
    }

    /// What the open spelling strip takes from the draft, with its spacing.
    private var spellingStripHeight: CGFloat {
        model.visibleSpellingStrip == nil
            ? 0 : CaptureSpellingStripView.height + CapturePanelLayout.sectionSpacing
    }

    /// What the waiting captures' row takes from the draft, with its spacing.
    private var waitingRowHeight: CGFloat {
        model.waitingRow == nil
            ? 0 : CaptureWaitingRowView.height + CapturePanelLayout.sectionSpacing
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: CapturePanelLayout.sectionSpacing) {
            VStack(alignment: .leading, spacing: CapturePanelLayout.sectionSpacing) {
                // Measured as one: both rows belong to the draft above them.
                VStack(alignment: .leading, spacing: CapturePanelLayout.sectionSpacing) {
                    draftEditor
                    if let strip = model.visibleSpellingStrip {
                        CaptureSpellingStripView(
                            strip: strip, onKey: model.performSpellingStripKey)
                    }
                    if let row = model.waitingRow {
                        CaptureWaitingRowView(row: row, onBack: model.escapeOneItem)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredEditorHeight(height)
                }

                if hasAuxiliaryContent {
                    auxiliaryRegion
                }
            }
            .modifier(
                CaptureStillPictureHold(picture: model.stillPicture, area: model.stillPictureArea)
            )

            footerRegion
        }
        .padding(.top, CapturePanelLayout.titlebarDragInset)
        .padding([.horizontal, .bottom], CapturePanelLayout.rootPadding)
        // Fill the host vertically and anchor the stack at the top: when
        // the host is transiently smaller than the content (budget
        // re-plan, screen change), oversized content must clip at the
        // bottom, never centre so the editor and footer are lost at both
        // ends (see `NSHostingView.sizingOptions` in the controller).
        .frame(
            minWidth: CapturePanelLayout.panelMinimumContentWidth,
            maxWidth: .infinity,
            maxHeight: .infinity,
            alignment: .topLeading
        )
    }

    private var draftEditor: some View {
        ZStack(alignment: .topLeading) {
            AutosizingCaptureEditor(
                model: model,
                preview: model.previewPresentation,
                focus: $focusedControl,
                heightPolicy: editorHeightPolicy
            )
            .opacity(model.pickerShellVisible ? 0.5 : 1)
            .allowsHitTesting(!model.pickerShellVisible && !model.snippetCardShellVisible)
            if model.pickerShellVisible {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.cancelPicker()
                    }
                    .accessibilityLabel("Cancel task picker")
                    .accessibilityHint("Cancels picking and returns to the editor.")
            }
        }
    }

    @ViewBuilder
    private var footerRegion: some View {
        if model.moveChoiceVisible || model.tookCardVisible {
            EmptyView()
        } else if model.mailCloseVisible || model.agentTodoVisible {
            EmptyView()
        } else if model.inboxRouteChoiceVisible {
            CaptureInboxRouteChoiceFooter(model: model)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredFooterHeight(height)
                }
        } else if model.refParentPickerVisible {
            CaptureRefParentPickerFooter(model: model)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredFooterHeight(height)
                }
        } else if model.pullInChoiceVisible {
            CapturePullInChoiceFooter(model: model)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredFooterHeight(height)
                }
        } else if model.pickerShellVisible {
            PickerFooterHints(model: model, completion: model.completion)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredFooterHeight(height)
                }
        } else if model.isSimilarRowFocused {
            SimilarTasksFooterHints(model: model)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredFooterHeight(height)
                }
        } else {
            CapturePanelFooter(
                model: model,
                editor: model.editor,
                preview: model.previewPresentation,
                publisher: model.snippetPublisher
            )
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
                .overlay(alignment: .topTrailing) {
                    CaptureOpenHintCapsule(model: model, preview: model.previewPresentation)
                }
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredFooterHeight(height)
                }
        }
    }

    private var hasAuxiliaryContent: Bool {
        model.isStashPickerPresented
            || model.isTemplateShelfPresented
            || model.isSnippetPickerPresented
            || model.snippetCardShellVisible
            || model.inlinePromptVisible
            || model.pickerShellVisible
            || model.recordCardActive
            || model.pickerChipShellVisible
            || model.completionShellVisible
            || model.destinationSummary != nil
            || model.errorMessage != nil
            || model.previewHasContent
            || model.caretGoto != nil
            || model.agendaVisible
            || model.gapNoteShellVisible
            || model.relationCapabilityWarning != nil || model.moveChoiceCapabilityWarning != nil
            || model.captureGrammarWarning != nil
            || model.inboxRouteChoiceVisible
            || model.refParentPickerVisible
            || model.pullInChoiceVisible
            || model.tookCardVisible
    }

    @ViewBuilder
    private var auxiliaryRegion: some View {
        if model.gapNoteShellVisible {
            CaptureGapNoteCard(model: model)
                .layoutPriority(0)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredAuxiliaryContentHeight(height)
                }
        } else if model.snippetCardShellVisible {
            CaptureSnippetCardView(state: model.snippetCard)
                .frame(width: 520)
                .padding(.leading, 14)
                .layoutPriority(0)
        } else if let report = model.mailCloseReport {
            CaptureMailCloseCard(
                report: report,
                message: model.mailCloseMessage,
                onConfirm: { model.confirmMailClose() },
                onOpenGmail: { model.openMailCloseInGmail() },
                onCancel: { model.cancelMailClose() }
            )
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: { height in
                updateMeasuredAuxiliaryContentHeight(height)
            }
        } else if let report = model.agentTodoReport {
            CaptureAgentTodoCard(
                report: report,
                message: model.agentTodoMessage,
                onConfirm: { model.confirmAgentTodo() },
                onCancel: { model.cancelAgentTodo() }
            )
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: { height in
                updateMeasuredAuxiliaryContentHeight(height)
            }
        } else if model.tookCardVisible, let selection = model.tookCardSelection {
            CaptureTookCard(
                selection: Binding(
                    get: { model.tookCardSelection ?? selection },
                    set: model.updateTookCardSelection
                ),
                focusRequest: model.focusRequest,
                validationMessage: model.tookValidationMessage,
                onIntent: { _ = model.acceptTookIntent($0) }
            )
            .focused($focusedControl, equals: .tookCard)
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.height
            } action: { height in
                updateMeasuredAuxiliaryContentHeight(height)
            }
        } else if let choice = model.moveChoice {
            CaptureMoveChoiceCard(
                choice: Binding(get: { model.moveChoice ?? choice }, set: model.updateMoveChoice),
                todayBadge: model.moveChoiceTodayBadge,
                focusRequest: model.focusRequest,
                message: model.moveChoiceMessage,
                onConfirm: { model.confirmMoveChoice() },
                onNone: { model.confirmMoveChoice(none: true) },
                onBack: model.cancelMoveChoice
            )
            .focused($focusedControl, equals: .moveChoiceRows)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: { height in
                updateMeasuredAuxiliaryContentHeight(height)
            }
        } else if model.inboxRouteChoiceVisible, let choice = model.inboxRouteChoice {
            CaptureInboxRouteChoiceCard(model: model, choice: choice)
                .layoutPriority(0)
                .focused($focusedControl, equals: .inboxRouteRows)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredAuxiliaryContentHeight(height)
                }
        } else if model.refParentPickerVisible, let picker = model.refParentPicker {
            CaptureRefParentPickerCard(model: model, picker: picker)
                .layoutPriority(0)
                .focused($focusedControl, equals: .refParentRows)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredAuxiliaryContentHeight(height)
                }
        } else if model.pullInChoiceVisible, let choice = model.pullInChoice {
            CapturePullInChoiceCard(model: model, choice: choice)
                .layoutPriority(0)
                .focused($focusedControl, equals: .pullInOfferList)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredAuxiliaryContentHeight(height)
                }
        } else if model.pickerShellVisible {
            CapturePickerCard(model: model)
                .layoutPriority(0)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredAuxiliaryContentHeight(height)
                }
        } else if model.isSnippetPickerPresented {
            CaptureSnippetPickerView(model: model)
                .frame(width: 520)
                .padding(.leading, 14)
                .layoutPriority(0)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Insert snippet")
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredAuxiliaryContentHeight(height)
                }
        } else if model.recordShowsGenericCompletionFallback {
            // Record-only placement: a `directive` context never carries a
            // record payload, so this keeps the legacy viewport and the
            // directive policy need not apply here.
            CompletionList(
                model: model,
                directiveContentHeight: $measuredDirectiveMenuContentHeight
            )
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(
                    maxHeight: CapturePanelLayout.completionViewportHeight
                        + (model.completionAliasTipForShell
                            && model.completionListHostsAliasTip
                            ? CapturePanelLayout.aliasTipHostHeight : 0),
                    alignment: .top
                )
                .layoutPriority(0)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredAuxiliaryContentHeight(height)
                }
        } else if let presentation = model.recordPresentation, !model.recordCardYieldsToEditorAssist
        {
            RecordCardView(
                model: model,
                editor: model.editor,
                preview: model.previewPresentation,
                completion: model.completion,
                presentation: presentation
            )
                .layoutPriority(0)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredAuxiliaryContentHeight(height)
                }
        } else if model.isStashPickerPresented {
            CanceledDraftStashPicker(model: model)
                .frame(width: 520)
                .padding(.leading, 14)
                .layoutPriority(0)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Capture details")
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredAuxiliaryContentHeight(height)
                }
        } else if model.isTemplateShelfPresented {
            SavedTemplateShelfPicker(model: model)
                .frame(width: 520)
                .padding(.leading, 14)
                .layoutPriority(0)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Capture details")
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    updateMeasuredAuxiliaryContentHeight(height)
                }
        } else if model.agendaVisible {
            agendaPane
        } else {
            auxiliaryScrollRegion
        }
    }

    @ViewBuilder
    private var agendaPane: some View {
        if let plan = model.agendaPlan, let presentation = model.agendaPresentation {
            if model.agendaHasLiveCountdown || model.agendaHasCalendarTick
                || model.agendaHasSnoozedTick || model.agendaHasDayRibbonTick, model.panelVisible {
                TimelineView(.everyMinute) { context in
                    agendaContent(plan: plan, presentation: presentation)
                        .onChange(of: context.date) { _, _ in
                            model.refreshAgendaPlan()
                        }
                }
            } else {
                agendaContent(plan: plan, presentation: presentation)
            }
        }
    }

    private func agendaContent(
        plan: CaptureAgendaPlan,
        presentation: CaptureAgendaPresentation
    ) -> some View {
        VStack(alignment: .leading, spacing: CapturePanelLayout.sectionSpacing) {
            relationCapabilityNotice
            CaptureAgendaPaneView(
                plan: plan,
                presentation: presentation,
                onExpand: { model.expandAgendaUnit($0) },
                onJoinEvent: { model.joinCalendarEvent($0) },
                onOpenEventNote: {
                    if meetingNotes.isWriting { return }
                    eventNotes.present(url: $0)
                },
                onEventNoteFocusChange: { focused, url in
                    eventNotes.setCalendarNoteActionFocused(focused, url: url)
                },
                onOpenMeetingNotes: {
                    if eventNotes.session?.navigationDeferred == true { return }
                    if model.isSubmitting { return }
                    meetingNotes.present(eventRef: $0)
                },
                onMeetingNotesFocusChange: { focused, ref in
                    meetingNotes.setMeetingActionFocused(focused, eventRef: ref)
                },
                onReviewConflicts: { model.reviewConflicts() },
                onOpenConflictRunbook: { model.openConflictRunbook() },
                onContentWidthChange: { width in
                    guard model.agendaContentWidth != width else {
                        return
                    }
                    model.agendaContentWidth = width
                }
            )
            .environment(\.meetingNotesActionsEnabled, !meetingNotes.entryShouldBeHidden)
        }
        .layoutPriority(0)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today's Pomodoros")
        .opacity(model.agendaDimmed ? CaptureAgendaHold.dimmedOpacity : 1)
        .animation(agendaDimAnimation, value: model.agendaDimmed)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.height
        } action: { height in
            updateMeasuredAuxiliaryContentHeight(height)
        }
    }

    private var agendaDimAnimation: Animation? {
        // Reduce Motion disables the fade; the dim still applies.
        reduceMotion ? nil : .easeOut(duration: CaptureAgendaHold.dimFadeSeconds)
    }

    private var auxiliaryScrollRegion: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                auxiliaryContent
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        geometry.size.height
                    } action: { height in
                        updateMeasuredAuxiliaryContentHeight(height)
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Capture details")
            .onChange(of: model.errorMessage) { _, _ in
                revealAuxiliarySection(using: proxy)
            }
            .onChange(of: completionShowingInAuxiliaryRegion) { _, _ in
                revealAuxiliarySection(using: proxy)
            }
            .onChange(of: model.completionContextForShell) { _, _ in
                revealAuxiliarySection(using: proxy)
            }
            .onChange(of: measuredDirectiveMenuContentHeight) { _, _ in
                revealAuxiliarySection(using: proxy)
            }
        }
        .layoutPriority(0)
    }

    private func revealAuxiliarySection(using proxy: ScrollViewProxy) {
        switch auxiliaryRevealTarget {
        case .completionTop:
            proxy.scrollTo(AuxiliarySection.completion, anchor: .top)
        case .errorCenter:
            proxy.scrollTo(AuxiliarySection.error, anchor: .center)
        case nil:
            break
        }
    }

    private var auxiliaryContent: some View {
        VStack(alignment: .leading, spacing: CapturePanelLayout.sectionSpacing) {
            if model.pickerChipShellVisible {
                CapturePickerChip(model: model)
                    .id(AuxiliarySection.pickerChip)
            }
            if model.taskIDPromptVisible {
                TaskIDPromptCard(model: model)
                    .frame(width: 430)
                    .padding(.leading, 14)
                    .layoutPriority(0)
                    .id(AuxiliarySection.taskIDPrompt)
            } else if model.relationLabelPromptVisible {
                RelationLabelPromptCard(model: model, room: relationLabelCardRoom)
                    .frame(width: CapturePanelLayout.relationLabelCardWidth)
                    .padding(.leading, 14)
                    .layoutPriority(0)
                    .id(AuxiliarySection.relationLabelPrompt)
            } else if model.pomodoroNamePromptVisible {
                PomodoroNamePromptCard(model: model)
                    .frame(width: 430)
                    .padding(.leading, 14)
                    .layoutPriority(0)
                    .id(AuxiliarySection.pomodoroNamePrompt)
            } else if model.completionShellVisible {
                CompletionList(
                    model: model,
                    directiveContentHeight: $measuredDirectiveMenuContentHeight
                )
                    .frame(width: 430)
                    .frame(maxHeight: completionViewportHeight, alignment: .top)
                    .padding(.leading, 14)
                    .layoutPriority(0)
                    .id(AuxiliarySection.completion)
            }

            if let destinationSummary = model.destinationSummary {
                Text(destinationSummary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .id(AuxiliarySection.destination)
            }

            // A coded Bob refusal already shows once in the preview pane with
            // Copy Diagnostic and no Retry, so this red block stays for
            // transport and I/O failures, where retrying can help.
            if let errorMessage = model.errorMessage,
                !model.codedRefusalShowsInPreviewPane
            {
                VStack(alignment: .leading, spacing: 6) {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .accessibilityLabel("Capture error: \(errorMessage)")
                        .accessibilityFocused($errorIsFocused)
                        .onAppear { errorIsFocused = true }
                    HStack {
                        Button("Retry") {
                            model.submit(openAfterCapture: false)
                        }
                        Button("Copy Diagnostic") {
                            model.copyDiagnosticToPasteboard()
                        }
                    }
                }
                .id(AuxiliarySection.error)
            }

            if let caretGoto = model.caretGoto {
                CaptureCaretGotoCard(model: model, goto: caretGoto)
                    .id(AuxiliarySection.caretGoto)
            } else if model.previewHasContent {
                PreviewPane(model: model, preview: model.previewPresentation)
                    .id(AuxiliarySection.preview)
            }
            relationCapabilityNotice
            captureGrammarNotice
        }
    }

    @ViewBuilder
    private var relationCapabilityNotice: some View {
        if let warning = model.moveChoiceCapabilityWarning ?? model.relationCapabilityWarning {
            Label(warning, systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(warning)
        }
    }

    @ViewBuilder
    private var captureGrammarNotice: some View {
        if let warning = model.captureGrammarWarning {
            Label(warning, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(warning)
        }
    }

    private func updateMeasuredEditorHeight(_ height: CGFloat) {
        guard height.isFinite, height > 0 else {
            return
        }
        measuredEditorHeight = height
        reportContentMetrics()
    }

    private func updateMeasuredAuxiliaryContentHeight(_ height: CGFloat) {
        guard height.isFinite, height >= 0 else {
            return
        }
        measuredAuxiliaryContentHeight = height
        reportContentMetrics()
    }

    private func updateMeasuredDirectiveMenuContentHeight(_ height: CGFloat) {
        guard height.isFinite, height >= 0 else {
            return
        }
        let scale = max(displayScale, 1)
        let rounded = (height * scale).rounded() / scale
        guard rounded != measuredDirectiveMenuContentHeight else {
            return
        }
        measuredDirectiveMenuContentHeight = rounded
        reportContentMetrics()
    }

    private func updateMeasuredFooterHeight(_ height: CGFloat) {
        guard height.isFinite, height > 0 else {
            return
        }
        measuredFooterHeight = height
        // The controller derives the compact panel's top (the fixed
        // eye line) from the footer; publish it the way the screen
        // height and safe-area inset are published.
        if model.footerHeight != height {
            model.footerHeight = height
        }
        reportContentMetrics()
    }

    private func reportContentMetrics() {
        if eventNotes.isPresented {
            let height = GcalNotePanelMetrics.resolved(
                availableScreenHeight: model.availableScreenHeight,
                editing: eventNotes.showsEditor
            ).contentHeight
            onContentMetricsChange(
                CapturePanelContentMetrics(
                    idealContentHeight: height,
                    minimumVisibleContentHeight: height
                )
            )
            return
        }
        if meetingNotes.isPresented {
            let height = MeetingNotesPanelMetrics.resolved(
                availableScreenHeight: model.availableScreenHeight,
                writing: meetingNotes.isWriting
            ).contentHeight
            onContentMetricsChange(
                CapturePanelContentMetrics(
                    idealContentHeight: height,
                    minimumVisibleContentHeight: height
                )
            )
            return
        }
        // The panel keeps its height behind a still picture and settles once it is gone.
        guard model.stillPicture == nil else { return }
        guard measuredEditorHeight.isFinite,
              measuredEditorHeight > 1,
              measuredFooterHeight.isFinite,
              measuredFooterHeight > 1
        else {
            return
        }

        // The shared scroll region reports its height in the same pass it
        // appears in. Sizing the window for zero first lays it all out twice.
        let auxiliary = currentAuxiliaryHeight
        guard auxiliary?.idealHeight != 0 else {
            return
        }

        let policy = CapturePanelContentHeightPolicy(
            safeAreaTopInset: model.titlebarSafeAreaInset,
            displayScale: displayScale
        )
        let metrics = policy.metrics(
            editorHeight: measuredEditorHeight,
            auxiliary: auxiliary,
            footerHeight: measuredFooterHeight
        )
        guard metrics.isValid else {
            return
        }
        updateSimilarTasksFolded()
        onContentMetricsChange(metrics)
    }

    static func openMeetingFiledNote(_ notePath: String, vaultRootPath: String) {
        let absolute: String
        if notePath.hasPrefix("/") {
            absolute = notePath
        } else if !vaultRootPath.isEmpty {
            absolute = (vaultRootPath as NSString).appendingPathComponent(notePath)
        } else {
            return
        }
        guard let url = ObsidianOpenURL.url(forAbsolutePath: absolute) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Fold every similar-tasks band before the auxiliary region would
    /// scroll. Heights come from fixed row metrics, so the comparison
    /// against the screen budget cannot oscillate.
    private func updateSimilarTasksFolded() {
        let items = SimilarTasksBandPolicy.visibleItems(
            in: model.similarTasks,
            parseItems: model.similarTasksParseItems
        )
        guard !items.isEmpty else {
            if model.similarTasksFolded {
                model.similarTasksFolded = false
            }
            return
        }
        let contentPolicy = CapturePanelContentHeightPolicy(
            safeAreaTopInset: model.titlebarSafeAreaInset,
            displayScale: displayScale
        )
        let persistent = contentPolicy.nonEditorChromeHeight(
            footerHeight: measuredFooterHeight,
            hasAuxiliary: true
        ) + measuredEditorHeight
        let screenLimit: CGFloat
        if let available = model.availableScreenHeight {
            screenLimit = max(1, available - 2 * CapturePanelLayout.panelScreenMargin)
        } else {
            screenLimit = CapturePanelLayout.panelMaximumContentHeight
        }
        let availableAuxiliary = max(0, screenLimit - persistent)
        let folded = SimilarTasksBandMetrics.shouldFold(
            items: items,
            currentlyFolded: model.similarTasksFolded,
            measuredAuxiliaryHeight: Double(measuredAuxiliaryContentHeight),
            availableAuxiliaryHeight: Double(availableAuxiliary)
        )
        if model.similarTasksFolded != folded {
            model.similarTasksFolded = folded
        }
    }

    private func applyFocusRequest(_ request: CapturePanelFocusRequest) {
        // SwiftUI owns the editor and the focusable card shells; AppKit fields
        // (`BlockIDField` / `PomodoroNameField` / `CapturePickerFilterField`)
        // claim first responder directly. When an AppKit field lives inside a
        // focused card shell, SwiftUI mirrors the field's first-responder state
        // onto that card's `@FocusState` value; clearing `focusedControl` to
        // `nil` there makes SwiftUI call `makeFirstResponder(nil)`, ending
        // editing on the live field editor.
        switch request.target {
        case .editor, .pullInOfferList, .inboxRouteRows, .refParentRows,
            .moveChoiceRows, .tookCard:
            focusedControl = request.target
        case .pullInFilter, .pullInReasonField:
            if focusedControl != .pullInOfferList {
                focusedControl = nil
            }
        case .inboxRouteFilter:
            if focusedControl != .inboxRouteRows {
                focusedControl = nil
            }
        case .refParentFilter:
            if focusedControl != .refParentRows {
                focusedControl = nil
            }
        case .moveChoiceFilter:
            if focusedControl != .moveChoiceRows {
                focusedControl = nil
            }
        case .tookRawAnswer:
            if focusedControl != .tookCard {
                focusedControl = nil
            }
        case .taskIDPromptBlockID:
            if (model.pullInLinkNaming && focusedControl == .pullInOfferList)
                || (model.refParentPickerVisible && focusedControl == .refParentRows)
            {
                return
            }
            focusedControl = nil
        case .pomodoroNamePromptName, .relationLabelPromptField, .pickerFilter,
            .snippetPickerFilter, .snippetCard, .snippetCardTrigger:
            focusedControl = nil
        }
    }

    private var currentAuxiliaryHeight: CapturePanelAuxiliaryHeight? {
        guard hasAuxiliaryContent else {
            return nil
        }

        if model.gapNoteShellVisible {
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(180, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: 180
            )
        }

        if model.snippetCardShellVisible {
            return CaptureSnippetCardHeightPolicy().auxiliaryHeight
        }

        if model.moveChoiceVisible {
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(260, measuredAuxiliaryContentHeight), minimumVisibleHeight: 260
            )
        }
        if model.tookCardVisible {
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(250, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: 250
            )
        }
        if model.inboxRouteChoiceVisible, let choice = model.inboxRouteChoice {
            let policy = CaptureInboxRouteChoiceHeightPolicy(
                choice: choice, displayScale: displayScale)
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(policy.idealHeight, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: policy.minimumVisibleHeight
            )
        }
        if model.refParentPickerVisible, let picker = model.refParentPicker {
            let policy = CaptureRefParentPickerHeightPolicy(
                picker: picker, displayScale: displayScale)
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(policy.idealHeight, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: policy.minimumVisibleHeight
            )
        }

        if model.pullInChoiceVisible, let choice = model.pullInChoice {
            var recallBandHeight: CGFloat = 0
            var linkBandHeight: CGFloat = 0
            if model.pullInLinkBandVisible {
                linkBandHeight = CGFloat(
                    PullInLinkBandPresentation.bandHeight(for: model.pullInLink))
            } else if choice.activeReasonKey != nil, model.pullInRecall.shouldShowBand {
                recallBandHeight = CGFloat(
                    LogRecallBandPresentation.bandHeight(
                        rowCount: model.pullInRecall.visibleRows.count))
            }
            let policy = CapturePullInChoiceHeightPolicy(
                choice: choice, displayScale: displayScale,
                recallBandHeight: recallBandHeight,
                linkBandHeight: linkBandHeight)
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(policy.idealHeight, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: policy.minimumVisibleHeight
            )
        }

        if model.isStashPickerPresented {
            let explicit = CanceledDraftStashPickerHeightPolicy(
                entryCount: model.stashCount,
                displayScale: displayScale
            ).auxiliaryHeight
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(explicit.idealHeight, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: explicit.minimumVisibleHeight
            )
        }

        if model.isTemplateShelfPresented {
            let explicit = SavedTemplateShelfPickerHeightPolicy(
                model: model, displayScale: displayScale
            ).auxiliaryHeight
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(explicit.idealHeight, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: explicit.minimumVisibleHeight
            )
        }

        if model.isSnippetPickerPresented {
            let explicit = CaptureSnippetPickerHeightPolicy(
                entryCount: model.snippetPickerRowBudget,
                displayScale: displayScale
            ).auxiliaryHeight
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(explicit.idealHeight, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: explicit.minimumVisibleHeight
            )
        }

        if model.pickerShellVisible {
            let explicit = CapturePickerHeightPolicy(
                visibleRowBudget: model.pickerBudgetForShell,
                tipRowHeight: !model.completionAliasTipForShell
                    ? 0
                    : CapturePanelLayout.aliasTipRowHeight,
                displayScale: displayScale
            ).auxiliaryHeight
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(explicit.idealHeight, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: explicit.minimumVisibleHeight
            )
        }

        if model.recordShowsGenericCompletionFallback {
            let tipHeight =
                model.completionAliasTipForShell && model.completionListHostsAliasTip
                ? CapturePanelLayout.aliasTipHostHeight : 0
            let height = CapturePanelLayout.completionViewportHeight + tipHeight
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(height, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: height
            )
        }

        if let presentation = model.recordPresentation, !model.recordCardYieldsToEditorAssist {
            let fieldListVisible = model.recordCompletionListVisible
                && model.completionContextForShell == "record_field"
            let fieldCount = fieldListVisible
                ? (model.completionCountForShell)
                : 0
            let changeCount = recordCardChangeLineCount(for: presentation)
            let explicit: CapturePanelAuxiliaryHeight
            if fieldCount > 0 {
                explicit = RecordCardHeightPolicy(
                    rowCount: fieldCount,
                    showsMoreControl: false,
                    displayScale: displayScale,
                    changeLineCount: changeCount,
                    fieldHasDescriptions: model.recordFieldListHasDescriptions
                ).auxiliaryHeight
            } else {
                explicit = RecordCardHeightPolicy(
                    presentation: presentation,
                    displayScale: displayScale,
                    changeLineCount: changeCount,
                    choiceCount: model.recordChoiceWellCandidates.count,
                    choiceHasDescriptions: model.recordChoiceWellCandidates.contains {
                        !($0.description ?? "").isEmpty
                    },
                    choiceHasFieldRule: !(model.recordChoiceWellFieldDescription ?? "").isEmpty,
                    fieldHasRule: !(model.recordFieldRuleDescription ?? "").isEmpty
                ).auxiliaryHeight
            }
            return CapturePanelAuxiliaryHeight(
                idealHeight: max(explicit.idealHeight, measuredAuxiliaryContentHeight),
                minimumVisibleHeight: explicit.minimumVisibleHeight
            )
        }

        // While the agenda owns the auxiliary region, the reported
        // height is the authoritative shared viewport derived from the
        // already-measured plan (`CaptureAgendaViewport.paneHeight`),
        // exactly what `CaptureAgendaPaneView` renders. It is available
        // synchronously from the cached plan even when no new geometry
        // event fires, so first show and clear-to-blank never publish a
        // zero height while a positive-height plan owns the region. The
        // observed rendered height stays as a consistency signal only;
        // it never decides how much room the measured agenda receives,
        // and no stale preview measurement feeds this path.
        if model.agendaVisible {
            if let plan = model.agendaPlan {
                return .overflow(
                    idealHeight: CGFloat(
                        CaptureAgendaViewport.paneHeight(
                            planTotalHeight: plan.totalHeight,
                            budget: plan.budget
                        )
                    )
                )
            }
            return .overflow(idealHeight: measuredAuxiliaryContentHeight)
        }

        return .overflow(idealHeight: measuredAuxiliaryContentHeight)
    }

    private func recordCardChangeLineCount(
        for _: CaptureRecordPresentation
    ) -> Int {
        model.recordPreviewChangeLineCountForShell
    }

    private enum AuxiliarySection: Hashable {
        case stash
        case templateShelf
        case snippetPicker
        case taskIDPrompt
        case pomodoroNamePrompt
        case relationLabelPrompt
        case completion
        case pickerChip
        case destination
        case error
        case caretGoto
        case preview
    }
}

@available(macOS 26.0, *)
private struct CaptureCaretGotoCard: View {
    @ObservedObject var model: CapturePanelModel
    let goto: CaptureCaretGoto

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch goto.status {
            case .found:
                foundCard
            case .missingNote:
                missHeader("No note named \(goto.notePath ?? "\(goto.route).md")")
                teachingLine
            case .missingBlockID:
                missHeader("No ^\(goto.blockID) in \(goto.notePath ?? "\(goto.route).md")")
                if !goto.suggestions.isEmpty {
                    Text("DID YOU MEAN")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .tracking(0.7)
                    ForEach(Array(goto.suggestions.prefix(3).enumerated()), id: \.offset) {
                        index, row in
                        suggestionRow(row, index: index)
                    }
                }
                teachingLine
            case .duplicateBlockID:
                missHeader(
                    "^\(goto.blockID) appears \(goto.hits.count)× in "
                        + "\(goto.notePath ?? "\(goto.route).md")"
                )
                ForEach(Array(goto.hits.enumerated()), id: \.offset) { _, row in
                    Button {
                        model.acceptCaretGotoHit(row)
                    } label: {
                        destinationRow(row, locator: "line \(row.line)")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "Open \(row.notePath) line \(row.line): \(row.text)"
                    )
                }
                Text("Block IDs should be unique — fix one in Obsidian.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .unknown:
                missHeader("Go To details unavailable")
                Text("Update bob to resolve this address.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .capturePanelWellHairline(cornerRadius: 8)
        .layoutPriority(1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Go To destination")
    }

    private var foundCard: some View {
        Group {
            if let landing = goto.landing {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("↗ GO TO")
                            .font(.caption.weight(.semibold))
                            .tracking(0.7)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text("\(landing.notePath) · line \(landing.line)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    destinationRow(landing, locator: nil)
                    HStack(spacing: 5) {
                        if goto.archived || landing.archived {
                            badge("Archived · \(landing.notePath)")
                        }
                        if landing.targetKind == "notebook_note" {
                            badge("Note")
                        } else if landing.targetKind != "task" {
                            badge(landing.targetKind.capitalized)
                        }
                        if landing.statusName == "Done" {
                            badge("Done")
                        } else if landing.statusName == "Canceled" {
                            badge("Canceled")
                        }
                    }
                    Divider()
                    Text("Opens in Obsidian · nothing is written")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            } else {
                missHeader("Go To destination unavailable")
            }
        }
    }

    private var teachingLine: some View {
        Text("Add task text after the ID to create a task with this ID.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func missHeader(_ text: String) -> some View {
        Label(text, systemImage: "questionmark.circle")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func suggestionRow(_ row: CaptureGotoRow, index: Int) -> some View {
        Button {
            model.applyCaretGotoSuggestion(row)
        } label: {
            HStack(spacing: 8) {
                statusGlyph(for: row)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.text)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    HStack(spacing: 4) {
                        Text("^\(row.blockID)")
                            .foregroundStyle(.indigo)
                        Text("·")
                        Text("\(row.notePath) · line \(row.line)")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(.caption.monospaced())
                }
                Spacer(minLength: 4)
                Text("⌘\(index + 1)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(
            KeyEquivalent(Character(String(index + 1))),
            modifiers: .command
        )
        .accessibilityLabel("Use \(row.draft ?? "")")
    }

    private func destinationRow(_ row: CaptureGotoRow, locator: String?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            statusGlyph(for: row)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.text)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    if let statusName = row.statusName {
                        Text(statusName)
                    }
                    if let section = row.section {
                        if row.statusName != nil { Text("·") }
                        Text(section)
                    }
                    if row.statusName != nil || row.section != nil { Text("·") }
                    Text("^\(row.blockID)")
                        .foregroundStyle(.indigo)
                    if let locator {
                        Text("·")
                        Text(locator).foregroundStyle(.secondary)
                    }
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func statusGlyph(for row: CaptureGotoRow) -> some View {
        if row.targetKind == "task" {
            let style = CaptureEditorPalette.taskStatus(
                CapturePickerTaskStatus(symbol: row.statusSymbol, name: row.statusName)
            )
            Image(systemName: style.symbol)
                .foregroundStyle(style.color)
                .frame(width: 18)
                .accessibilityHidden(true)
        } else {
            Image(systemName: symbolName(for: row))
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
        }
    }

    private func symbolName(for row: CaptureGotoRow) -> String {
        switch row.targetKind {
        case "notebook_note": return "book.closed"
        case "heading": return "number"
        case "bullet": return "list.bullet"
        default: return "text.alignleft"
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.background.opacity(0.6), in: Capsule())
    }
}

@available(macOS 26.0, *)
private struct PickerFooterHints: View {
    @ObservedObject var model: CapturePanelModel
    @ObservedObject var completion: CaptureCompletionState

    var body: some View {
        CapturePickerKeyHints(
            source: completion.picker?.source ?? .activeTask,
            showOperatorHint: model.pickerFilterIsEmpty,
            includesClosedTasks: completion.picker?.includesClosedTasks ?? false,
            includesArchivedNotes: completion.picker?.includesArchivedNotes ?? false,
            onToggleClosedScope: (completion.picker?.source.supportsClosedTaskScope ?? false)
                ? { model.togglePickerClosedTasks() } : nil
        )
    }
}

@available(macOS 26.0, *)
private struct SimilarTasksFooterHints: View {
    @ObservedObject var model: CapturePanelModel

    var body: some View {
        HStack(spacing: 12) {
            Text(
                SimilarTasksBandPresentation.focusedFooterHint(
                    defaultAction: model.focusedSimilarDefaultAction()
                )
            )
            .font(.caption.monospaced())
            .foregroundStyle(.primary)
            Spacer(minLength: 12)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            SimilarTasksBandPresentation.focusedFooterHint(
                defaultAction: model.focusedSimilarDefaultAction()
            )
        )
    }
}

private struct CapturePanelFooter: View {
    @ObservedObject var model: CapturePanelModel
    @ObservedObject var editor: CaptureEditorState
    @ObservedObject var preview: CapturePreviewPresentationState
    @ObservedObject var publisher: SnippetPublisher
    @AccessibilityFocusState private var statusIsFocused: Bool

    private var statusLine: String {
        if model.editorLeaderPending {
            return model.editorLeaderHint
        }
        if let status = model.oneItemStatus {
            return status
        }
        if let spelling = model.spellingStatus {
            return spelling
        }
        if let duplicate = model.duplicateStatus {
            return duplicate
        }
        if !model.statusIsRefusal, let receipt = publisher.receipt, receipt.fades {
            return receipt.line
        }
        if !model.statusIsRefusal, model.statusText.isEmpty || model.statusText == "Ready",
           let message = model.idleStatusMessage
        {
            return message
        }
        return model.statusText.isEmpty ? "Ready" : model.statusText
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let receipt = publisher.receipt, !receipt.fades {
                CaptureSnippetReceiptView(
                    receipt: receipt,
                    onAction: publisher.pressAction,
                    onDismiss: publisher.dismissReceipt
                )
            }
            statusRow
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Capture actions")
    }

    private var statusRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(statusLine)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .accessibilityLabel(model.spokenStatus(statusLine))
                .accessibilityFocused($statusIsFocused)
                .onChange(of: model.successAnnouncementTick) { _, _ in
                    statusIsFocused = true
                }
                .onChange(of: model.statusAnnouncementTick) { _, _ in
                    statusIsFocused = true
                }
                .onChange(of: model.transferVerbAnnouncementTick) { _, _ in
                    guard let announcement = model.transferVerbAnnouncement else { return }
                    AccessibilityNotification.Announcement(announcement).post()
                }
                .onChange(of: model.mergeInAnnouncementTick) { _, _ in
                    guard let announcement = model.mergeInAnnouncement else { return }
                    AccessibilityNotification.Announcement(announcement).post()
                }
                .onChange(of: model.snippetFieldAnnouncementTick) { _, _ in
                    guard let indicator = model.snippetFieldIndicator else { return }
                    AccessibilityNotification.Announcement(
                        indicator.accessibilityLabel
                    ).post()
                }
            if let indicator = model.snippetFieldIndicator {
                Text(indicator.footerCapsule)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .background(.secondary.opacity(0.1), in: Capsule())
                    .accessibilityLabel(indicator.accessibilityLabel)
            }
            if let rewrite = model.bareAlbumRewrite {
                Button(rewrite.replacement) {
                    _ = model.applyDiagnosticRewrite(rewrite)
                }
                .help(
                    rewrite.label.isEmpty
                        ? "Apply Bob's suggested fix" : rewrite.label
                )
                .disabled(model.isSubmitting || model.inlinePromptVisible)
                .accessibilityLabel(
                    rewrite.label.isEmpty
                        ? "Apply suggested fix \(rewrite.replacement)"
                        : rewrite.label
                )
            }
            if let rewrite = model.saseBlockRewrite {
                Button(rewrite.label) {
                    _ = model.applyDiagnosticRewrite(rewrite)
                }
                .help(rewrite.label)
                .disabled(model.isSubmitting || model.inlinePromptVisible)
                .accessibilityLabel(rewrite.label)
            }
            if model.oneItemCanRevert {
                Button("Revert Item") {
                    model.revertHeldItem()
                }
                .help("Drops your changes to this capture and brings back the others.")
                .disabled(
                    model.oneItemIsBusy || model.isSubmitting || model.inlinePromptVisible)
            }
            Spacer(minLength: 12)
            CaptureFooterActions(values: .init(model), model: model)
                .equatable()
        }
    }
}

/// The footer buttons, redrawn only when one of `values` changes.
/// `ViewThatFits` builds and measures every button twice, which is too slow
/// to repeat for every key.
private struct CaptureFooterActions: View, Equatable {
    struct Values: Equatable {
        /// Nil hides the button.
        let templateCount: Int?
        let templateIsInDraft: Bool
        let stashCount: Int
        let shelvesDisabled: Bool
        let discardDisabled: Bool
        let discardHelp: String
        let previewDisabled: Bool?
        let openHint: CaptureOpenHintPresentation?
        let openHintRevealed: Bool
        let primaryTitle: String
        let primaryIsOverride: Bool
        let primaryEnabled: Bool

        @MainActor
        init(_ model: CapturePanelModel) {
            // The buttons act on the draft, which a prompt, a picker, or the
            // snippet card covers.
            let isBusy =
                model.isSubmitting || model.inlinePromptVisible || model.pickerShellVisible
                || model.snippetCardShellVisible || model.oneItemIsBusy
            templateCount = model.savedTemplatesFooterVisible ? model.templateShelfCount : nil
            templateIsInDraft = model.templateOrigin != nil
            stashCount = model.stashCount
            shelvesDisabled = isBusy
            discardDisabled =
                !model.hasDraft
                || model.heldDraft != nil
                || model.oneItemIsBusy
                || model.isSubmitting
                || model.taskIDPrompt?.isSaving == true
                || model.pomodoroNamePrompt?.isSaving == true
                || model.pickerShellVisible || model.snippetCardShellVisible
            discardHelp = model.discardHelp
            previewDisabled =
                model.caretGoto == nil ? !model.hasDraft || model.isPreviewing || isBusy : nil
            openHint = model.openHintChipVisible ? model.openHintPresentation : nil
            openHintRevealed = model.openHintRevealed
            primaryTitle = model.primaryActionTitle
            primaryIsOverride = model.primaryActionIsOverride
            primaryEnabled = model.primaryActionEnabled
        }
    }

    let values: Values
    /// For the buttons' actions. Everything shown comes from `values`.
    let model: CapturePanelModel

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.values == rhs.values && lhs.model === rhs.model
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(openHint: values.openHint)
            if values.openHint != nil {
                row(openHint: nil)
            }
        }
    }

    private func row(openHint: CaptureOpenHintPresentation?) -> some View {
        HStack(alignment: .center, spacing: 8) {
            if let count = values.templateCount {
                Button {
                    model.toggleTemplateShelf()
                } label: {
                    Label("Templates \(count)", systemImage: "square.stack.3d.down.right")
                }
                .help(
                    values.templateIsInDraft
                        ? "1 template is in this draft; it returns when you capture or discard"
                        : "Add a named template's tasks, or reuse a recent %t draft (Control-T)."
                )
                .disabled(values.shelvesDisabled)
            }
            Button {
                model.toggleStashPicker()
            } label: {
                Label("Stash \(values.stashCount)", systemImage: "tray")
            }
            .help("Restore a draft canceled with Control-C or left unsent at quit (Control-S).")
            .disabled(values.shelvesDisabled)
            Button("Discard") {
                model.discardDraftAndClose()
            }
            .help(values.discardHelp)
            .disabled(values.discardDisabled)
            if let isDisabled = values.previewDisabled {
                Button("Preview") {
                    model.preview()
                }
                .help(
                    "Resolves the current clipboard/history and shows the exact destination without writing anything."
                )
                .disabled(isDisabled)
            }
            if let openHint {
                openChip(openHint)
            }
            Button(values.primaryTitle) {
                model.submit(openAfterCapture: false)
            }
            .keyboardShortcut(.defaultAction)
            .tint(values.primaryIsOverride ? .orange : nil)
            .disabled(!values.primaryEnabled)
        }
    }

    private func openChip(_ presentation: CaptureOpenHintPresentation) -> some View {
        Button {
            model.submit(openAfterCapture: true)
        } label: {
            HStack(spacing: 4) {
                Text("⌃↩")
                    .font(.caption.monospaced())
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        .background.opacity(0.6),
                        in: RoundedRectangle(cornerRadius: 4)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    )
                Text("Open")
                    .font(.caption)
                Image(systemName: "arrow.up.forward")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(values.openHintRevealed ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .help(presentation.helpText)
        .accessibilityLabel(presentation.accessibilityLabel)
        .disabled(!values.primaryEnabled)
    }
}

@available(macOS 26.0, *)
private struct CaptureOpenHintCapsule: View {
    @ObservedObject var model: CapturePanelModel
    @ObservedObject var preview: CapturePreviewPresentationState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var presentation: CaptureOpenHintPresentation {
        model.openHintPresentation
    }

    private var revealed: Bool {
        model.openHintChipVisible && model.openHintRevealed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Opens in Obsidian")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(Array(presentation.rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    Image(systemName: row.symbolName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                    Text(row.label)
                        .font(.caption)
                    if let detail = row.detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let overflowText = presentation.overflowText {
                Text(overflowText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .capturePanelWellHairline(cornerRadius: 10)
        .shadow(radius: 12, y: 6)
        .fixedSize()
        .alignmentGuide(.top) { $0[.bottom] }
        .offset(y: reduceMotion || !revealed ? 0 : -4)
        .opacity(revealed ? 1 : 0)
        .animation(.easeInOut(duration: 0.16), value: revealed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@available(macOS 26.0, *)
private struct AutosizingCaptureEditor: View {
    @ObservedObject var model: CapturePanelModel
    @ObservedObject var editor: CaptureEditorState
    @ObservedObject var preview: CapturePreviewPresentationState
    var focus: FocusState<CapturePanelFocusTarget?>.Binding
    var heightPolicy: CaptureEditorHeightPolicy
    @State private var editorHeight = CaptureEditorHeightPolicy().minimumHeight
    @State private var measuredTextHeight: CGFloat = 0
    @State private var monoCharWidth: CGFloat = 0

    init(
        model: CapturePanelModel,
        preview: CapturePreviewPresentationState,
        focus: FocusState<CapturePanelFocusTarget?>.Binding,
        heightPolicy: CaptureEditorHeightPolicy
    ) {
        self.model = model
        self.editor = model.editor
        self.preview = preview
        self.focus = focus
        self.heightPolicy = heightPolicy
    }

    private var textInset: CGFloat {
        CapturePanelLayout.editorContentPadding
    }

    private var editorFont: Font {
        .system(.body, design: .monospaced)
    }

    var body: some View {
        GeometryReader { proxy in
            let wrapWidth = CapturePanelLayout.editorTextWrapWidth(editorWidth: proxy.size.width)

            ZStack(alignment: .topLeading) {
                TextEditor(text: $editor.attributedDraft, selection: $editor.editorSelection)
                    .font(editorFont)
                    .textEditorStyle(.plain)
                    // Also set on the text view by
                    // `CaptureEditorTextConfiguration`: SwiftUI turns autocorrect
                    // back on after typing unless it is off here too.
                    .autocorrectionDisabled(true)
                    .scrollContentBackground(.hidden)
                    .frame(height: max(heightPolicy.lineHeight, editorHeight - textInset * 2))
                    .padding(textInset)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .capturePanelWellHairline(cornerRadius: 8)
                    .disabled(model.isSubmitting || model.editorInputLocked)
                    .modifier(
                        CaptureFocusAdoption(
                            target: .editor,
                            request: model.focusRequest,
                            focus: focus
                        )
                    )
                    .accessibilityLabel("Capture draft")
                    .accessibilityHint(model.notebookSectionEditorHelp ?? "")
                    .help(model.notebookSectionEditorHelp ?? "")
                    .onChange(of: editor.plainDraft) { _, _ in
                        model.editorReportedTextChange(
                            cursorUTF8Offset: model.collapsedSelectionUTF8Offset())
                    }
                    .onReceive(editor.$editorSelection.dropFirst()) { selection in
                        model.editorSelectionDidChange(to: selection)
                    }

                if !model.hasDraft {
                    Text("Type to capture\u{2026}")
                        .font(editorFont)
                        .foregroundStyle(.secondary)
                        .padding(.leading, textInset + CapturePanelLayout.editorLineFragmentPadding)
                        .padding(.top, textInset + 3)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                // Ghost titles for project-note move bullets draw over the
                // editor without touching its text storage, so the submitted
                // draft is exactly what was typed. The mirror wraps exactly
                // like the editor (same font and wrap width, same insets as
                // the placeholder), and each ghost is truncated to the line's
                // remaining width so it never pushes later lines down. Any
                // keystroke hides the ghosts until the next preview lands.
                let ghosts = model.isSubmitting || model.editorInputLocked
                    ? [] : model.moveGhostTitles()
                if !ghosts.isEmpty, monoCharWidth > 0 {
                    ghostMirrorText(
                        draft: editor.plainDraft,
                        ghosts: ghosts,
                        wrapWidth: wrapWidth
                    )
                    .padding(
                        .leading,
                        textInset + CapturePanelLayout.editorLineFragmentPadding
                    )
                    .padding(.top, textInset + 3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }

                let routeAdornments = model.recordRouteAdornments()
                if !routeAdornments.isEmpty, monoCharWidth > 0 {
                    RecordRouteEmojiOverlay(
                        draft: editor.plainDraft,
                        adornments: routeAdornments,
                        wrapWidth: wrapWidth,
                        monoCharWidth: monoCharWidth,
                        lineHeight: heightPolicy.lineHeight
                    )
                    .padding(
                        .leading,
                        textInset + CapturePanelLayout.editorLineFragmentPadding
                    )
                    .padding(.top, textInset + 3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }

                // Hidden probe measuring one monospaced advance, so ghost
                // truncation divides the wrap width by the real rendered
                // character width instead of guessing it.
                Text(verbatim: "MMMMMMMMMM")
                    .font(editorFont)
                    .fixedSize()
                    .background(
                        GeometryReader { geometry in
                            Color.clear.preference(
                                key: MoveGhostCharWidthKey.self,
                                value: geometry.size.width / 10
                            )
                        }
                    )
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                sizingText(width: wrapWidth)
                    .padding(textInset)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(height: editorHeight)
        .onPreferenceChange(CaptureEditorMeasuredHeightKey.self) { measuredTextHeight in
            updateHeight(forMeasuredTextHeight: measuredTextHeight)
        }
        .onPreferenceChange(MoveGhostCharWidthKey.self) { width in
            monoCharWidth = width
        }
        .onChange(of: heightPolicy) { _, _ in
            updateHeight(forMeasuredTextHeight: measuredTextHeight)
        }
    }

    private var sizingString: String {
        editor.plainDraft + "\u{200B}"
    }

    private func sizingText(width: CGFloat) -> some View {
        Text(verbatim: sizingString)
            .font(editorFont)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading)
            .background(
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: CaptureEditorMeasuredHeightKey.self,
                        value: geometry.size.height
                    )
                }
            )
            .opacity(0)
    }

    private func updateHeight(forMeasuredTextHeight measuredTextHeight: CGFloat) {
        self.measuredTextHeight = measuredTextHeight
        let nextHeight = heightPolicy.resolvedHeight(forMeasuredTextHeight: measuredTextHeight)
        guard nextHeight != editorHeight else {
            return
        }
        editorHeight = nextHeight
    }

    /// The ghost overlay mirrors the draft invisibly and splices each ghost
    /// title, truncated to its line's remaining width, at the end of its
    /// move-bullet line. Invisible runs keep the mirror wrapping exactly
    /// like the editor; the secondary-color runs are the visible ghosts.
    private func ghostMirrorText(
        draft: String,
        ghosts: [CaptureProjectNoteMoveGhost],
        wrapWidth: CGFloat
    ) -> some View {
        Text(mirroredDraft(draft: draft, ghosts: ghosts, wrapWidth: wrapWidth))
            .font(editorFont)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: wrapWidth, alignment: .leading)
    }

    private func mirroredDraft(
        draft: String,
        ghosts: [CaptureProjectNoteMoveGhost],
        wrapWidth: CGFloat
    ) -> AttributedString {
        // Append-only construction: the clear draft runs keep the mirror
        // wrapping exactly like the editor, and each secondary ghost run
        // splices in at the end of its move-bullet line. Building forward
        // avoids index mapping between the draft and the mirror entirely.
        let charsPerLine = max(8, Int(wrapWidth / max(monoCharWidth, 1)))
        let lines = draft.split(
            separator: "\n",
            omittingEmptySubsequences: false
        ).map(String.init)
        var mirrored = AttributedString()
        var cursor = draft.startIndex
        for ghost in ghosts.sorted(by: { $0.insertionUTF8Offset < $1.insertionUTF8Offset }) {
            guard let end = utf8Offset(ghost.insertionUTF8Offset, in: draft),
                  cursor <= end
            else {
                continue
            }
            var plain = AttributedString(String(draft[cursor..<end]))
            plain.foregroundColor = .clear
            mirrored += plain
            let lineChars: Int
            if ghost.lineNumber > 0, ghost.lineNumber <= lines.count {
                lineChars = lines[ghost.lineNumber - 1].count
            } else {
                lineChars = 0
            }
            let room = max(0, charsPerLine - lineChars - 4)
            let shown: String =
                ghost.text.count <= room
                ? ghost.text
                : String(ghost.text.prefix(max(0, room - 1))) + "…"
            var suffix = AttributedString("  " + shown)
            suffix.foregroundColor = .secondary
            mirrored += suffix
            cursor = end
        }
        if cursor < draft.endIndex {
            var tail = AttributedString(String(draft[cursor...]))
            tail.foregroundColor = .clear
            mirrored += tail
        }
        return mirrored
    }

    /// Converts a UTF-8 byte offset into a string index, for the ghost
    /// insertion points Bob reports as `draft_range` byte ranges. Walks
    /// whole characters, so a mid-character offset maps to nil and the
    /// ghost is skipped instead of splitting a character.
    private func utf8Offset(_ offset: Int, in draft: String) -> String.Index? {
        guard offset >= 0 else { return nil }
        var remaining = offset
        var index = draft.startIndex
        while remaining > 0, index < draft.endIndex {
            let width = String(draft[index]).utf8.count
            guard width <= remaining else { return nil }
            remaining -= width
            index = draft.index(after: index)
        }
        return remaining == 0 ? index : nil
    }
}

/// Presentation-only type emoji at each `record_route` start. Positions
/// badges with wrapping monospace math so the overlay never mutates draft
/// bytes or copy/selection offsets.
@available(macOS 26.0, *)
struct RecordRouteEmojiOverlay: View {
    let draft: String
    let adornments: [CaptureRecordRouteAdornment]
    let wrapWidth: CGFloat
    let monoCharWidth: CGFloat
    let lineHeight: CGFloat

    var body: some View {
        let charsPerLine = max(8, Int(wrapWidth / max(monoCharWidth, 1)))
        ZStack(alignment: .topLeading) {
            ForEach(adornments) { adornment in
                if let origin = CaptureMonospaceGlyphOrigin.wrappingOrigin(
                    utf8Offset: adornment.start,
                    in: draft,
                    charsPerLine: charsPerLine
                ) {
                    Text(adornment.emoji)
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(
                            width: monoCharWidth,
                            height: lineHeight,
                            alignment: .center
                        )
                        .offset(
                            x: CGFloat(origin.column) * monoCharWidth,
                            y: CGFloat(origin.line) * lineHeight - 1
                        )
                }
            }
        }
        .frame(width: wrapWidth, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct CaptureEditorMeasuredHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct MoveGhostCharWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

@available(macOS 26.0, *)
private struct CaptureFocusAdoption: ViewModifier {
    let target: CapturePanelFocusTarget
    let request: CapturePanelFocusRequest
    var focus: FocusState<CapturePanelFocusTarget?>.Binding

    func body(content: Content) -> some View {
        content
            .focused(focus, equals: target)
            // `.task(id:)` runs after this control is installed and after the update
            // that installed it commits, so it can claim a request published in the
            // same transaction that created the control, and can re-claim one that was
            // dropped when another control resigned first responder in that
            // transaction. Its `focus.wrappedValue != target` guard also makes it a
            // no-op if an eager mirror already stored the target, so this remains an
            // editor-specific bridge rather than a general focus repair.
            .task(id: request) {
                guard request.target == target, focus.wrappedValue != target else {
                    return
                }
                focus.wrappedValue = target
                CaptureSignpost.event("focus-adopted")
            }
    }
}

@available(macOS 26.0, *)
private struct TaskIDPromptCard: View {
    @ObservedObject var model: CapturePanelModel
    @State private var blockIDFieldIsFocused = false

    private var prompt: CaptureTaskIDPromptState? {
        model.taskIDPrompt
    }

    var body: some View {
        if let prompt {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Label(wikilinkPromptTitle, systemImage: "link.badge.plus")
                        .font(.headline)
                    Spacer(minLength: 8)
                    if prompt.isSaving {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                if let subtitle = wikilinkPromptSubtitle(for: prompt) {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                taskSummary(prompt)

                HStack(spacing: 0) {
                    Text("^")
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                        .foregroundStyle(CaptureEditorPalette.color(for: .blockID))
                        .padding(.leading, 8)
                    BlockIDField(
                        text: Binding(
                            get: { model.taskIDPrompt?.authoredID ?? "" },
                            set: { model.updateTaskIDPromptBlockID($0) }
                        ),
                        isEnabled: !prompt.isSaving,
                        focusRequest: model.focusRequest,
                        focusDidChange: { blockIDFieldIsFocused = $0 }
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 6)
                }
                .background(.background.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            blockIDFieldIsFocused ? Color.accentColor.opacity(0.8) : Color.secondary.opacity(0.24),
                            lineWidth: blockIDFieldIsFocused ? 1 : 0.5
                        )
                )
                .onDisappear {
                    blockIDFieldIsFocused = false
                }

                if isIDLinkMode, !prompt.linkSuggestions.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(prompt.linkSuggestions, id: \.self) { suggestion in
                            Button {
                                model.updateTaskIDPromptBlockID(suggestion)
                            } label: {
                                Text("✦ \(suggestion)")
                                    .font(.caption)
                            }
                            .buttonStyle(.link)
                            .disabled(prompt.isSaving)
                        }
                    }
                }

                if isIDLinkMode {
                    linkInsertsText(for: prompt)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Text("Letters, numbers, and hyphens")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let error = prompt.errorMessage {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .accessibilityLabel("Block ID error: \(error)")
                }

                HStack {
                    Spacer()
                    Button("Cancel") {
                        model.cancelTaskIDPrompt()
                    }
                    .disabled(prompt.isSaving)
                    Button(linkSubmitTitle(for: prompt)) {
                        model.submitTaskIDPrompt()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.taskIDPromptCanSubmit)
                }
            }
            .padding(10)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .capturePanelWellHairline(cornerRadius: 8)
            .shadow(radius: 12, y: 6)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Add block ID")
        }
    }

    private var isTaskLink: Bool {
        guard let prompt else {
            return false
        }
        if case .taskLink = prompt.purpose {
            return true
        }
        return false
    }

    private var isDependencyPrompt: Bool {
        guard let prompt else {
            return false
        }
        if case .dependency = prompt.purpose {
            return true
        }
        if case .blockedTask = prompt.purpose {
            return true
        }
        if case .relation = prompt.purpose {
            return true
        }
        return false
    }

    private var isParentTaskPickerPrompt: Bool {
        guard let prompt else {
            return false
        }
        if case .parentTaskPicker = prompt.purpose {
            return true
        }
        return false
    }

    private var isTaskCompletePrompt: Bool {
        guard let prompt else {
            return false
        }
        if case .taskComplete = prompt.purpose {
            return true
        }
        return false
    }

    private var isWikilinkTaskPrompt: Bool {
        guard let prompt else {
            return false
        }
        if case .wikilinkTask = prompt.purpose {
            return true
        }
        return false
    }

    private var isProjectTaskMovePrompt: Bool {
        guard let prompt else {
            return false
        }
        if case .projectTaskMove = prompt.purpose {
            return true
        }
        return false
    }

    /// Either link-mode prompt (task-link, dependency, Complete, Task
    /// Wikilink, parent-task card, move card, or similar-tasks band): all show
    /// suggestion chips and the inserts line.
    private var isIDLinkMode: Bool {
        isTaskLink || isDependencyPrompt || isTaskCompletePrompt || isWikilinkTaskPrompt || isParentTaskPickerPrompt || isProjectTaskMovePrompt || isSimilarTaskPrompt
    }

    private var wikilinkPromptTitle: String {
        isWikilinkTaskPrompt ? "Add a block ID to link this task" : "Add block ID"
    }

    private func wikilinkPromptSubtitle(for prompt: CaptureTaskIDPromptState) -> String? {
        guard case .wikilinkTask(let notePath, _, _, _, _, _, _) = prompt.purpose else {
            return nil
        }
        return "Adds ^\(prompt.authoredID.isEmpty ? "id" : prompt.authoredID) to \(notePath) now."
    }

    private var isSimilarTaskPrompt: Bool {
        guard let prompt else {
            return false
        }
        if case .similarTask = prompt.purpose {
            return true
        }
        return false
    }

    private func linkSubmitTitle(for prompt: CaptureTaskIDPromptState) -> String {
        switch prompt.purpose {
        case .taskLink(_, _, _, let followUp, _):
            switch followUp {
            case .none:
                return "Add ID & Link"
            case .start:
                return "Add ID & Start"
            case .submit:
                return "Add ID & Capture"
            case .submitAndOpen:
                return "Add ID, Capture & Open"
            case .submitAndCopy:
                return "Add ID, Capture & Copy"
            }
        case .dependency(_, _, _, let followUp, _, _):
            switch followUp {
            case .submit, .submitAndOpen, .submitAndCopy:
                return "Add ID & Capture"
            case .none, .start:
                return "Add ID & Use"
            }
        case .blockedTask(_, _, _, let followUp, _):
            return followUp == .submit || followUp == .submitAndOpen || followUp == .submitAndCopy
                ? "Add ID & Capture"
                : "Add ID & Use"
        case .relation(_, _, _, let followUp, _, _, _):
            switch followUp {
            case .submit, .submitAndOpen, .submitAndCopy:
                return "Add ID & Capture"
            case .none, .start:
                return "Add ID & Use"
            }
        case .taskComplete(_, _, _, let followUp, _):
            switch followUp {
            case .submit, .submitAndOpen, .submitAndCopy:
                return "Add ID & Complete"
            case .none, .start:
                return "Add ID & Insert"
            }
        case .wikilinkTask(_, _, _, let followUp, _, _, _):
            switch followUp {
            case .submit, .submitAndOpen, .submitAndCopy:
                return "Add ID & Capture"
            case .none, .start:
                return "Add ID & Link"
            }
        case .parentTask:
            return "Add & Select"
        case .parentTaskPicker(_, _, _, let followUp, _, _):
            switch followUp {
            case .submit, .submitAndOpen, .submitAndCopy:
                return "Add ID & Capture"
            case .none, .start:
                return "Add ID & Select"
            }
        case .projectTaskMove(_, _, _, let followUp, _):
            switch followUp {
            case .submit, .submitAndOpen, .submitAndCopy:
                return "Add ID & Capture"
            case .none:
                return "Add ID & Move"
            case .start:
                return "Add ID & Move Another"
            }
        case .similarTask:
            return "Add ID & Use"
        }
    }

    private func linkInsertsLine(for prompt: CaptureTaskIDPromptState) -> String {
        let typed = prompt.authoredID.isEmpty ? "…" : prompt.authoredID
        switch prompt.purpose {
        case .taskLink(let route, _, _, let followUp, _):
            let suffix = followUp == .start ? "=" : ""
            return "Inserts @\(route):\(typed)\(suffix)"
        case .dependency(let notePath, _, _, _, _, _):
            return "Inserts &\(notePath):\(typed)"
        case .blockedTask(let notePath, _, _, _, _):
            return "Inserts *\(notePath):\(typed)"
        case .relation(let notePath, _, _, _, _, let direction, _):
            return "Inserts \(direction.leadingSigil)\(notePath):\(typed)"
        case .taskComplete(let notePath, _, _, _, _):
            return "Inserts !\(taskCompleteLocator(for: prompt, fallback: notePath)):\(typed)"
        case .wikilinkTask(_, _, _, _, _, _, let linkTarget):
            let target = linkTarget ?? prompt.candidate.linkTarget ?? prompt.candidate.locator ?? "note"
            return "Inserts [[\(target)#^\(typed)]]"
        case .parentTask:
            return ""
        case .parentTaskPicker(let route, _, _, _, _, _):
            return "Inserts @\(route)+\(typed)"
        case .projectTaskMove:
            return "Inserts \(typed)"
        case .similarTask(let route, _, _, let action, _):
            switch action {
            case .note:
                return "Inserts @\(route)+\(typed) · the ID is written now, before Return"
            case .needs:
                return "Inserts &\(route):\(typed) · the ID is written now, before Return"
            case .blocks:
                return "Inserts *\(route):\(typed) · the ID is written now, before Return"
            case .relate:
                return "Inserts ~\(route):\(typed) · the ID is written now, before Return"
            case .addTo:
                return "Updates record text"
            case .open, .discard, .unknown:
                return ""
            }
        }
    }

    /// Bob's candidate locator for the Complete ID prompt (for example
    /// `sase`), never the file name. Falls back to the stored note path for
    /// older snapshots without a locator.
    private func taskCompleteLocator(for prompt: CaptureTaskIDPromptState, fallback: String) -> String {
        if let locator = prompt.candidate.locator, !locator.isEmpty {
            return locator
        }
        return fallback
    }

    private func linkInsertsText(for prompt: CaptureTaskIDPromptState) -> Text {
        let typed = prompt.authoredID.isEmpty ? "…" : prompt.authoredID
        switch prompt.purpose {
        case .taskLink(let route, _, _, let followUp, _):
            let suffix = followUp == .start ? "=" : ""
            return Text("\(Text("Inserts @").foregroundStyle(.secondary))\(Text(route).foregroundStyle(CaptureEditorPalette.color(for: .route)))\(Text(":").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))\(Text(suffix).foregroundStyle(.secondary))")
        case .dependency(let notePath, _, _, _, _, _):
            return Text("\(Text("Inserts &").foregroundStyle(.secondary))\(Text(notePath).foregroundStyle(CaptureEditorPalette.color(for: .route)))\(Text(":").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))")
        case .blockedTask(let notePath, _, _, _, _):
            return Text("\(Text("Inserts *").foregroundStyle(CaptureEditorPalette.color(for: .blockedTaskSigil)))\(Text(notePath).foregroundStyle(CaptureEditorPalette.color(for: .route)))\(Text(":").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))")
        case .relation(let notePath, _, _, _, _, let direction, _):
            return Text("\(Text("Inserts \(direction.leadingSigil)").foregroundStyle(CaptureEditorPalette.color(for: .relationSigil)))\(Text(notePath).foregroundStyle(CaptureEditorPalette.color(for: .route)))\(Text(":").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))")
        case .taskComplete(let notePath, _, _, _, _):
            return Text("\(Text("Inserts !").foregroundStyle(.secondary))\(Text(taskCompleteLocator(for: prompt, fallback: notePath)).foregroundStyle(CaptureEditorPalette.color(for: .route)))\(Text(":").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))")
        case .wikilinkTask(_, _, _, _, _, _, let linkTarget):
            let target = linkTarget ?? prompt.candidate.linkTarget ?? prompt.candidate.locator ?? "note"
            return Text("\(Text("Inserts [[").foregroundStyle(.secondary))\(Text(target).foregroundStyle(CaptureEditorPalette.color(for: .wikilinkTarget)))\(Text("#^").foregroundStyle(CaptureEditorPalette.color(for: .wikilinkDelimiter)))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))\(Text("]]").foregroundStyle(.secondary))")
        case .parentTask:
            return Text("")
        case .parentTaskPicker(let route, _, _, _, _, _):
            return Text("\(Text("Inserts @").foregroundStyle(.secondary))\(Text(route).foregroundStyle(CaptureEditorPalette.color(for: .route)))\(Text("+").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))")
        case .projectTaskMove:
            return Text("\(Text("Inserts ").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))")
        case .similarTask(let route, _, _, let action, _):
            return similarTaskInsertsText(route: route, typed: typed, action: action)
        }
    }

    private func similarTaskInsertsText(route: String, typed: String, action: CaptureRelatedAction) -> Text {
        let suffix = Text(" · the ID is written now, before Return").foregroundStyle(.secondary)
        switch action {
        case .note:
            return Text("\(Text("Inserts @").foregroundStyle(.secondary))\(Text(route).foregroundStyle(CaptureEditorPalette.color(for: .route)))\(Text("+").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))\(suffix)")
        case .needs:
            return Text("\(Text("Inserts &").foregroundStyle(.secondary))\(Text(route).foregroundStyle(CaptureEditorPalette.color(for: .route)))\(Text(":").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))\(suffix)")
        case .blocks:
            return Text("\(Text("Inserts *").foregroundStyle(CaptureEditorPalette.color(for: .blockedTaskSigil)))\(Text(route).foregroundStyle(CaptureEditorPalette.color(for: .route)))\(Text(":").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))\(suffix)")
        case .relate:
            return Text("\(Text("Inserts ~").foregroundStyle(CaptureEditorPalette.color(for: .relationSigil)))\(Text(route).foregroundStyle(CaptureEditorPalette.color(for: .route)))\(Text(":").foregroundStyle(.secondary))\(Text(typed).foregroundStyle(CaptureEditorPalette.color(for: .blockID)))\(suffix)")
        case .addTo:
            return Text("Updates record text")
        case .open, .discard, .unknown:
            return Text("")
        }
    }

    private func taskSummary(_ prompt: CaptureTaskIDPromptState) -> some View {
        let candidate = prompt.candidate
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let symbol = candidate.statusSymbol {
                    Text("[\(symbol)]")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Text(candidate.text ?? "Selected task")
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let section = candidate.section {
                Text(section)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

@available(macOS 26.0, *)
private struct PomodoroNamePromptCard: View {
    @ObservedObject var model: CapturePanelModel
    @State private var nameFieldIsFocused = false

    private var prompt: CapturePomodoroNamePromptState? {
        model.pomodoroNamePrompt
    }

    var body: some View {
        if let prompt {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Name Pomodoro", systemImage: "square.and.pencil")
                        .font(.headline)
                    Spacer(minLength: 8)
                    if prompt.isSaving {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                pomodoroSummary(prompt)

                HStack(spacing: 0) {
                    Text("\u{2014}")
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                        .foregroundStyle(CaptureEditorPalette.color(for: .section))
                        .padding(.leading, 8)
                    PomodoroNameField(
                        text: Binding(
                            get: { model.pomodoroNamePrompt?.authoredName ?? "" },
                            set: { model.updatePomodoroNamePromptName($0) }
                        ),
                        isEnabled: !prompt.isSaving,
                        focusRequest: model.focusRequest,
                        focusDidChange: { nameFieldIsFocused = $0 }
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 6)
                }
                .background(.background.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            nameFieldIsFocused ? Color.accentColor.opacity(0.8) : Color.secondary.opacity(0.24),
                            lineWidth: nameFieldIsFocused ? 1 : 0.5
                        )
                )
                .onDisappear {
                    nameFieldIsFocused = false
                }

                if !prompt.suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Recent types")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        ScrollView(.horizontal) {
                            HStack(spacing: 6) {
                                ForEach(prompt.suggestions) { theme in
                                    Button {
                                        model.usePomodoroNameSuggestion(theme)
                                    } label: {
                                        HStack(spacing: 5) {
                                            PomodoroThemeSwatchView(
                                                hue: theme.hue,
                                                known: true,
                                                configured: theme.configured,
                                                size: 8
                                            )
                                            Text(theme.name)
                                                .font(.system(.caption, design: .monospaced))
                                                .lineLimit(1)
                                            if theme.hueSource == "pin" {
                                                Text("Pinned")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            } else if theme.hueSource == "exempt" {
                                                Text("Exempt")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            } else if theme.hueSource == "unconfigured"
                                                || theme.configured == false
                                            {
                                                Text("Not in your types")
                                                    .font(.caption2)
                                                    .foregroundStyle(
                                                        Color(nsColor: .systemOrange)
                                                    )
                                            }
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(.background.opacity(0.5), in: Capsule())
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(Color.secondary.opacity(0.24), lineWidth: 0.7)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .help("Use exact type name \(theme.name)")
                                    .accessibilityLabel(
                                        CaptureUnconfiguredThemePresentation.spokenColor(
                                            name: theme.name,
                                            hue: theme.hue,
                                            hueSource: theme.hueSource,
                                            known: true,
                                            configured: theme.configured
                                        )
                                    )
                                }
                            }
                            .padding(.vertical, 1)
                        }
                        .scrollIndicators(.hidden)
                        .accessibilityLabel("Recent type suggestions")
                    }
                } else if prompt.suggestionsLoading {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Loading recent types")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if prompt.suggestionsUnavailable {
                    Text("Recent types unavailable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let canonical = model.pomodoroNamePromptCanonicalName {
                    Text("Saves as \(canonical)")
                        .font(.caption)
                        .foregroundStyle(CaptureEditorPalette.color(for: .section))
                }

                ForEach(
                    Array(model.pomodoroNamePromptWarnings.enumerated()),
                    id: \.offset
                ) { _, warning in
                    CaptureThemeNotConfiguredCaption(warning: warning)
                }

                Text("Letters, numbers, spaces, and & ' ( ) , . / -")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let error = prompt.errorMessage {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .accessibilityLabel("Pomodoro name error: \(error)")
                }

                HStack {
                    Spacer()
                    Button("Cancel") {
                        model.cancelPomodoroNamePrompt()
                    }
                    .disabled(prompt.isSaving)
                    Button("Name & Select") {
                        model.submitPomodoroNamePrompt()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.pomodoroNamePromptCanSubmit)
                }
            }
            .padding(10)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .capturePanelWellHairline(cornerRadius: 8)
            .shadow(radius: 12, y: 6)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Name Pomodoro")
        }
    }

    private func pomodoroSummary(_ prompt: CapturePomodoroNamePromptState) -> some View {
        let candidate = prompt.candidate
        let childCount = candidate.childCount ?? 0
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let timeRange = candidate.timeRange, !timeRange.isEmpty {
                    Text(timeRange)
                        .font(.system(.callout, design: .monospaced))
                } else {
                    Text(candidate.placeholder ? "Planned" : "Unnamed Pomodoro")
                        .font(.system(.callout, design: .monospaced))
                }
            }
            Text(childCount == 0 ? "Empty" : "\(childCount) links")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

@available(macOS 26.0, *)
struct RelationLabelPromptCard: View {
    @ObservedObject var model: CapturePanelModel
    /// Height the panel can give the whole card.
    let room: CGFloat
    @State private var fieldIsFocused = false
    @State private var cardHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0

    private var prompt: CaptureRelationLabelPromptState? {
        model.relationLabelPrompt
    }

    var body: some View {
        if let prompt {
            VStack(alignment: .leading, spacing: 9) {
                if let rename = prompt.rename {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Rename “\(rename.oldName)” everywhere to")
                            .font(.headline)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if prompt.isSaving {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Rename \(rename.oldName) everywhere")
                } else if let describe = prompt.describe {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(CaptureRelationLabelQuestion.title(label: describe.label))
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if prompt.isSaving {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("🪢 Relation")
                            .font(.headline)
                        Spacer(minLength: 8)
                        keycap("~ flips")
                            .foregroundStyle(.tertiary)
                            .accessibilityLabel("Tilde flips direction")
                        if prompt.hiddenCountKnown, prompt.hiddenCount > 0 {
                            Button {
                                model.toggleRelationLabelHiddenSection()
                            } label: {
                                Text("◌ \(prompt.hiddenCount) hidden ⌃H")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(.quaternary, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(prompt.isSaving)
                            .accessibilityLabel(
                                "\(prompt.hiddenCount) hidden relation labels. Press Control H to \(prompt.showHidden ? "hide" : "show") the list."
                            )
                        }
                        if !prompt.catalogLoaded || prompt.isSaving {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }

                if prompt.isChoosing {
                    HStack(spacing: 6) {
                        Text(model.relationLabelSentenceSource)
                            .lineLimit(1)
                            .opacity(model.relationLabelCloseDimsSource ? 0.55 : 1)
                        if let label = model.relationLabelDisplayedLabel {
                            HStack(spacing: 4) {
                                if prompt.oneOff {
                                    Image(systemName: "eye.slash")
                                        .font(.caption2.weight(.medium))
                                }
                                if let effect = model.relationLabelPillEffect {
                                    Image(systemName: effect.symbolName)
                                        .font(.caption2.weight(.medium))
                                    Text(effect.capsuleText)
                                        .font(.caption2.weight(.medium))
                                }
                                Text(label)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                CaptureEditorPalette.color(
                                    for: model.relationLabelCloseEffectCategory
                                ).opacity(0.14),
                                in: Capsule()
                            )
                            .accessibilityLabel(
                                (prompt.oneOff ? "One-off relation \(label)" : "Relation \(label)")
                                    + (model.relationLabelPillEffect
                                        .map { ", \($0.capsuleText)" } ?? "")
                            )
                        }
                        Image(systemName: "arrow.right")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(model.relationLabelSentenceTarget)
                            .lineLimit(1)
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore)
                        .accessibilityLabel(model.relationLabelSentenceAccessibilityLabel)
                }

                HStack(spacing: 8) {
                    RelationLabelField(
                        text: Binding(
                            get: { model.relationLabelFieldText },
                            set: { model.updateRelationLabelField($0) }
                        ),
                        isEnabled: !prompt.isSaving,
                        focusRequest: model.focusRequest,
                        focusDidChange: { fieldIsFocused = $0 },
                        placeholder: prompt.describe == nil
                            ? RelationLabelField.labelPlaceholder
                            : CaptureRelationLabelQuestion.placeholder,
                        spokenLabel: fieldAccessibilityLabel(prompt),
                        consumeSelectAll: { model.consumeRelationLabelRenameSelectAll() }
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .accessibilityLabel(fieldAccessibilityLabel(prompt))

                    if let sentence = model.relationLabelDescribeSentence, !sentence.isEmpty {
                        Text("\(sentence.length)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(counterColor(for: sentence.level))
                            .padding(.trailing, 9)
                            .accessibilityLabel(sentence.accessibilityCount)
                    }

                    if prompt.isChoosing,
                       let badge = model.relationLabelPromptBadgeText
                    {
                        Text(badge)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(badge == "invalid" ? Color.red : Color.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.quaternary, in: Capsule())
                            .padding(.trailing, 5)
                            .accessibilityLabel("Relation label status: \(badge)")
                    }
                }
                .background(.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(
                            fieldIsFocused ? Color.accentColor.opacity(0.75) : Color.secondary.opacity(0.22),
                            lineWidth: fieldIsFocused ? 1 : 0.5
                        )
                )
                .onDisappear { fieldIsFocused = false }

                if prompt.describe != nil {
                    questionHelp
                }

                if prompt.rename != nil {
                    if let lines = model.relationLabelRenamePreviewLines {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(lines, id: \.self) { line in
                                Text(line)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            "Rename preview: \(lines.joined(separator: "; "))"
                        )
                    } else if model.relationLabelPrompt?.errorMessage == nil,
                              model.relationLabelPrompt?.noticeMessage == nil
                    {
                        Text("Previewing…")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .accessibilityLabel("Previewing the rename")
                    }
                }

                if prompt.isChoosing {
                    let twoLine = model.relationLabelRowsHaveMeanings
                    let rows = model.relationLabelPromptRowEntries
                    let hiddenRows = model.relationLabelHiddenPromptRowEntries
                    let topKey = rows.first?.id
                if !rows.isEmpty || !hiddenRows.isEmpty {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVStack(
                                alignment: .leading,
                                spacing: twoLine ? RelationLabelListHeightPolicy.rowSpacing : 3
                            ) {
                                // Refused rows share an empty replacement, so key relation rows by label.
                                ForEach(rows) { entry in
                                    let candidate = entry.candidate
                                    let label = candidate.label ?? candidate.replacement
                                    let key = entry.id
                                    let selected = prompt.selectedKey == key
                                    let ghost = model.relationLabelGhostState(forKey: key)
                                    Button {
                                        model.insertRelationLabelSuggestion(id: key)
                                    } label: {
                                        relationRowContent(
                                            candidate: candidate,
                                            label: label,
                                            query: prompt.authoredLabel,
                                            selected: selected,
                                            ghost: ghost,
                                            twoLine: twoLine,
                                            showTabTarget: selected
                                                || (prompt.selectedKey == nil && key == topKey)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(prompt.isSaving || !prompt.catalogLoaded)
                                    .opacity(prompt.catalogLoaded ? 1 : 0.45)
                                    .id(key)
                                    .accessibilityLabel(
                                        Self.rowAccessibilityLabel(
                                            candidate: candidate,
                                            label: label,
                                            selected: selected,
                                            ghost: ghost
                                        )
                                    )
                                    .accessibilityHint("Press Tab to insert this relation label")
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                }
                                if !hiddenRows.isEmpty {
                                    HStack(spacing: 8) {
                                        Text("Hidden")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                        Rectangle()
                                            .fill(Color.secondary.opacity(0.25))
                                            .frame(height: 1)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.top, 4)
                                    .accessibilityLabel("Hidden relation labels")
                                    ForEach(hiddenRows) { entry in
                                        let candidate = entry.candidate
                                        let label = candidate.label ?? candidate.replacement
                                        let key = entry.id
                                        let selected = prompt.selectedKey == key
                                        let ghost = model.relationLabelGhostState(forKey: key)
                                        Button {
                                            model.insertRelationLabelSuggestion(id: key)
                                        } label: {
                                            relationRowContent(
                                                candidate: candidate,
                                                label: label,
                                                query: prompt.authoredLabel,
                                                selected: selected,
                                                ghost: ghost,
                                                hidden: true,
                                                twoLine: twoLine,
                                                showTabTarget: selected
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(prompt.isSaving || !prompt.catalogLoaded)
                                        .opacity(prompt.catalogLoaded ? 1 : 0.45)
                                        .id(key)
                                        .accessibilityLabel(
                                            Self.rowAccessibilityLabel(
                                                candidate: candidate,
                                                label: label,
                                                selected: selected,
                                                ghost: ghost,
                                                hidden: true
                                            )
                                        )
                                        .accessibilityHint("Press Tab to insert this relation label")
                                        .accessibilityAddTraits(selected ? .isSelected : [])
                                    }
                                }
                            }
                            .padding(RelationLabelListHeightPolicy.padding)
                        }
                        .frame(
                            maxHeight: RelationLabelListHeightPolicy(
                                hasTwoLineRows: twoLine,
                                cardRoom: room,
                                cardChromeHeight: cardHeight > listHeight && listHeight > 0
                                    ? cardHeight - listHeight : nil
                            ).maximumHeight
                        )
                        .onGeometryChange(for: CGFloat.self) { geometry in
                            geometry.size.height
                        } action: { height in
                            listHeight = height
                        }
                        .background(.background.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
                        .onChange(of: prompt.selectedKey) { _, key in
                            guard let key else { return }
                            withAnimation(.easeOut(duration: 0.12)) {
                                proxy.scrollTo(key, anchor: .center)
                            }
                        }
                    }
                    .accessibilityLabel("Relation labels")
                } else if let hint = model.relationLabelPromptHint {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(hint)
                }
                } // end choose-mode rows

                if prompt.isChoosing {
                    if let inserts = model.relationLabelInsertsText {
                        Text(inserts)
                            .font(.caption)
                            .foregroundStyle(CaptureEditorPalette.color(for: .relationSigil))
                    }

                    if let slot = model.relationLabelCloseSlot {
                        Text(slot.text)
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(relationSlotColor(for: slot.style))
                            .accessibilityLabel(slot.text)
                    } else if let warning = model.relationLabelOneOffWarning {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("⚠ \(warning)")
                            Spacer(minLength: 8)
                            Text("⌃D keep visible")
                                .font(.caption2.weight(.medium))
                        }
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Warning: \(warning) Press Control D to keep visible.")
                    } else if let note = model.relationLabelAlreadyHiddenNote {
                        Text("◌ \(note)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(note)
                    }
                }

                if let notice = prompt.noticeMessage {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(notice)
                }

                HStack(spacing: 5) {
                    ForEach(
                        Array(model.relationLabelFooterItems.enumerated()),
                        id: \.offset
                    ) { _, item in
                        keycap(item.keycap)
                        Text(item.label)
                    }
                    Spacer(minLength: 0)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityLabel(
                    model.relationLabelFooterItems.map { "\($0.keycap) \($0.label)" }
                        .joined(separator: "; ")
                )

                if let error = prompt.errorMessage {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .accessibilityLabel("Relation label error: \(error)")
                }

                HStack {
                    Spacer()
                    Button(prompt.describe?.origin == .card ? "Back" : "Cancel") {
                        model.cancelRelationLabelPrompt()
                    }
                    .disabled(prompt.isSaving)
                    Button(submitTitle(prompt)) {
                        model.submitRelationLabelPrompt()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.relationLabelPromptCanSubmit)
                }
            }
            .padding(10)
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.height
            } action: { height in
                cardHeight = height
            }
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .capturePanelWellHairline(cornerRadius: 8)
            .shadow(radius: 12, y: 6)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Relation label")
        }
    }

    private func submitTitle(_ prompt: CaptureRelationLabelPromptState) -> String {
        if let describe = prompt.describe {
            return describe.origin == .card ? "Save and Link" : "Save"
        }
        return prompt.rename == nil ? "Insert" : "Rename"
    }

    private func fieldAccessibilityLabel(_ prompt: CaptureRelationLabelPromptState) -> String {
        if let describe = prompt.describe {
            return CaptureRelationLabelQuestion.title(label: describe.label)
        }
        return prompt.rename == nil
            ? RelationLabelField.labelPlaceholder : "New relation label name"
    }

    private func counterColor(for level: CaptureRelationLabelSentence.Level) -> Color {
        switch level {
        case .fits: return .secondary
        case .long: return .orange
        case .tooLong: return .red
        }
    }

    /// Everything under the sentence field: the limit, a close match, and
    /// which task "it" is.
    @ViewBuilder
    private var questionHelp: some View {
        if let limit = model.relationLabelDescribeSentence?.limitMessage {
            Text(limit)
                .font(.caption)
                .foregroundStyle(.red)
        }
        if let suggestion = model.relationLabelDescribeSuggestion {
            suggestionOffer(suggestion, row: model.relationLabelDescribeSuggestionRow)
        }
        Text(CaptureRelationLabelQuestion.help)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// `Did you mean “duplicate of”?` with the effects that label has, so ⇥
    /// never cancels or completes the task by surprise.
    private func suggestionOffer(
        _ suggestion: CaptureRelationLabelSuggestion,
        row: CaptureCompletionCandidate?
    ) -> some View {
        let detail =
            suggestion.flipsDirection
            ? CaptureRelationLabelQuestion.inverseHint(label: suggestion.label)
            : row?.description
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(CaptureRelationLabelQuestion.suggestion(label: suggestion.label))
                    .font(.callout)
                    .lineLimit(1)
                if let row {
                    relationEffectCapsules(for: row)
                }
                Spacer(minLength: 8)
                Button {
                    model.useRelationLabelSuggestion()
                } label: {
                    HStack(spacing: 5) {
                        keycap("⇥")
                        Text("use it")
                            .font(.caption)
                    }
                }
                .buttonStyle(.plain)
                .disabled(model.relationLabelPrompt?.isSaving == true)
                .accessibilityLabel("Use \(suggestion.label) instead")
            }
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// One relation row: bold match, right-aligned `N links`, the inverse
    /// phrase, the `⇥` Tab target, and the ghost or hidden treatment. From a
    /// Bob that knows descriptions, a second line holds the label's meaning
    /// and every row is the same height.
    /// Hidden rows are never red and never struck through: they wear
    /// `eye.slash` and secondary text.
    private func relationRowContent(
        candidate: CaptureCompletionCandidate,
        label: String,
        query: String,
        selected: Bool,
        ghost: Bool?,
        hidden: Bool = false,
        twoLine: Bool,
        showTabTarget: Bool
    ) -> some View {
        let effectiveHidden = ghost ?? (hidden || candidate.hidden)
        let disabled = candidate.disabledReason?.isEmpty == false
        let ghostText = ghost.map {
            $0 ? "hidden everywhere · ⌃D undo" : "visible again · ⌃D undo"
        }
        let detail =
            twoLine
            ? CaptureRelationLabelRowDetail.detail(for: candidate, ghost: ghostText) : nil
        let firstLine = HStack(spacing: 8) {
            if effectiveHidden {
                Image(systemName: "eye.slash")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            matchedLabelText(label, query: query)
                .lineLimit(1)
                .layoutPriority(1)
            if let inverse = candidate.inverse, !inverse.isEmpty {
                Text("⇄ \(inverse)")
                    .font(.caption)
                    .foregroundStyle(.quaternary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let ghostText {
                if !twoLine {
                    Text(ghostText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if hidden {
                Text("⌃D unhide")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let count = candidate.count, count > 0 {
                Text(count == 1 ? "1 link" : "\(count) links")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize()
            }
            relationEffectCapsules(for: candidate)
            if !twoLine, disabled, let reason = candidate.disabledReason,
                !candidate.cancelsSource, !candidate.completesSource,
                !candidate.offersSource
            {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if showTabTarget, !disabled {
                Text("⇥")
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.background.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
            }
        }
        return VStack(alignment: .leading, spacing: 2) {
            firstLine
            if let detail {
                Text(detail.text)
                    .font(.caption)
                    .foregroundStyle(rowDetailStyle(detail.style))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .foregroundStyle(effectiveHidden || disabled ? .secondary : .primary)
        .opacity(disabled ? 0.55 : 1)
        .padding(.horizontal, 9)
        .padding(.vertical, twoLine ? 0 : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: twoLine ? CapturePanelLayout.completionRowHeight : nil)
        .background(
            selected ? Color.accentColor.opacity(0.13) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(
                    selected ? Color.accentColor.opacity(0.7) : Color.clear,
                    lineWidth: 1
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 6))
        .help(
            [disabled ? candidate.disabledReason : nil, candidate.description]
                .compactMap { $0 }.joined(separator: "\n")
        )
    }

    private func rowDetailStyle(
        _ style: CaptureRelationLabelRowDetail.Style
    ) -> HierarchicalShapeStyle {
        style == .missing ? .tertiary : .secondary
    }

    @ViewBuilder
    private func relationEffectCapsules(for candidate: CaptureCompletionCandidate) -> some View {
        let sourceEffect = candidate.relationSourceEffect
        if let effect = sourceEffect {
            relationEffectCapsule(
                symbolName: effect.symbolName,
                text: effect.capsuleText,
                category: effect.semanticCategory
            )
        }
        if candidate.movesDependents {
            relationEffectCapsule(
                symbolName: "arrow.turn.down.right",
                text: "moves dependents",
                category: sourceEffect?.semanticCategory ?? .relationLabel
            )
        }
    }

    static func rowAccessibilityLabel(
        candidate: CaptureCompletionCandidate,
        label: String,
        selected: Bool,
        ghost: Bool?,
        hidden: Bool = false
    ) -> String {
        var parts = [label, "\(candidate.count ?? 0) links"]
        if let inverse = candidate.inverse, !inverse.isEmpty {
            parts.append("inverse \(inverse)")
        }
        if let effect = candidate.relationSourceEffect {
            parts.append(effect.capsuleText)
        }
        if candidate.movesDependents {
            parts.append("moves dependents")
        }
        if let reason = candidate.disabledReason, !reason.isEmpty {
            parts.append(reason)
        }
        if let ghost {
            parts.append(ghost ? "hidden everywhere, Control D undoes" : "visible again, Control D undoes")
        } else if hidden {
            parts.append("hidden")
        }
        if selected {
            parts.append("selected")
        }
        if let description = candidate.description {
            parts.append(description)
        } else if candidate.undescribed {
            parts.append(CaptureRelationLabelQuestion.missingDescription)
        }
        return parts.joined(separator: ", ")
    }

    private func relationEffectCapsule(
        symbolName: String,
        text: String,
        category: CaptureSemanticCategory
    ) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbolName)
                .font(.caption2.weight(.medium))
            Text(text)
                .font(.caption2.weight(.medium))
        }
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(CaptureEditorPalette.color(for: category))
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(
            CaptureEditorPalette.color(for: category).opacity(0.12),
            in: Capsule()
        )
        .accessibilityHidden(true)
    }

    private func relationSlotColor(for style: RelationSourceSlotStyle) -> Color {
        switch style {
        case .cancel:
            return CaptureEditorPalette.color(for: .relationCancelLabel)
        case .complete:
            return CaptureEditorPalette.color(for: .relationCompleteLabel)
        case .offers:
            return CaptureEditorPalette.color(for: .relationSuccessorLabel)
        case .caveat:
            return .orange
        case .muted:
            return .secondary
        }
    }

    private func matchedLabelText(_ label: String, query: String) -> Text {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let range = label.range(of: trimmed, options: [.caseInsensitive])
        else {
            return Text(label).fontWeight(trimmed.isEmpty ? .regular : .semibold)
        }
        return Text(String(label[..<range.lowerBound]))
            + Text(String(label[range])).bold()
            + Text(String(label[range.upperBound...]))
    }

    private func keycap(_ title: String) -> some View {
        Text(title)
            .font(.system(.caption2, design: .monospaced).weight(.medium))
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
    }
}

@available(macOS 26.0, *)
private struct CanceledDraftStashPicker: View {
    @ObservedObject var model: CapturePanelModel
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(alignment: .leading, spacing: CapturePanelLayout.stashPickerContentSpacing) {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: CapturePanelLayout.stashRowSpacing) {
                        ForEach(Array(model.stashEntries.enumerated()), id: \.element.id) { index, entry in
                            CanceledDraftStashRow(
                                entry: entry,
                                accelerator: CanceledDraftStash.accelerator(for: index) ?? "",
                                selected: index == model.selectedStashIndex,
                                now: Date()
                            )
                            .id(entry.id)
                            .onTapGesture {
                                model.restoreStashEntry(id: entry.id)
                            }
                        }
                    }
                    .padding(CapturePanelLayout.stashListPadding)
                }
                .frame(
                    minHeight: 0,
                    idealHeight: sizing.rowViewportHeight,
                    maxHeight: sizing.rowViewportHeight,
                    alignment: .top
                )
                .layoutPriority(0)
                .onAppear {
                    scrollSelectionIntoView(proxy)
                }
                .onChange(of: model.selectedStashIndex) { _, _ in
                    scrollSelectionIntoView(proxy)
                }
            }

            clearAllButton
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
        }
        .padding(CapturePanelLayout.stashPickerPadding)
        .frame(
            minHeight: sizing.minimumVisibleHeight,
            idealHeight: sizing.idealHeight,
            maxHeight: sizing.idealHeight,
            alignment: .topLeading
        )
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .capturePanelWellHairline(cornerRadius: 8)
        .shadow(radius: 12, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(listAccessibilityLabel)
        .accessibilityHint(
            "Use arrows, Control-N, Control-P, Return, or a shown key to restore a canceled draft. "
                + "Press Shift-D to permanently remove all retained drafts."
        )
    }

    private var clearAllButton: some View {
        Button(role: .destructive) {
            model.clearCanceledDraftStashFromPicker()
        } label: {
            HStack(spacing: 8) {
                Text("Shift-D")
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.red)
                    .frame(
                        width: CapturePanelLayout.stashClearButtonKeyWidth,
                        height: CapturePanelLayout.stashClearButtonKeyHeight
                    )
                    .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(.red.opacity(0.35), lineWidth: 0.5)
                    )
                    .accessibilityHidden(true)
                Text("Delete All")
                    .font(.caption.weight(.semibold))
                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, CapturePanelLayout.stashClearButtonHorizontalPadding)
            .padding(.vertical, CapturePanelLayout.stashClearButtonVerticalPadding)
            .frame(height: CapturePanelLayout.stashClearButtonHeight, alignment: .leading)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.red)
        .accessibilityLabel("Shift-D Delete All")
        .accessibilityHint(
            "Permanently removes all retained canceled drafts. "
                + "Lowercase d does not delete."
        )
    }

    private var sizing: CanceledDraftStashPickerHeightPolicy {
        CanceledDraftStashPickerHeightPolicy(entryCount: model.stashCount, displayScale: displayScale)
    }

    private var listAccessibilityLabel: String {
        let count = model.stashCount
        return "Canceled draft stash, \(count) \(count == 1 ? "entry" : "entries")"
    }

    private func scrollSelectionIntoView(_ proxy: ScrollViewProxy) {
        guard let entry = model.selectedStashEntry else {
            return
        }
        proxy.scrollTo(entry.id, anchor: .center)
    }
}

@available(macOS 26.0, *)
private struct CanceledDraftStashRow: View {
    let entry: CanceledDraftEntry
    let accelerator: String
    let selected: Bool
    let now: Date
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var preview: String {
        CanceledDraftStash.previewLine(for: entry.text, maxCharacters: 96)
    }

    private var metadata: String {
        CanceledDraftStash.metadataDescription(for: entry, now: now)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(accelerator)
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 24, height: 22)
                .background(.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(.secondary.opacity(0.28), lineWidth: 0.5)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(preview)
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(metadata)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)
        }
        .frame(minHeight: CapturePanelLayout.stashRowContentMinimumHeight, alignment: .topLeading)
        .padding(.horizontal, CapturePanelLayout.stashRowHorizontalPadding)
        .padding(.vertical, CapturePanelLayout.stashRowVerticalPadding)
        .background(selectionFill)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Canceled draft \(accelerator), \(preview), \(metadata)")
        .accessibilityHint("Press \(accelerator) or Return to restore this draft.")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var selectionFill: Color {
        guard selected else {
            return .clear
        }
        return Color.accentColor.opacity(colorSchemeContrast == .increased ? 0.32 : 0.18)
    }
}

@available(macOS 26.0, *)
struct SavedTemplateShelfPicker: View {
    @ObservedObject var model: CapturePanelModel
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(alignment: .leading, spacing: CapturePanelLayout.stashPickerContentSpacing) {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: CapturePanelLayout.stashRowSpacing) {
                        rows
                    }
                    .padding(CapturePanelLayout.stashListPadding)
                }
                .frame(
                    minHeight: 0,
                    idealHeight: sizing.rowViewportHeight,
                    maxHeight: sizing.rowViewportHeight,
                    alignment: .top
                )
                .layoutPriority(0)
                .onAppear {
                    scrollSelectionIntoView(proxy)
                }
                .onChange(of: model.selectedTemplateIndex) { _, _ in
                    scrollSelectionIntoView(proxy)
                }
            }

            hintRow
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
        }
        .padding(CapturePanelLayout.stashPickerPadding)
        .frame(
            minHeight: sizing.minimumVisibleHeight,
            idealHeight: sizing.idealHeight,
            maxHeight: sizing.idealHeight,
            alignment: .topLeading
        )
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .capturePanelWellHairline(cornerRadius: 8)
        .shadow(radius: 12, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(listAccessibilityLabel)
        .accessibilityHint(listAccessibilityHint)
    }

    /// Named templates, then recent ones. A group without rows has no header.
    @ViewBuilder
    private var rows: some View {
        let entries = model.templateShelfEntries
        let keys = model.templateShelfKeys
        let namedCount = entries.count - model.templateEntries.count
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            if index == 0, namedCount > 0 {
                groupHeader("Templates")
            } else if index == namedCount {
                groupHeader("Recent templates")
            }
            let selected = index == model.selectedTemplateIndex
            Group {
                switch entry {
                case .named(let template):
                    NamedTemplateShelfRow(
                        template: template, shelfKey: keys[index], selected: selected)
                case .recent(let template):
                    SavedTemplateShelfRow(
                        template: template,
                        shelfKey: keys[index],
                        selected: selected,
                        armed: model.armedDeleteTemplateID == template.id,
                        now: Date()
                    )
                }
            }
            .id(entry.id)
            .contentShape(Rectangle())
            .onTapGesture {
                model.useTemplate(at: index)
            }
        }
    }

    private func groupHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, CapturePanelLayout.stashRowHorizontalPadding)
            .frame(height: CapturePanelLayout.templateShelfGroupHeaderHeight, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var hintRow: some View {
        if model.armedDeleteTemplateID != nil {
            keycapHintRow {
                hintKeycap(
                    "⌃D",
                    action: "again to delete",
                    destructive: true,
                    accessibilityLabel: "Control-D again deletes this template"
                )
                hintKeycap(
                    "esc",
                    action: "keep",
                    accessibilityLabel: "Escape keeps it"
                )
            }
        } else if let notice = model.taskTemplatePick?.notice {
            hintText(notice)
        } else {
            keycapHintRow {
                hintKeycap("↩", action: "use", accessibilityLabel: "Return use")
                if case .recent = model.selectedTemplateEntry {
                    hintKeycap("⌃D", action: "delete", accessibilityLabel: "Control-D delete")
                }
                hintKeycap("⌃S", action: "stash", accessibilityLabel: "Control-S stash")
                hintKeycap("esc", action: "close", accessibilityLabel: "Escape close")
            }
        }
    }

    private func keycapHintRow<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 10) {
            content()
            Spacer(minLength: 8)
            Text(capacityCaption)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, CapturePanelLayout.stashClearButtonHorizontalPadding)
        .padding(.vertical, CapturePanelLayout.stashClearButtonVerticalPadding)
        .frame(height: CapturePanelLayout.stashClearButtonHeight, alignment: .leading)
    }

    private func hintText(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, CapturePanelLayout.stashClearButtonHorizontalPadding)
            .padding(.vertical, CapturePanelLayout.stashClearButtonVerticalPadding)
            .frame(height: CapturePanelLayout.stashClearButtonHeight, alignment: .leading)
    }

    private func hintKeycap(
        _ keys: String,
        action: String,
        destructive: Bool = false,
        accessibilityLabel: String? = nil
    ) -> some View {
        TemplateShelfHintKeycap(
            keys: keys,
            action: action,
            destructive: destructive,
            accessibilityLabel: accessibilityLabel
        )
    }

    private var capacityCaption: String {
        if !model.savedTemplateShelf.saving {
            return "saving off"
        }
        return "\(model.templateEntries.count) of \(model.savedTemplateShelf.capacity) recent"
    }

    private var sizing: SavedTemplateShelfPickerHeightPolicy {
        SavedTemplateShelfPickerHeightPolicy(model: model, displayScale: displayScale)
    }

    private var listAccessibilityLabel: String {
        let count = model.templateShelfCount
        return "Templates, \(count) \(count == 1 ? "entry" : "entries")"
    }

    private var listAccessibilityHint: String {
        if model.armedDeleteTemplateID != nil {
            return "Press Control-D again to delete the selected template, or Escape to keep it."
        }
        return "Use arrows, Control-N, Control-P, Return, or a shown key to use a template. "
            + "Press Control-D twice to delete a recent one."
    }

    private func scrollSelectionIntoView(_ proxy: ScrollViewProxy) {
        guard let entry = model.selectedTemplateEntry else {
            return
        }
        proxy.scrollTo(entry.id, anchor: .center)
    }
}

extension SavedTemplateShelfPickerHeightPolicy {
    @MainActor
    init(model: CapturePanelModel, displayScale: CGFloat) {
        self.init(
            namedLineCounts: model.savedTemplateShelf.named.templates.map {
                CaptureTaskTemplatePresentation(template: $0).lines.count
            },
            recentCount: model.templateEntries.count,
            displayScale: displayScale
        )
    }
}

/// The key that uses a shelf row. A row without one keeps the space, so that
/// all rows line up.
private struct TemplateShelfKeyBadge: View {
    let shelfKey: String?

    var body: some View {
        Text(shelfKey ?? "")
            .font(.system(.caption, design: .monospaced).weight(.semibold))
            .foregroundStyle(.primary)
            .frame(width: 24, height: 22)
            .background(.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(.secondary.opacity(0.28), lineWidth: 0.5)
            )
            .opacity(shelfKey == nil ? 0 : 1)
            .accessibilityHidden(true)
    }
}

/// A named template: its name, what using it does, and its tasks.
@available(macOS 26.0, *)
struct NamedTemplateShelfRow: View {
    let template: CaptureTaskTemplate
    let shelfKey: String?
    let selected: Bool
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var body: some View {
        let presentation = CaptureTaskTemplatePresentation(template: template)
        HStack(alignment: .top, spacing: 10) {
            TemplateShelfKeyBadge(shelfKey: shelfKey)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(template.name)
                        .font(.callout.weight(.semibold))
                    Spacer(minLength: 8)
                    Text(presentation.stateText)
                        .font(.callout)
                        .foregroundStyle(stateColor(presentation.tone))
                }
                .lineLimit(1)
                .frame(height: CapturePanelLayout.templateShelfNamedTitleHeight)
                ForEach(Array(presentation.lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(height: CapturePanelLayout.templateShelfNamedLineHeight)
                }
            }
        }
        .padding(.horizontal, CapturePanelLayout.stashRowHorizontalPadding)
        .padding(.vertical, CapturePanelLayout.stashRowVerticalPadding)
        .background(rowFill)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
        .accessibilityHint(presentation.accessibilityHint)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func stateColor(_ tone: CaptureTaskTemplatePresentation.Tone) -> Color {
        switch tone {
        case .adds: .pink
        case .exists: .secondary
        case .refused: .red
        }
    }

    private var rowFill: Color {
        guard selected else {
            return .clear
        }
        return Color.accentColor.opacity(colorSchemeContrast == .increased ? 0.32 : 0.18)
    }
}

@available(macOS 26.0, *)
struct SavedTemplateShelfRow: View {
    let template: CaptureSavedTemplate
    let shelfKey: String?
    let selected: Bool
    let armed: Bool
    let now: Date
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var presentation: CaptureSavedTemplatePresentation {
        CaptureSavedTemplatePresentation(
            template: template,
            key: shelfKey,
            armedForDelete: armed,
            now: now
        )
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            TemplateShelfKeyBadge(shelfKey: shelfKey)

            VStack(alignment: .leading, spacing: 3) {
                Text(attributedLine(presentation.parentLine, secondary: false))
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
                if let child = presentation.firstChildLine {
                    Text(attributedLine(child, secondary: true))
                        .font(.system(.caption, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if presentation.moreLinesCount > 0 {
                    Text("+\(presentation.moreLinesCount) more lines")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Text(presentation.metadataText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            trailingAccessory
        }
        .frame(
            minHeight: CapturePanelLayout.templateShelfRowContentMinimumHeight,
            alignment: .topLeading
        )
        .padding(.horizontal, CapturePanelLayout.stashRowHorizontalPadding)
        .padding(.vertical, CapturePanelLayout.stashRowVerticalPadding)
        .background(rowFill)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.accessibilityLabel)
        .accessibilityHint(presentation.accessibilityHint)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var trailingAccessory: some View {
        if armed {
            Text("Delete?")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.red.opacity(colorSchemeContrast == .increased ? 0.24 : 0.12), in: Capsule())
        } else {
            HStack(spacing: 3) {
                ForEach(presentation.slotDotFields, id: \.self) { field in
                    Circle()
                        .fill(CaptureEditorPalette.templateSlotColor(field: field))
                        .frame(
                            width: CapturePanelLayout.templateShelfSlotDotSize,
                            height: CapturePanelLayout.templateShelfSlotDotSize
                        )
                }
                if presentation.slotOverflowCount > 0 {
                    Text("+\(presentation.slotOverflowCount)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func attributedLine(
        _ segments: [CaptureSavedTemplateSegment],
        secondary: Bool
    ) -> AttributedString {
        var result = AttributedString()
        for segment in segments {
            var part = AttributedString(segment.text)
            if segment.category == .neutral && secondary {
                part.foregroundColor = .secondary
            } else {
                part.foregroundColor = CaptureEditorPalette.color(for: segment.category)
            }
            if segment.category.isUnderlined {
                part.underlineStyle = .single
            }
            result.append(part)
        }
        return result
    }

    private var rowFill: Color {
        if armed {
            return Color.red.opacity(colorSchemeContrast == .increased ? 0.24 : 0.12)
        }
        guard selected else {
            return .clear
        }
        return Color.accentColor.opacity(colorSchemeContrast == .increased ? 0.32 : 0.18)
    }
}

private struct TemplateShelfHintKeycap: View {
    let keys: String
    let action: String
    var destructive = false
    var accessibilityLabel: String? = nil
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var keyForeground: Color {
        destructive ? .red : .primary
    }

    private var keyFill: Color {
        if destructive {
            return .red.opacity(colorSchemeContrast == .increased ? 0.24 : 0.12)
        }
        return .secondary.opacity(0.14)
    }

    private var keyBorder: Color {
        destructive ? .red.opacity(0.35) : .secondary.opacity(0.28)
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(keys)
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .foregroundStyle(keyForeground)
                .frame(height: CapturePanelLayout.templateShelfHintKeyHeight)
                .padding(.horizontal, 6)
                .background(keyFill, in: RoundedRectangle(cornerRadius: 5))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(keyBorder, lineWidth: 0.5)
                )
            Text(action)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel ?? "\(keys) \(action)")
    }
}

@available(macOS 26.0, *)
struct CompletionList: View {
    @ObservedObject var model: CapturePanelModel
    @ObservedObject var completion: CaptureCompletionState
    /// Measured height of the directive menu's scroll content, owned by the
    /// panel view's viewport policy. Defaults to an unbound constant so
    /// hosted tests that render the list standalone keep working.
    @Binding var directiveContentHeight: CGFloat
    @Environment(\.displayScale) private var displayScale

    init(model: CapturePanelModel, directiveContentHeight: Binding<CGFloat> = .constant(0)) {
        self.model = model
        self.completion = model.completion
        self._directiveContentHeight = directiveContentHeight
    }

    var body: some View {
        VStack(spacing: 0) {
            if let menu = completion.saseMenu {
                SaseCompletionMenuView(menu: menu) { index in
                    model.selectedCompletionIndex = index
                    model.acceptSelectedCompletion()
                }
            } else if let tags = model.taskTagMenuPresentation() {
                // The TAGS menu owns its bounded row viewport and pins its
                // header and footer, so it never nests in the shared scroll.
                CaptureTaskTagMenuView(
                    presentation: tags,
                    selectedIndex: completion.selectedCompletionIndex
                ) { index in
                    completion.selectedCompletionIndex = index
                    model.acceptSelectedCompletion()
                }
            } else {
                scrollBody
            }
            if let tip = completion.presentedAliasTip, model.completionListHostsAliasTip {
                Divider()
                CaptureAliasTipRow(
                    presentation: CaptureAliasTipPresentation(tip: tip),
                    sigilColor: model.aliasTipSigilColor(for: tip)
                )
            }
        }
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .capturePanelWellHairline(cornerRadius: 8)
        .shadow(radius: 12, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(listAccessibilityLabel)
    }

    private var isDirectiveMenu: Bool {
        completion.completionResponse?.context == "directive"
            && model.taskTypeMenuPresentation() == nil
            && model.placeMenuPresentation() == nil
    }

    private var showsCompletionFooter: Bool {
        model.taskTypeMenuPresentation() == nil
            && model.placeMenuPresentation() == nil
            && (completion.completionResponse?.context == "directive"
                || completion.selectedCompletionIndex == nil)
    }

    /// Bob-scoped `@<digit>` route menu (grammar 46): its kind header and
    /// empty state. Nil for every other menu.
    private var routeScopeMenu: CaptureRouteScopeMenuPresentation? {
        completion.completionResponse.flatMap(CaptureRouteScopeMenuPresentation.init(response:))
    }

    private var scrollBody: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                if isDirectiveMenu {
                    // Eager stack: a lazy stack may not lay out offscreen
                    // rows, so its measured height can come up short. The
                    // directive menu holds at most nine rows.
                    VStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 2) {
                            scrollStackContent
                        }
                        .padding(6)
                        if showsCompletionFooter {
                            completionFooter
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        geometry.size.height
                    } action: { height in
                        updateDirectiveContentHeight(height)
                    }
                } else {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        scrollStackContent
                    }
                    .padding(6)
                    if showsCompletionFooter {
                        completionFooter
                    }
                }
            }
            .onChange(of: completion.selectedCompletionIndex) { _, index in
                if let index {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private var scrollStackContent: some View {
        // The File-under parent picker for a bare-URL reference
        // draft headers its synthesized route list so the choice
        // reads as a filing decision, not a destination edit.
        if let presentation = model.taskTypeMenuPresentation() {
            CaptureTaskTypeMenuView(
                presentation: presentation,
                selectedIndex: completion.selectedCompletionIndex
            ) { index in
                completion.selectedCompletionIndex = index
                model.acceptSelectedCompletion()
            }
        } else if let menu = model.placeMenuPresentation() {
            CapturePlaceMenuView(
                presentation: menu,
                selectedIndex: completion.selectedCompletionIndex
            ) { index in
                completion.selectedCompletionIndex = index
                model.acceptSelectedCompletion()
            }
        } else if completion.completionResponse?.context == "directive" {
            Text(CaptureCompletionMenu.directiveTitle)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
        } else if completion.fileUnderActive {
            Text("File under")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
        } else if let scope = routeScopeMenu {
            // Bob's scope label ("Albums") names the narrowed route menu;
            // a newer Bob adds its description and the digit legend.
            CaptureRouteScopeMenuHeader(scope: scope)
        }
        // Ready-to-use / Needs-block-ID grouping is specific to the `task`
        // context. The `task_type` and place menus paint their own rows.
        if model.taskTypeMenuPresentation() != nil
            || model.placeMenuPresentation() != nil
        {
            EmptyView()
        } else if completion.completionResponse?.context == "task" {
            taskGroup(title: "Ready to use", rows: taskRows(requiresBlockID: false))
            taskGroup(title: "Needs block ID", rows: taskRows(requiresBlockID: true))
        } else {
            if completion.completionResponse?.context == "work_log" {
                workLogSectionHeader
            }
            ForEach(indexedCandidates) { row in
                if let title = completionSectionTitle(for: row) {
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .padding(.horizontal, 8)
                        .padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)
                }
                completionRow(row)
            }
        }
    }

    private func updateDirectiveContentHeight(_ height: CGFloat) {
        guard height.isFinite, height >= 0 else {
            return
        }
        let scale = max(displayScale, 1)
        let rounded = (height * scale).rounded() / scale
        guard rounded != directiveContentHeight else {
            return
        }
        directiveContentHeight = rounded
    }

    private var completionFooter: some View {
        let text: String = {
            if let selected = model.selectedCompletion {
                return selected.summary ?? CaptureCompletionMenu.unselectedFooterHint
            }
            if routeScopeMenu?.isEmpty == true {
                return CaptureRouteScopeMenuPresentation.emptyStateFooterHint
            }
            return CaptureCompletionMenu.unselectedFooterHint
        }()
        return Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(text)
    }

    private var listAccessibilityLabel: String {
        let base: String
        if let menu = completion.saseMenu {
            let count = menu.rows.count
            base = "SASE suggestions, \(count) result\(count == 1 ? "" : "s")"
        } else if let presentation = model.taskTagMenuPresentation() {
            base = presentation.listAccessibilityLabel
        } else if let presentation = model.taskTypeMenuPresentation() {
            base = presentation.listAccessibilityLabel
        } else if let presentation = model.placeMenuPresentation() {
            base = presentation.listAccessibilityLabel
        } else if let scope = routeScopeMenu {
            base = scope.accessibilityLabel
        } else if let response = completion.completionResponse, !response.candidates.isEmpty {
            // Work Log rows carry no per-row label (the `USED BEFORE`
            // header names the list), so the list names its own noun.
            let contextLabel = response.context == "work_log"
                ? "Work Log"
                : model.rowContent(for: response.candidates[0]).contextLabel
            let noun = contextLabel.isEmpty ? "Completion" : contextLabel
            let count = response.candidates.count
            base = "\(noun) suggestions, \(count) result\(count == 1 ? "" : "s")"
        } else {
            base = "Completion suggestions"
        }
        if let tip = completion.presentedAliasTip, model.completionListHostsAliasTip {
            return base + " " + CaptureAliasTipPresentation(tip: tip).accessibilityLabel
        }
        return base
    }

    private var indexedCandidates: [IndexedCompletionCandidate] {
        (completion.completionResponse?.candidates ?? []).enumerated().map {
            IndexedCompletionCandidate(index: $0.offset, candidate: $0.element)
        }
    }

    private func taskRows(requiresBlockID: Bool) -> [IndexedCompletionCandidate] {
        indexedCandidates.filter { $0.candidate.requiresBlockID == requiresBlockID }
    }

    /// `USED BEFORE` header for inline Work Log recall: the pull-in recall
    /// band's icon and header type, in this list's section-header style.
    private var workLogSectionHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text("USED BEFORE")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    private func completionSectionTitle(for row: IndexedCompletionCandidate) -> String? {
        if completion.completionResponse?.context == "directive" {
            let previous = row.index > 0 ? indexedCandidates[row.index - 1].candidate : nil
            return CaptureDirectiveMenuPresentation.sectionTitle(
                group: row.candidate.group,
                previousGroup: previous?.group
            )
        }
        guard completion.completionResponse?.context == "pomodoro_name"
                || completion.completionResponse?.context == "pomodoro_start_name"
                || completion.completionResponse?.context == "pomodoro_past_name"
        else {
            return nil
        }
        let previous = row.index > 0 ? indexedCandidates[row.index - 1].candidate : nil
        // Task-theme suggestion: a suggested create row on top gets a
        // "Suggested" header instead of "Recent"; the remaining Recent
        // rows keep their own header below it.
        if row.candidate.suggested, row.candidate.createsPomodoro, row.index == 0 {
            return "Suggested"
        }
        if row.candidate.origin == "history" {
            if row.candidate.suggested {
                return previous?.suggested == true ? nil : "Suggested"
            }
            if previous?.suggested == true {
                return "Recent"
            }
            return previous?.origin == "history" ? nil : "Recent"
        }
        let isTodayRow = row.candidate.line != nil || row.candidate.requiresName
        guard isTodayRow else {
            return nil
        }
        if row.index == 0 || previous?.origin == "history" || previous?.createsPomodoro == true {
            return "Today"
        }
        return nil
    }

    @ViewBuilder
    private func taskGroup(title: String, rows: [IndexedCompletionCandidate]) -> some View {
        if !rows.isEmpty {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
            ForEach(rows) { row in
                completionRow(row)
            }
        }
    }

    private func completionRow(_ row: IndexedCompletionCandidate) -> some View {
        CompletionRow(
            content: model.rowContent(for: row.candidate),
            selected: row.index == completion.selectedCompletionIndex
        )
        .id(row.index)
        .onTapGesture {
            completion.selectedCompletionIndex = row.index
            model.acceptSelectedCompletion()
        }
    }

    private struct IndexedCompletionCandidate: Identifiable {
        let index: Int
        let candidate: CaptureCompletionCandidate

        var id: Int { index }
    }
}

/// Internal (not private) so design tests can draw rows outside the list's
/// `ScrollView`, whose content `ImageRenderer` leaves blank.
@available(macOS 26.0, *)
struct CompletionRow: View {
    let content: CompletionRowContent
    let selected: Bool
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.colorScheme) private var colorScheme

    /// Character budget for the secondary (path) line before it truncates from the middle,
    /// chosen to comfortably fit the list's fixed 430pt width alongside any badges.
    private static let secondaryMaxLength = 46

    private var tint: Color {
        if content.pastSegmentKind == "pomodoro",
           let swatch = content.themeSwatches.first
        {
            return swatch.known
                ? PomodoroHomeColor.color(for: swatch.hue, scheme: colorScheme)
                : Color(nsColor: .tertiaryLabelColor)
        }
        return CaptureEditorPalette.color(for: content.category)
    }

    @ViewBuilder
    var body: some View {
        if content.category == .saseBlockPayload {
            recipeRow
        } else {
            standardRow
        }
    }

    /// One line in the recipe's own ink. The signature gives way first.
    private var recipeRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: content.symbolName)
                .font(.caption)
                .foregroundStyle(recipeInk)
                .frame(width: 16)
                .accessibilityHidden(true)
            emphasizedPrimaryText
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(recipeInk)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(2)
            if let signature = content.secondaryText {
                Text(signature)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            if !content.contextLabel.isEmpty {
                Text(content.contextLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: CapturePanelLayout.saseRowHeight)
        .background(selected ? recipeSelectionFill : .clear)
        .overlay(alignment: .leading) {
            if selected {
                Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, 4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(content.accessibilityLabel)
        .accessibilityHint(content.accessibilityHint)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var recipeInk: Color {
        CaptureEditorPalette.saseRowColor(for: content.primaryText)
    }

    private var recipeSelectionFill: Color {
        Color.accentColor.opacity(colorSchemeContrast == .increased ? 0.32 : 0.18)
    }

    private var standardRow: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: content.symbolName)
                .foregroundStyle(tint)
                .frame(width: 16)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    ForEach(Array(content.themeSwatches.enumerated()), id: \.offset) { _, swatch in
                        PomodoroThemeSwatchView(swatch: swatch, size: 8)
                    }
                    emphasizedPrimaryText
                        .font(.system(.body, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(content.primaryTruncatesMiddle ? .middle : .tail)
                    if !content.contextLabel.isEmpty {
                        Text(content.contextLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                    }
                }

                if content.secondaryText != nil || !content.badges.isEmpty
                    || content.roleBadge != nil
                {
                    HStack(spacing: 6) {
                        if let secondaryText = content.secondaryText {
                            secondaryView(secondaryText)
                        }
                        ForEach(Array(content.badges.enumerated()), id: \.offset) { _, badge in
                            badgeView(badge)
                        }
                        if let roleBadge = content.roleBadge {
                            // Bob's task-home role, outlined like the other
                            // marker pills and uppercased like the vault's
                            // ROOT pill.
                            badgeView(roleBadge, outlined: true)
                                .textCase(.uppercase)
                        }
                    }
                }
                if let detail = content.detailText, !detail.isEmpty {
                    if let limit = content.detailLineLimit {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(limit)
                            .truncationMode(.tail)
                    } else {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Spacer(minLength: 8)

            if let outcome = content.outcomeText {
                Text(outcome)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
            }
        }
        .opacity(content.isHiddenThemeGhost || content.isDisabled ? 0.58 : 1)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(selectionFill)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(content.accessibilityLabel)
        .accessibilityHint(content.accessibilityHint)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func badgeView(_ badge: String, outlined: Bool = false) -> some View {
        let fill: Color = outlined ? Color.clear : badgeFill(for: badge)
        let stroke: Color = outlined ? tint.opacity(0.55) : badgeStroke(for: badge)
        let foreground: Color = badgeForeground(for: badge)
        return Text(badge)
            .font(.caption2)
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(fill, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(stroke, lineWidth: 0.7)
            )
            .foregroundStyle(foreground)
    }

    private func badgeFill(for badge: String) -> Color {
        if isOutlinedBadge(badge) || isWarningBadge(badge) {
            return Color.clear
        }
        return tint.opacity(0.15)
    }

    private func badgeStroke(for badge: String) -> Color {
        if isWarningBadge(badge) {
            return Color(nsColor: .systemOrange).opacity(0.7)
        }
        if isOutlinedBadge(badge) {
            return tint.opacity(0.55)
        }
        return Color.clear
    }

    private func badgeForeground(for badge: String) -> Color {
        if isWarningBadge(badge) {
            return Color(nsColor: .systemOrange)
        }
        return tint
    }

    private func isOutlinedBadge(_ badge: String) -> Bool {
        badge == "Add ID" || badge == "Name it"
            || badge.hasPrefix("+")
            || (content.pastSegmentKind == "gap" && badge == "gap")
    }

    private func isWarningBadge(_ badge: String) -> Bool {
        badge == CaptureUnconfiguredThemePresentation.createBadge
    }

    @ViewBuilder
    private func secondaryView(_ secondaryText: String) -> some View {
        let truncated = middleTruncatedPath(secondaryText, maxLength: Self.secondaryMaxLength)
        // Task-theme suggestion: tint the `●` dot with the declaring
        // note's hue; color is never the only signal because the stem
        // name stays in the text.
        if let hue = content.suggestedFromHue, truncated.contains("●") {
            let parts = truncated.components(separatedBy: "●")
            if parts.count == 2 {
                (Text(parts[0]).foregroundStyle(.secondary)
                    + Text("●").foregroundStyle(
                        PomodoroHomeColor.color(for: hue, scheme: colorScheme))
                    + Text(parts[1]).foregroundStyle(.secondary))
                    .font(.caption)
                    .lineLimit(1)
            } else {
                Text(truncated)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } else {
            Text(truncated)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var selectionFill: Color {
        guard selected else {
            return .clear
        }
        return tint.opacity(colorSchemeContrast == .increased ? 0.32 : 0.18)
    }

    private var emphasizedPrimaryText: Text {
        emphasizedCompletionName(
            content.primaryText,
            matchRange: content.primaryMatchRange,
            acceleratorRange: content.acceleratorRange
        )
    }
}

/// Bob's exact staged block: one row per `preview_rows` entry, rendered
/// verbatim at Bob's indentation, or the stitched parent/children/clip/log
/// stack for an older Bob without rows. `clip` rows carry the Clip-card tint
/// as a soft band with a clipboard glyph on the first row of each contiguous
/// clip run, reusing the block diff card's gutter pattern; `log` rows read
/// secondary; `managed` drawer headers render as headers. TODOs that Bob marked
/// read as they do in the agenda, with the count after a task's own line.
/// VoiceOver names each clip row with a "clipboard:" prefix and spells out the
/// count.
struct PreviewBlockStackView: View {
    /// Fixed gutter carrying the clipboard glyph, mirroring the block diff
    /// card so clip marks align down one column.
    private static let gutterWidth: CGFloat = 12

    let success: CaptureCommandSuccess
    var now: Date? = nil

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if success.previewRows.isEmpty {
                let taskLineMarks = CaptureTaskMark.resolveForDisplay(
                    success.marks,
                    at: now
                )
                ForEach(
                    Array(success.previewBlockLines.enumerated()),
                    id: \.offset
                ) { index, line in
                    // Without rows, Bob's marks and count belong to the task's
                    // own line, which comes first.
                    marked(
                        index == 0 ? taskLineMarks : [],
                        legacyTodo: index == 0 ? success.todo : nil
                    ) {
                        lineText(
                            line,
                            todoTokens: CapturePomodoroLineTokens.todoLine(
                                line, marks: index == 0 ? success.taskLineTodoMarks : []))
                    }
                }
            } else {
                let presented = CapturePreviewRowPresentation.present(
                    rows: success.previewRows,
                    at: now
                )
                let usesGutter = CapturePreviewRowPresentation.showsGutter(
                    for: success.previewRows
                )
                ForEach(Array(presented.enumerated()), id: \.offset) { _, row in
                    rowStack(row, usesGutter: usesGutter)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rowStack(
        _ row: CapturePreviewRowPresentation,
        usesGutter: Bool
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            if row.showsClipGlyph {
                Image(systemName: "clipboard")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: Self.gutterWidth, alignment: .center)
                    .accessibilityHidden(true)
            } else if usesGutter {
                Text("")
                    .frame(width: Self.gutterWidth, alignment: .center)
            }
            marked(row.marks, legacyTodo: row.todo) { rowText(row) }
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(isClipStyle(row.style) ? clipWash : .clear)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.spokenText)
    }

    private func isClipStyle(_ style: CapturePreviewRowPresentation.Style) -> Bool {
        if case .clip = style {
            return true
        }
        return false
    }

    private var clipWash: Color {
        ClipCardView.rowWash(contrast: contrast)
    }

    /// Task marks (or the legacy TODO pill) sit after the text, which wraps
    /// before the marks would.
    @ViewBuilder
    private func marked(
        _ marks: [CaptureTaskMark],
        legacyTodo pill: CaptureTodoPill?,
        @ViewBuilder _ text: () -> some View
    ) -> some View {
        let content = text()
        if !marks.isEmpty || pill != nil {
            TaskTitleMarksRow(marks: marks, legacyTodo: pill) {
                content
            }
        } else {
            content
        }
    }

    private func lineText(
        _ line: String, todoTokens: [CapturePomodoroLineToken]
    ) -> some View {
        (todoTokens.isEmpty ? Text(line) : TodoMarkPalette.text(todoTokens))
            .font(.system(.callout, design: .monospaced))
            .textSelection(.enabled)
    }

    @ViewBuilder
    private func rowText(_ row: CapturePreviewRowPresentation) -> some View {
        let text = lineText(row.text, todoTokens: row.todoTokens)
        switch row.style {
        case .log:
            text.foregroundStyle(.secondary)
        case .managedHeader:
            text
                .fontWeight(.semibold)
                .foregroundStyle(
                    CaptureEditorPalette.drawerHeaderColor(empty: false))
        case .managed:
            text.fontWeight(.semibold)
        case .parent, .authored, .clip:
            text
        }
    }
}

/// The preview's offer to describe a new relation label the draft spells:
/// one amber line while Bob only warns, a small card once Bob refuses the draft.
@available(macOS 26.0, *)
struct CaptureUndescribedRelationOffer: View {
    @ObservedObject var model: CapturePanelModel
    let label: String
    var refused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(CaptureRelationLabelQuestion.offer(label: label))
                    .font(refused ? .callout.weight(.semibold) : .caption)
                    .foregroundStyle(refused ? Color.primary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Button(CaptureRelationLabelQuestion.offerButton) {
                    model.describeDraftRelationLabel(label)
                }
                .controlSize(.small)
                .disabled(
                    model.relationLabelPromptVisible || model.undescribedRelation(label) == nil
                )
                .accessibilityLabel("Describe \(label)")
            }
            if refused {
                Text(CaptureRelationLabelQuestion.offerHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@available(macOS 26.0, *)
struct PreviewPane: View {
    @ObservedObject var model: CapturePanelModel
    @ObservedObject var preview: CapturePreviewPresentationState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settledPaneHeight: CGFloat?
    @State private var lastAnnouncedSimilarKeys: [String] = []

    private var paneMinimumHeight: CGFloat {
        CapturePreviewPaneHeightPolicy.minimumHeight(
            for: preview.state,
            settledHeight: settledPaneHeight
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // After Bob refused `clip_changed`, the refreshed preview says so
            // quietly; the draft is kept and nothing was written.
            if let notice = model.visibleClipChangedNotice {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "clipboard")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(notice)
            }
            switch preview.state {
            case .idle:
                if let pending = model.currentMergeInPending.flatMap({ pending in
                    CaptureMergeInPendingPresentation(
                        pending: pending,
                        targetTitle: model.currentMergeInPendingTargetTitle.map {
                            TaskDisplayText(parsing: $0)
                        }
                    )
                }) {
                    CaptureMergeInPendingCardView(presentation: pending)
                } else {
                    Text("Preview")
                        .foregroundStyle(.secondary)
                }
            case .loading:
                // First-session spinner: a held card uses `.updating` instead.
                ProgressView()
                    .controlSize(.small)
            case .ready(let response), .updating(let response):
                // `previewContent` emits sibling views; stack them like the pane's
                // VStack always did. A ZStack would paint every part on top of the others.
                VStack(alignment: .leading, spacing: 6) {
                    previewContent(response)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(preview.updatingCueVisible ? CapturePreviewHold.dimmedOpacity : 1)
                .overlay(alignment: .topTrailing) {
                    if preview.updatingCueVisible {
                        ProgressView()
                            .controlSize(.mini)
                            .accessibilityLabel("Updating preview")
                    }
                }
                .animation(previewHoldDimAnimation, value: preview.updatingCueVisible)
            case .failed(let message):
                if let pending = model.transferPendingPresentation {
                    CaptureTransferPendingCardView(presentation: pending)
                } else if let refusal = model.transferRefusalPresentation {
                    CaptureTransferRefusalCardView(presentation: refusal)
                } else if let refusal = model.mergeInRefusalPresentation {
                    CaptureMergeInRefusalCardView(presentation: refusal) { rewrite in
                        _ = model.applyDiagnosticRewrite(rewrite)
                    }
                } else if let refusal = model.recordRefusalPresentation {
                    RecordRefusalCardView(presentation: refusal)
                } else if let emptyPull = model.emptyNotePullPresentation {
                    CaptureNotePullEmptyCard(presentation: emptyPull)
                } else if let refusal = model.undescribedRelationRefusal {
                    CaptureUndescribedRelationOffer(
                        model: model, label: refusal.label, refused: true)
                } else if model.errorCode != nil {
                    // A deterministic Bob refusal shows once, here in the
                    // preview pane, with Copy Diagnostic and no Retry. Bob
                    // ends the sentence with the remedy, which a long file
                    // path can push past three lines.
                    VStack(alignment: .leading, spacing: 6) {
                        Text(message)
                            .foregroundStyle(.red)
                            .lineLimit(6)
                            .textSelection(.enabled)
                            .accessibilityLabel("Capture error: \(message)")
                        Button("Copy Diagnostic") {
                            model.copyDiagnosticToPasteboard()
                        }
                    }
                } else {
                    Text(message)
                        .foregroundStyle(.red)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
            }
        }
        .font(.callout)
        .frame(
            maxWidth: .infinity,
            minHeight: paneMinimumHeight,
            alignment: .topLeading
        )
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.height
        } action: { height in
            guard height.isFinite, height > 0 else {
                return
            }
            switch preview.state {
            case .ready, .updating, .failed:
                settledPaneHeight = height
            case .idle, .loading:
                break
            }
        }
        .padding(10)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .capturePanelWellHairline(cornerRadius: 8)
        .layoutPriority(1)
        .onAppear {
            announceSimilarTasksIfNeeded()
        }
        .onChange(of: similarTasksAnnouncementSignature) { _, _ in
            announceSimilarTasksIfNeeded()
        }
    }

    private var similarTasksAnnouncementSignature: String {
        if model.similarTasks.pending {
            return "pending"
        }
        return SimilarTasksBandPolicy.visibleItems(
            in: model.similarTasks,
            parseItems: model.similarTasksParseItems
        ).flatMap(\.rows).map(\.match.key).joined(separator: "\u{1e}")
    }

    private func announceSimilarTasksIfNeeded() {
        guard !model.similarTasks.pending else { return }
        let items = SimilarTasksBandPolicy.visibleItems(
            in: model.similarTasks,
            parseItems: model.similarTasksParseItems
        )
        let keys = SimilarTasksBandPresentation.identityKeys(items: items)
        if keys.isEmpty {
            lastAnnouncedSimilarKeys = []
            return
        }
        guard keys != lastAnnouncedSimilarKeys else { return }
        lastAnnouncedSimilarKeys = keys
        guard let text = SimilarTasksBandPresentation.settledAnnouncement(items: items) else {
            return
        }
        AccessibilityNotification.Announcement(text).post()
    }

    private var previewHoldDimAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: CapturePreviewHold.dimFadeSeconds)
    }

    /// No record for a preview that carries Bob's edit. A held preview keeps the
    /// space but not the action. Nil when Bob does not offer it.
    private func questionDecline(
        offeredBy edit: CaptureQuestionDraftEdit?
    ) -> CaptureQuestionDecline? {
        guard edit != nil else { return nil }
        return CaptureQuestionDecline(isEnabled: model.canDeclineQuestionRecord) {
            model.declineQuestionRecord()
        }
    }

    /// Sibling views with no container of their own; callers must host this
    /// in a vertical stack, never a `ZStack`.
    @ViewBuilder
    private func previewContent(_ success: CaptureCommandSuccess) -> some View {
        let captures = success.normalizedCaptures
        let keepMovingRows = captures.flatMap(\.allKeepMovingRows)
        let orderedTaskBlocks = taskBlocksForPreview(
            captures: captures,
            blocks: success.taskBlocks
        )
        let sectionInsertions = CaptureLandingBlockOrdering.sectionInsertions(
            sections: success.sectionBlocks,
            taskBlocks: orderedTaskBlocks,
            // A batch lists its merges on the captures, not at the top level.
            merges: captures.flatMap(\.merges)
        )
        let suppressRelationshipLines = captures.contains {
            !$0.dependencyUpdates.isEmpty || !$0.relationUpdates.isEmpty
                || !$0.absorbedPlainLinks.isEmpty
        }
        if captures.count > 1 || success.template != nil {
            HStack(spacing: 6) {
                Text(captures.count == 1 ? "1 capture" : "\(captures.count) captures")
                    .fontWeight(.semibold)
                    .accessibilityLabel(captures.count == 1 ? "1 capture item" : "\(captures.count) capture items")
                if let template = success.template {
                    Text(template.previewChipTitle)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.quaternary, in: Capsule())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(template.previewAccessibilityLabel)
                }
            }
        }
        if let globalDestination = success.globalDestination {
            Text("All items \u{2192} \(globalDestination.destinationLabel)")
                .fontWeight(.semibold)
                .accessibilityLabel("All items to \(globalDestination.destinationLabel)")
        }
        if let mailClose = success.mailClose {
            CaptureMailCloseBanner(report: mailClose)
        }
        if let agentTodo = success.agentTodo, agentTodo.isUsable {
            CaptureAgentTodoBanner(title: agentTodo.title)
        }
        if let question = success.questionClose {
            CaptureQuestionCloseBanner(
                question: CaptureQuestionClosePresentation(report: question),
                decline: questionDecline(offeredBy: question.declineEdit))
        }
        if let declined = success.questionDeclined {
            CaptureQuestionDeclinedBanner(
                question: CaptureQuestionDeclinedPresentation(declined: declined))
        }
        if let message = success.closeAfter?.message, !message.isEmpty {
            Text(verbatim: message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }

        // A sole transfer hosts the TODAY badge inside its card. Other
        // previews keep the shared batch-level meter above the item stack.
        let soleTransfer = captures.count == 1
            && captures.first.flatMap { CaptureTransferPresentation(capture: $0) } != nil
        if !soleTransfer {
            if let budget = CapturePlanBudgetPresentation(capture: success) {
                CapturePlanBudgetMeterRow(budget: budget)
            } else if captures.count == 1, let first = captures.first,
                      let budget = CapturePlanBudgetPresentation(capture: first)
            {
                CapturePlanBudgetMeterRow(budget: budget)
            }
        }
        if let handoff = success.agentHandoff {
            CaptureAgentPreviewLines(handoff: handoff, draft: model.plainDraft)
        }
        ForEach(
            Array(model.visibleThemeNotConfiguredWarnings(from: success).enumerated()),
            id: \.offset
        ) { _, warning in
            CaptureThemeNotConfiguredCaption(warning: warning)
        }
        ForEach(
            Array(CapturePreviewWarningRow.unresolvedBlockLinkRows(for: success).enumerated()),
            id: \.offset
        ) { _, warning in
            Text(warning.text)
                .font(.caption)
                .foregroundStyle(Color.orange)
                .textSelection(.enabled)
                .accessibilityLabel(warning.accessibilityLabel)
        }
        ForEach(CaptureUndescribedRelation.labels(in: success), id: \.self) { label in
            CaptureUndescribedRelationOffer(model: model, label: label)
        }

        // A list's bullets are separate results; one capsule heads each list and
        // its results stack beneath it without dividers. A batch with no lists
        // gets no capsule and keeps every divider.
        let listPreview = CaptureListPreview(captures: captures)
        let pastRuns: [[(index: Int, capture: CaptureCommandSuccess)]] = {
            var runs: [[(index: Int, capture: CaptureCommandSuccess)]] = []
            var current: [(index: Int, capture: CaptureCommandSuccess)] = []
            func flush() {
                if !current.isEmpty {
                    runs.append(current)
                    current = []
                }
            }
            for (idx, candidate) in captures.enumerated() {
                guard candidate.kind == "pomodoro_past",
                    candidate.pomodoroPast != nil
                else {
                    flush()
                    continue
                }
                let stackIndex = candidate.pomodoroPast?.stack.index ?? 0
                if stackIndex <= 1, !current.isEmpty {
                    flush()
                }
                current.append((idx, candidate))
            }
            flush()
            return runs
        }()
        // Planned notebook and record files pair to their items in draft order
        // by Bob's path/action identity, each file consumed once.
        let noteFilesByIndex = CaptureNotebookPresentation.pairIndexed(
            files: success.noteFiles,
            items: captures
        )
        let notebookRuns = CaptureNotebookPresentation.groupedNoteRuns(items: captures)
        let pomodoroPreview = CaptureTookPreviewBlocks.resolve(
            in: success,
            tookBinding: model.previewTookBinding
        )
        // Items whose clip rows a batch-level block shows in place.
        let blockClipItems = CaptureClipPresentation.blockClipItems(
            in: success,
            pomodoroBlocks: pomodoroPreview.visibleBlocks
        )
        let notebookStartIndices = Set(notebookRuns.compactMap(\.itemIndexes.first))
        let notebookCoveredIndices = Set(notebookRuns.flatMap(\.itemIndexes))
        let notebookGroupByStart = Dictionary(
            notebookRuns.compactMap { run in run.itemIndexes.first.map { ($0, run) } },
            uniquingKeysWith: { first, _ in first }
        )
        let pastStartIndices = Set(pastRuns.compactMap(\.first?.index))
        let pastCoveredIndices = Set(pastRuns.flatMap { $0.map(\.index) })
        let pastGroupByStart: [Int: CapturePomodoroPastPresentation.Group] = {
            var map: [Int: CapturePomodoroPastPresentation.Group] = [:]
            for run in pastRuns {
                guard let start = run.first?.index else {
                    continue
                }
                let runCaptures = run.map(\.capture)
                if let presentation = CapturePomodoroPastPresentation(
                    captures: runCaptures,
                    now: preview.markClockNow
                ),
                    let group = presentation.groups.first
                {
                    map[start] = group
                }
            }
            return map
        }()
        ForEach(Array(captures.enumerated()), id: \.offset) { index, capture in
            if (pastCoveredIndices.contains(index) && !pastStartIndices.contains(index))
                || (notebookCoveredIndices.contains(index) && !notebookStartIndices.contains(index))
            {
                EmptyView()
            } else {
                if index > 0, !listPreview.continuesGroup(at: index) {
                    Divider()
                }
                if let group = listPreview.group(startingAt: index) {
                    CaptureListGroupCapsule(group: group)
                }
                if let run = notebookGroupByStart[index] {
                    CaptureNotebookGroupedNotesPreviewView(run: run, items: captures)
                } else if let group = pastGroupByStart[index] {
                    pastGroupCard(
                        group,
                        index: index,
                        total: captures.count,
                        globalDestination: success.globalDestination,
                        pullIn: success.pullIn
                    )
                } else {
                    previewItem(
                        capture,
                        index: index,
                        total: captures.count,
                        globalDestination: success.globalDestination,
                        blocks: pomodoroPreview.visibleBlocks,
                        taskBlocks: orderedTaskBlocks,
                        planBudget: success.planBudget,
                        pullIn: success.pullIn,
                        moveChoice: success.moveChoice,
                        noteFile: noteFilesByIndex[index],
                        blockClipItems: blockClipItems
                    )
                }
            }
        }

        if let filed = success.questionFiled,
            let record = CaptureQuestionRecordPresentation(filed: filed)
        {
            CaptureQuestionRecordCard(
                record: record, decline: questionDecline(offeredBy: filed.declineEdit))
        }

        // Transfer landing cards keep Bob's task-block order. A section
        // target sits immediately before the first matching source card.
        if !orderedTaskBlocks.isEmpty || !success.sectionBlocks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(orderedTaskBlocks.enumerated()), id: \.offset) { index, block in
                    ForEach(
                        Array(sectionInsertions[index].enumerated()),
                        id: \.offset
                    ) { _, section in
                        SectionBlockView(
                            block: section,
                            dryRun: success.dryRun,
                            now: preview.markClockNow
                        ) {
                            model.requestFocus(.editor)
                        }
                    }
                    TaskBlockView(
                        block: block,
                        dryRun: success.dryRun,
                        suppressRelationshipLines: suppressRelationshipLines,
                        keepMovingRows: keepMovingRows,
                        merges: success.merges,
                        now: preview.markClockNow
                    ) {
                        model.requestFocus(.editor)
                    }
                }
                ForEach(
                    Array(sectionInsertions[orderedTaskBlocks.count].enumerated()),
                    id: \.offset
                ) { _, section in
                    SectionBlockView(
                        block: section,
                        dryRun: success.dryRun,
                        now: preview.markClockNow
                    ) {
                        model.requestFocus(.editor)
                    }
                }
            }
            .padding(.top, 4)
            .opacity(model.closePendingText != nil ? 0.6 : 1)
        }

        // A resolved single-target preview names its existing Zone 3 sase
        // block below the task blocks: highlighted while the preview
        // document is warm, neutral monospace otherwise, with the quiet
        // preload hint. Invalid blocks show Bob's diagnostics and offer no
        // preload. The card keys on this batch's own settled result, so a
        // held card for another target never paints here.
        if captures.count == 1, let item = captures.first,
            let existing = model.saseExistingBlock(for: success),
            let saseStore = model.saseLspStore
        {
            SaseExistingBlockView(
                presentation: existing,
                machineHue: existing.machine.flatMap { model.saseMachineHues[$0] },
                hint: model.sasePreloadHint(for: success),
                project: item.inferredRoute,
                store: saseStore
            )
            .padding(.top, 4)
            .opacity(model.closePendingText != nil ? 0.6 : 1)
        }

        // Batch-level Pomodoro blocks render once, after the item stack:
        // each block shows the Pomodoro's final state with Bob's cumulative
        // diff. Provisional fallback retirement blocks for a pending Took
        // close stay hidden until the user chooses a duration or skips,
        // while shared cumulative blocks defer with a clear pending-ledger
        // label. An older Bob omits `pomodoro_blocks` and renders as before.
        if !pomodoroPreview.visibleBlocks.isEmpty || !pomodoroPreview.deferredBlocks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(pomodoroPreview.visibleBlocks.enumerated()), id: \.offset) {
                    _, block in
                    PomodoroBlockView(
                        block: block,
                        dryRun: success.dryRun,
                        keepMovingRows: keepMovingRows,
                        now: preview.markClockNow
                    )
                }
                ForEach(Array(pomodoroPreview.deferredBlocks.enumerated()), id: \.offset) {
                    _, block in
                    DeferredTookPomodoroBlockView(block: block)
                }
            }
            .padding(.top, 4)
            .opacity(model.closePendingText != nil ? 0.6 : 1)
        }
    }

    /// The destination row above the preview items (`→ GOALS · next up`,
    /// `→ running GOALS 0945–1015`, `→ new Pomodoro BOB`), straight from
    /// Bob's resolved `pomodoro_link_destination` and its plan-budget
    /// `role`. Nil when Bob reported no destination.
    @ViewBuilder
    private func planDestinationRow(for capture: CaptureCommandSuccess) -> some View {
        if let text = CapturePlanBudgetPresentation.destinationRowText(
            for: capture.pomodoroLinkDestination
        ) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "timer")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(text)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .textSelection(.enabled)
                // Created destinations wear their theme pills (PT6);
                // existing names resolve against `added_theme_refs` and
                // render neutral pills until Bob ships destination refs.
                PomodoroPreviewThemePillsView(
                    name: capture.pomodoroLinkDestination?.name,
                    budget: capture.planBudget
                )
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Destination: \(text)")
        }
    }

    private func taskBlocksForPreview(
        captures: [CaptureCommandSuccess],
        blocks: [CaptureTaskBlock]
    ) -> [CaptureTaskBlock] {
        guard captures.count == 1, let capture = captures.first else {
            return blocks
        }
        return CaptureRelationshipPresentation.ownerFirstTaskBlocks(
            for: capture,
            blocks: blocks
        )
    }

    @ViewBuilder
    private func previewItem(
        _ success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        globalDestination: CaptureGlobalDestination?,
        blocks: [CapturePomodoroBlock],
        taskBlocks: [CaptureTaskBlock] = [],
        planBudget: CapturePlanBudget? = nil,
        pullIn: CapturePullIn? = nil,
        moveChoice: CaptureMoveChoice? = nil,
        noteFile: CaptureNoteFile? = nil,
        blockClipItems: Set<Int> = []
    ) -> some View {
        let isLocalOverride =
            globalDestination.map {
                !captureUsesGlobalDestination(success, $0)
        } ?? false
        if index == 0 {
            inboxRoutePreviewSummary
        }
        if let transfer = CaptureTransferPresentation(capture: success) {
            let transferOffers = success.allUnblockedRows + success.allKeepMovingRows
                + success.allRelationSuccessors
            let offerContent: AnyView? = transfer.offers.isEmpty
                ? nil
                : AnyView(
                    pullInPreviewSummary(
                        for: transferOffers,
                        pullIn: pullIn,
                        held: success.allRelationHeld,
                        check: success.allRelationCheck,
                        showsInvitation: false
                    )
                )
            CaptureTransferCardView(
                presentation: transfer,
                planBudget: total == 1 ? success.planBudget ?? planBudget : nil,
                offerContent: offerContent
            )
        } else {
            // The destination row sits above the per-kind preview item, so every
            // link landing names where its Task Link went without disturbing the
            // existing card below.
            planDestinationRow(for: success)
            if let line = model.saseMachinePreviewLine(for: success, ordinal: index + 1) {
                SaseMachinePreviewLineView(line: line)
            }
            // Project-note moves sit above the Links and Offers rows so the
            // moved tasks read before their destinations and choices.
            if let moves = CaptureProjectNoteMovePresentation(
                capture: success,
                now: preview.markClockNow
            ) {
                projectNoteMovesPreview(for: moves)
            }
            if moveChoice?.supported == true {
                ForEach((moveChoice?.slots ?? []).filter { $0.item == index + 1 }, id: \.itemLine) {
                    slot in
                    if let band = slot.copy?.band, !band.isEmpty {
                        Text("↪ " + band).font(.caption).foregroundStyle(.secondary)
                            .accessibilityLabel(band)
                    }
                }
            }
            if let notePull = success.notePull,
                let presentation = CaptureNotePullPresentation(
                    notePull: notePull,
                    group: pullIn?.groups.first(where: {
                        $0.group == "note_pull" && ($0.note == notePull.note || $0.note == nil)
                    }),
                    now: preview.markClockNow
                )
            {
                CaptureNotePullPreviewCard(presentation: presentation)
            }
            let previewOffers = success.allUnblockedRows + success.allKeepMovingRows
                + success.allRelationSuccessors
            pullInPreviewSummary(
                for: previewOffers,
                pullIn: pullIn,
                held: success.allRelationHeld,
                check: success.allRelationCheck
            )
            if let project = CaptureProjectNoteSuccessorPresentation(
                capture: success,
                now: preview.markClockNow
            ) {
                projectNoteSuccessorsPreview(for: project)
            }
            if let ref = CaptureRefPresentation(capture: success) {
                refPreviewItem(
                    ref,
                    success: success,
                    index: index,
                    total: total,
                    isLocalOverride: isLocalOverride
                )
            } else if let reset = CapturePomodoroResetPresentation(capture: success) {
                resetPreviewItem(reset, success: success, index: index, total: total)
            } else if let split = CapturePomodoroSplitPresentation(capture: success) {
                splitPreviewItem(split, index: index, total: total)
            } else if let merge = CapturePomodoroMergePresentation(capture: success) {
                mergePreviewItem(merge, index: index, total: total)
            } else if let past = CapturePomodoroPastPresentation(
                capture: success,
                now: preview.markClockNow
            ),
                      let group = past.groups.first
            {
                pastGroupCard(
                    group,
                    index: index,
                    total: total,
                    globalDestination: globalDestination,
                    pullIn: pullIn
                )
            } else if let close = CapturePomodoroClosePresentation(
                capture: success,
                now: preview.markClockNow
            ) {
                closePreviewItem(close, success: success, index: index, total: total)
            } else if CapturePomodoroStartPresentation.isSessionStart(success),
                let start = CapturePomodoroStartPresentation(
                    capture: success,
                    now: preview.markClockNow
                )
            {
                startPreviewItem(start, success: success, index: index, total: total)
            } else if let complete = CaptureTaskCompletePresentation(
                capture: success,
                tookBinding: model.previewTookBinding,
                itemIndex: index,
                now: preview.markClockNow
            ) {
                completePreviewItem(
                    complete,
                    success: success,
                    index: index,
                    total: total,
                    isLocalOverride: isLocalOverride
                )
            } else if let toggle = CaptureTogglePresentation(
                capture: success,
                now: preview.markClockNow
            ) {
                togglePreviewItem(
                    toggle,
                    success: success,
                    index: index,
                    total: total,
                    isLocalOverride: isLocalOverride
                )
            } else if let link = CapturePomodoroLinkPresentation(
                capture: success,
                now: preview.markClockNow
            ) {
                linkPreviewItem(
                    link,
                    success: success,
                    index: index,
                    total: total,
                    isLocalOverride: isLocalOverride
                )
            } else if let linkGuard = CaptureLinkGuardPresentation(capture: success) {
                linkGuardPreviewItem(
                    linkGuard,
                    success: success,
                    index: index,
                    total: total,
                    isLocalOverride: isLocalOverride
                )
            } else if CaptureNotebookPresentation.isNotebook(success) {
                CaptureNotebookPreviewView(item: success, file: noteFile)
                    .id("notebook-note-\(success.relativeTarget)-\(noteFile?.action ?? "item")")
            } else if success.kind == "record_note" || success.kind == "record_update" {
                recordNotePreviewItem(
                    success,
                    noteFile: noteFile,
                    index: index,
                    total: total,
                    isLocalOverride: isLocalOverride,
                    blocks: blocks,
                    taskBlocks: taskBlocks
                )
            } else {
                standardPreviewItem(
                    success,
                    index: index,
                    total: total,
                    isLocalOverride: isLocalOverride,
                    blocks: blocks,
                    taskBlocks: taskBlocks
                )
            }

            // The move hint is a muted one-liner under the project card for a
            // project-note draft with no move bullets whose parent still has
            // movable open tasks. It renders after the kind card so the card
            // itself stays the first thing a move-less draft shows.
            if let hint = CaptureProjectNoteMoveHintPresentation(
                capture: success, moveChoiceSupported: moveChoice?.supported == true
            ) {
                Text(hint.hintText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityLabel(hint.previewAccessibilitySummary)
            }

            // The Clip card belongs to this item, so every `%c` in a batch
            // renders its own clipboard provenance beneath its own card. When
            // Bob's preview or block rows already show the clip text where it
            // lands, the card keeps the target and media but not the text.
            if let clip = CaptureClipPresentation(
                capture: success,
                textShownInPlace: CaptureClipPresentation.textShownInPlace(
                    capture: success,
                    itemIndex: index,
                    previewStackShown: standardStackShowsPreviewRows(
                        success,
                        blocks: blocks,
                        taskBlocks: taskBlocks,
                        noteFile: noteFile
                    ),
                    blockClipItems: blockClipItems
                )
            ) {
                ClipCardView(clip: clip)
            }
        }
    }

    @ViewBuilder
    private var inboxRoutePreviewSummary: some View {
        if let summary = CaptureInboxRoutePresentation.previewSummary(
            candidates: model.previewInboxRoute?.candidates ?? []
        ) {
            HStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.up")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(summary)
        }
    }

    @ViewBuilder
    private func pullInPreviewSummary(
        for items: [TaskCompleteUnblocked],
        pullIn: CapturePullIn? = nil,
        held: [CaptureRelationHeld] = [],
        check: String? = nil,
        showsInvitation: Bool = true
    ) -> some View {
        if pullIn?.choice == "none" {
            EmptyView()
        } else {
            let dedupedOffers: [TaskCompleteUnblocked] = {
                var seen = Set<String>()
                return items.filter { item in
                    guard let key = item.offer?.key, !key.isEmpty else {
                        return false
                    }
                    return seen.insert(key).inserted
                }
            }()
            let hasRequirements = pullIn?.hasSelectableRequirements == true
            if !dedupedOffers.isEmpty || hasRequirements {
                let rows = dedupedOffers.map { item in
                    CapturePullInChoiceRow(
                        offerRow: item,
                        blockedRow: nil,
                        group: item.offer?.group ?? "",
                        project: item.offer?.project
                    )
                }
                let grouped = CapturePullInChoiceState(
                    draftSnapshot: "",
                    processClientIdentity: "",
                    openAfterCapture: false,
                    priorityRollSeed: "",
                    generation: 0,
                    requestID: nil,
                    pullIn: pullIn ?? CapturePullIn(supported: true, offerCount: rows.count),
                    planBudget: nil,
                    rows: rows,
                    highlightedKey: nil
                )
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(grouped.sections) { section in
                        HStack(spacing: 6) {
                            Image(systemName: section.glyph)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Text(section.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if let tag = section.contrastTag {
                                Text(tag)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        if let caption = section.caption {
                            Text(caption)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let fold = section.foldText {
                            Text(fold)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        ForEach(section.requirementRows, id: \.offer.key) { row in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("Req \(row.offer.n)")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(row.req.text)
                                    .font(.callout)
                                    .lineLimit(1)
                            }
                        }
                        ForEach(section.rows) { row in
                            let rowMarks = row.resolvedMarks(at: preview.markClockNow)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("Offer \(row.offerNumber ?? 0)")
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                    TaskTitleMarksRow(marks: rowMarks) {
                                        Text(row.text)
                                            .font(.callout)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    }
                                    .layoutPriority(1)
                                    Spacer(minLength: 4)
                                    if let destination = row.destinationText, !destination.isEmpty {
                                        Text(destination)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                            .frame(minWidth: 36, alignment: .trailing)
                                    }
                                    if row.needsBlockID {
                                        Text("needs ^id")
                                            .font(.caption)
                                            .foregroundStyle(.orange)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                }
                                if let detail = row.detailText {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(
                                row.accessibilityLabel(
                                    title: row.text,
                                    at: preview.markClockNow
                                )
                            )
                        }
                    }
                    if showsInvitation {
                        Text("↩ choose what to pull in")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Press Return to choose what to pull in")
                    }
                }
                .padding(.leading, 20)
                .accessibilityElement(children: .combine)
            } else {
                let heldRows = CaptureRelationHeldPresentation.heldNoticeRows(
                    for: held,
                    at: preview.markClockNow
                )
                let uncertaintyLine = CaptureRelationHeldPresentation.uncertaintyNotice(
                    check: check,
                    held: held
                )
                if !heldRows.isEmpty || uncertaintyLine != nil {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(heldRows.enumerated()), id: \.offset) { _, notice in
                            TaskTitleMarksRow(marks: notice.marks) {
                                Text(notice.text)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(notice.accessibilityLabel)
                        }
                        if let uncertaintyLine {
                            Text(uncertaintyLine)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, 20)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder
    private func projectNoteSuccessorsPreview(
        for presentation: CaptureProjectNoteSuccessorPresentation
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "folder.badge.plus")
                    .foregroundStyle(.brown)
                    .accessibilityHidden(true)
                Text(presentation.contextText)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if presentation.successors.isEmpty {
                if presentation.showsNoOpenTasksMessage {
                    Text("No open tasks to offer")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                let count = presentation.successors.count
                let noun = count == 1 ? "task" : "tasks"
                HStack(spacing: 6) {
                    Text("Offers \(count) \(noun)")
                        .font(.caption.weight(.semibold))
                    Spacer(minLength: 4)
                    Text("↩ choose what to pull in")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Offers \(count) \(noun). Press Return to choose what to pull in")
                pullInPreviewSummary(for: presentation.successors, showsInvitation: false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.previewAccessibilitySummary)
    }

    @ViewBuilder
    private func projectNoteMovesPreview(
        for presentation: CaptureProjectNoteMovePresentation
    ) -> some View {
        // The moves band renders Bob's resolved `moved_tasks` rows above
        // the Links and Offers bands: one row per moved task with its
        // status glyph, title, `^id`, and Bob's detail, plus the repair
        // footer when Bob repaired links. No Swift-side move math, only
        // Bob's rows and wording.
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(presentation.headerText)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
            }
            ForEach(
                Array(presentation.movedTasks.enumerated()),
                id: \.offset
            ) { _, task in
                if task.marks.isEmpty {
                    Text(
                        "\(task.glyph) \(task.text) ^\(task.blockID)"
                            + (task.detail.map { " · \($0)" } ?? "")
                    )
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(2)
                    .textSelection(.enabled)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        TaskTitleMarksRow(marks: task.marks) {
                            Text("\(task.glyph) \(task.text)")
                                .font(.system(.callout, design: .monospaced))
                                .lineLimit(2)
                                .textSelection(.enabled)
                        }
                        Spacer(minLength: 4)
                        Text(
                            "^\(task.blockID)" + (task.detail.map { " · \($0)" } ?? "")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .textSelection(.enabled)
                    }
                }
            }
            if let footer = presentation.repairFooterText {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.previewAccessibilitySummary)
    }

    @ViewBuilder
    private func resetPreviewItem(
        _ reset: CapturePomodoroResetPresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int
    ) -> some View {
        // The reset card renders Bob's resolved `pomodoro_reset` object
        // exactly as the presentation words it: no Swift-side clock or ledger
        // math, no completed/started-task counts, no early/overrun badge.
        let sessionTint = CaptureEditorPalette.color(for: .pomodoroStart)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if total > 1 {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "arrow.counterclockwise.circle.fill")
                    .foregroundStyle(sessionTint)
                    .accessibilityHidden(true)
                Text(reset.title)
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(reset.destinationText)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }
            if let moved = reset.movedText {
                Text(moved)
                    .foregroundStyle(.secondary)
            }
            if let viaText = reset.viaText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: reset.variant == .newTask ? "plus.circle" : "link")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(viaText)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
            }
            Text(reset.entryLine)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .textSelection(.enabled)
            Text("Now the first future Pomodoro with its contents kept")
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(reset.accessibilitySummary)
    }

    @ViewBuilder
    private func splitPreviewItem(
        _ split: CapturePomodoroSplitPresentation,
        index: Int,
        total: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if total > 1 {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "scissors")
                    .foregroundStyle(CaptureEditorPalette.color(for: .pomodoroStart))
                    .accessibilityHidden(true)
                Text(split.before)
                    .fontWeight(.semibold)
                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(split.after)
                    .fontWeight(.semibold)
                PomodoroThemePillView(
                    name: split.base.name,
                    swatch: CaptureThemeSwatch(split.base)
                )
                Spacer(minLength: 4)
            }
            if let destinationText = split.destinationText {
                Text(destinationText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            ForEach(Array(split.createdRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 7) {
                    Image(systemName: "arrow.turn.down.right")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    PomodoroThemePillView(
                        name: row.type.name,
                        swatch: CaptureThemeSwatch(row.type)
                    )
                    Text(
                        row.movedLinks == 0
                            ? "no links"
                            : "\(row.movedLinks) link\(row.movedLinks == 1 ? "" : "s")"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    if row.line > 0 {
                        Text("line \(row.line)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if split.stayedLinks > 0 {
                Text("\(split.stayedLinks) links stay under \(split.after)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(split.previewAccessibilitySummary)
    }

    @ViewBuilder
    private func mergePreviewItem(
        _ merge: CapturePomodoroMergePresentation,
        index: Int,
        total: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if total > 1 {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "arrow.triangle.merge")
                    .foregroundStyle(CaptureEditorPalette.color(for: .pomodoroStart))
                    .accessibilityHidden(true)
                Text(merge.before)
                    .fontWeight(.semibold)
                if merge.sourceIsImplied {
                    Text("Current")
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(.pink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.pink.opacity(0.15), in: Capsule())
                        .accessibilityHidden(true)
                }
                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(merge.after)
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
            }
            if let destinationText = merge.destinationText {
                Text(destinationText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if let hint = merge.teachingHint {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "number.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(mergeHintText(hint))
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }
            ForEach(Array(merge.absorbedRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 7) {
                    Image(systemName: "arrow.turn.down.right")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    PomodoroThemePillView(
                        name: row.name,
                        swatch: CaptureThemeSwatch(
                            CapturePomodoroThemeRef(
                                key: row.name.lowercased(),
                                name: row.name,
                                known: false
                            )
                        )
                    )
                    if row.isNext {
                        Text("Next")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundStyle(.pink)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.pink.opacity(0.15), in: Capsule())
                            .accessibilityHidden(true)
                    }
                    let movedLineNoun = row.movedLines == 1 ? "line" : "lines"
                    Text("\(row.movedLines) \(movedLineNoun) moved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if row.droppedDuplicates > 0 {
                        let duplicate = row.droppedDuplicates == 1 ? "duplicate" : "duplicates"
                        Text("\(row.droppedDuplicates) \(duplicate) dropped")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if row.fromLine > 0 {
                        Text("from line \(row.fromLine)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(merge.previewAccessibilitySummary)
    }

    @ViewBuilder
    private func closePreviewItem(
        _ close: CapturePomodoroClosePresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int
    ) -> some View {
        // The close card renders Bob's resolved `pomodoro_close` object exactly
        // as the presentation words it: no Swift-side clock or ledger math.
        // The badge, transition, and tag never shrink; at narrow widths the
        // locator truncates first, then the one-line task title.
        let sessionTint = CaptureEditorPalette.color(for: .pomodoroStart)
        let logTint = CaptureEditorPalette.color(for: .pomodoroCloseLog)
        // A pending list previews the trimmed draft: the card stays live but
        // dimmed, and Close is disabled until a task number is typed.
        let isPending = model.closePendingText != nil
        let showsBadges = close.taskRows.contains { $0.index != nil }
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if total > 1 {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "stop.circle.fill")
                    .foregroundStyle(sessionTint)
                    .accessibilityHidden(true)
                Text(close.title)
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
                HStack(spacing: 0) {
                    Text(close.sessionPlannedText)
                        .font(.system(.callout, design: .monospaced))
                        .fontWeight(.semibold)
                    if let change = close.sessionChangeText {
                        Text(" \(change)")
                            .font(.system(.callout, design: .monospaced))
                            .fontWeight(.semibold)
                            .foregroundStyle(sessionTint)
                    }
                }
                .lineLimit(1)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(close.destinationText)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
                if let sizeChipText = close.sizeChipText {
                    Text(sizeChipText)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(sessionTint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.quaternary, in: Capsule())
                        .accessibilityHidden(true)
                } else {
                    Text(close.timingText)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(closeTimingChipColor(close.timingTone))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.quaternary, in: Capsule())
                }
            }

            if let closedNameText = close.closedNameText {
                Text(closedNameText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if !close.shedTypes.isEmpty {
                HStack(spacing: 6) {
                    Text("Shed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(Array(close.shedTypes.enumerated()), id: \.offset) { _, theme in
                        PomodoroThemePillView(
                            name: theme.name,
                            swatch: CaptureThemeSwatch(theme)
                        )
                    }
                }
            }

            if let viaText = close.viaText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(
                        systemName: close.variant == .newTask
                            ? "plus.circle" : "link"
                    )
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    Text(viaText)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
            }
            if let droppedChip = close.droppedDependenciesChip {
                Text(droppedChip)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }

            if close.taskRows.isEmpty {
                Text(close.emptyText)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(close.visibleTaskRows.enumerated()), id: \.offset) {
                        _, row in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if showsBadges {
                                    closeNumberBadge(for: row)
                                }
                                closeTaskGlyph(for: row)
                                TaskTitleMarksRow(marks: row.marks) {
                                    Text(row.displayTitle.text)
                                        .strikethrough(row.isStruck)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .textSelection(.enabled)
                                }
                                .layoutPriority(1)
                                if let tag = row.tag {
                                    Text(tag)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                Spacer(minLength: 4)
                                if !row.locatorText.isEmpty {
                                    Text(row.locatorText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .frame(minWidth: 36, alignment: .trailing)
                                        .textSelection(.enabled)
                                }
                            }
                            ForEach(
                                Array(row.typedWorkLogPreviews.enumerated()),
                                id: \.offset
                            ) { index, entry in
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Image(systemName: "square.and.pencil")
                                        .foregroundStyle(logTint)
                                        .accessibilityHidden(true)
                                    Text(entry)
                                        .font(.callout)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .textSelection(.enabled)
                                }
                                let details =
                                    index < row.typedWorkLogDetails.count
                                    ? row.typedWorkLogDetails[index] : []
                                ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
                                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                                        Image(systemName: "square.and.pencil")
                                            .foregroundStyle(.clear)
                                            .accessibilityHidden(true)
                                        Text(detail)
                                            .font(.callout)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                            ForEach(
                                Array(row.workLogPreviews.enumerated()),
                                id: \.offset
                            ) { _, entry in
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Image(systemName: "square.and.pencil")
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                    Text(entry)
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .textSelection(.enabled)
                                }
                            }
                            if let warning = row.warning {
                                Text(warning)
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                    .textSelection(.enabled)
                            }
                            if let caption = row.caption {
                                if row.outcome == .parked {
                                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                                        Image(systemName: "pause.circle")
                                            .foregroundStyle(.teal)
                                            .accessibilityHidden(true)
                                        Text(caption)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .textSelection(.enabled)
                                    }
                                } else {
                                    Text(caption)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        .opacity(row.isDimmed ? 0.5 : 1)
                    }
                    if close.overflowTaskCount > 0 {
                        Text("+\(close.overflowTaskCount) more")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if close.unblockedRows.contains(where: { $0.kind != .offered })
                || !close.stillBlockedRows.isEmpty
            {
                // The Unblocked section under the task rows, with the same
                // row views as the `!` card: destination capsules and
                // minted-ID captions on linked rows, reason captions on
                // recovered rows, muted rows for what stays blocked.
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "lock.open.fill")
                            .foregroundStyle(.green)
                            .accessibilityHidden(true)
                        Text("Unblocked")
                            .fontWeight(.semibold)
                            .textSelection(.enabled)
                    }
                    ForEach(Array(close.unblockedRows.filter { $0.kind != .offered }.enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "lock.open.fill")
                                    .foregroundStyle(row.kind == .linked ? .green : .secondary)
                                    .accessibilityHidden(true)
                                TaskTitleMarksRow(marks: row.marks) {
                                    Text(row.transitionText)
                                        .font(.system(.callout, design: .monospaced))
                                        .textSelection(.enabled)
                                }
                                Spacer(minLength: 4)
                                if let destination = row.destinationText {
                                    Text(destination)
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.green)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(.quaternary, in: Capsule())
                                        .fixedSize()
                                }
                                if row.isInbox {
                                    Text("inbox")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(.quaternary, in: Capsule())
                                        .fixedSize()
                                }
                                Text(row.locatorText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .textSelection(.enabled)
                            }
                            if let caption = row.captionText {
                                Text(caption)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    ForEach(Array(close.stillBlockedRows.enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "lock.fill")
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                                TaskTitleMarksRow(marks: row.marks) {
                                    Text(row.text)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                                Spacer(minLength: 4)
                                Text(row.locatorText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .textSelection(.enabled)
                            }
                            Text(row.captionText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // The teaching hint (before a selection is typed), the outcome
            // summary (after), or the pending notice (while a list dangles):
            // one caption row under the task rows.
            if let pending = model.closePendingText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "number.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(pending)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } else if let summary = close.selectionSummary {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "list.number")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } else if let hint = close.teachingHint {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "number.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    // Example tokens share the editor span colors of the
                    // badges they select; prose stays secondary.
                    Text(
                        hint.tokens.map { token in
                            var part = AttributedString(token.text)
                            part.foregroundColor = token.category == .neutral
                                ? .secondary
                                : CaptureEditorPalette.color(for: token.category)
                            return part
                        }.reduce(AttributedString()) { $0 + $1 }
                    )
                    .font(.caption)
                    .textSelection(.enabled)
                }
            }

            if let notesText = close.notesText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "text.alignleft")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(notesText)
                        .foregroundStyle(.secondary)
                }
            }

            if let nextText = close.nextText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "arrow.turn.down.right")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(nextText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            ForEach(Array(close.warnings.enumerated()), id: \.offset) { _, warning in
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(isPending ? 0.6 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            isPending ? "\(close.accessibilitySummary), \(model.closePendingText ?? "")"
                : close.accessibilitySummary
        )
    }

    /// One chronological Record past work card per past stack. Bob resolves
    /// every window, trim, task effect, and successor offer; the card renders
    /// them verbatim with no Swift-side clock or ledger math. Each member
    /// reuses the close task-row components instead of nesting full Close
    /// cards. Trims render amber with a `(calendar)` suffix when Bob flags a
    /// MEET row, and the timeline stays a noninteractive monospaced line so
    /// midnight `0000` reads faithfully at minimum panel width.
    @ViewBuilder
    private func pastGroupCard(
        _ group: CapturePomodoroPastPresentation.Group,
        index: Int,
        total: Int,
        globalDestination _: CaptureGlobalDestination?,
        pullIn: CapturePullIn?
    ) -> some View {
        let sessionTint = CaptureEditorPalette.color(for: .pomodoroStart)
        let logTint = CaptureEditorPalette.color(for: .pomodoroCloseLog)
        let isPending = model.closePendingText != nil
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if total > 1 {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "timer")
                    .foregroundStyle(sessionTint)
                    .accessibilityHidden(true)
                Text(group.title)
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
                Text("\(group.totalMinutes)m")
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                    .lineLimit(1)
            }
            Text(group.timelineText)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.enabled)
                .accessibilityLabel("Timeline: \(group.timelineText)")
            ForEach(Array(group.members.enumerated()), id: \.offset) { _, member in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(member.displayName)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .textSelection(.enabled)
                        Spacer(minLength: 4)
                        Text(member.windowText)
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .textSelection(.enabled)
                    }
                    if let segmentLine = member.segmentLine {
                        Text(segmentLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityLabel(
                                member.segmentAccessibilityLabel ?? "Placement: \(segmentLine)"
                            )
                    }
                    if let cutNote = member.cutNote {
                        Text(cutNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityLabel(member.cutAccessibilityLabel ?? cutNote)
                    }
                    if let close = member.closePresentation {
                        let showsBadges = close.taskRows.contains { $0.index != nil }
                        if close.taskRows.isEmpty {
                            Text(close.emptyText)
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(
                                    Array(close.visibleTaskRows.enumerated()),
                                    id: \.offset
                                ) { _, row in
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                                            if showsBadges {
                                                closeNumberBadge(for: row)
                                            }
                                            closeTaskGlyph(for: row)
                                            TaskTitleMarksRow(marks: row.marks) {
                                                Text(row.displayTitle.text)
                                                    .strikethrough(row.isStruck)
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                                    .textSelection(.enabled)
                                            }
                                            .layoutPriority(1)
                                            if let tag = row.tag {
                                                Text(tag)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                    .fixedSize(
                                                        horizontal: true,
                                                        vertical: false
                                                    )
                                            }
                                            Spacer(minLength: 4)
                                            if !row.locatorText.isEmpty {
                                                Text(row.locatorText)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                                    .frame(minWidth: 36, alignment: .trailing)
                                                    .textSelection(.enabled)
                                            }
                                        }
                                        ForEach(
                                            Array(
                                                row.typedWorkLogPreviews.enumerated()
                                            ),
                                            id: \.offset
                                        ) { entryIndex, entry in
                                            HStack(
                                                alignment: .firstTextBaseline,
                                                spacing: 4
                                            ) {
                                                Image(systemName: "square.and.pencil")
                                                    .foregroundStyle(logTint)
                                                    .accessibilityHidden(true)
                                                Text(entry)
                                                    .font(.callout)
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                                    .textSelection(.enabled)
                                            }
                                            let details =
                                                entryIndex < row.typedWorkLogDetails.count
                                                ? row.typedWorkLogDetails[entryIndex] : []
                                            ForEach(
                                                Array(details.enumerated()),
                                                id: \.offset
                                            ) { _, detail in
                                                HStack(
                                                    alignment: .firstTextBaseline,
                                                    spacing: 4
                                                ) {
                                                    Image(systemName: "square.and.pencil")
                                                        .foregroundStyle(.clear)
                                                        .accessibilityHidden(true)
                                                    Text(detail)
                                                        .font(.callout)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                        .truncationMode(.tail)
                                                        .textSelection(.enabled)
                                                }
                                            }
                                        }
                                        ForEach(
                                            Array(row.workLogPreviews.enumerated()),
                                            id: \.offset
                                        ) { _, entry in
                                            HStack(
                                                alignment: .firstTextBaseline,
                                                spacing: 4
                                            ) {
                                                Image(systemName: "square.and.pencil")
                                                    .foregroundStyle(.secondary)
                                                    .accessibilityHidden(true)
                                                Text(entry)
                                                    .font(.callout)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                                    .textSelection(.enabled)
                                            }
                                        }
                                        if let warning = row.warning {
                                            Text(warning)
                                                .font(.caption)
                                                .foregroundStyle(.orange)
                                                .textSelection(.enabled)
                                        }
                                        if let caption = row.caption {
                                            Text(caption)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .textSelection(.enabled)
                                        }
                                    }
                                    .opacity(row.isDimmed ? 0.5 : 1)
                                }
                                if close.overflowTaskCount > 0 {
                                    Text("+\(close.overflowTaskCount) more")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let nextText = close.nextText {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "arrow.turn.down.right")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                Text(nextText)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                        if let notesText = close.notesText {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "text.alignleft")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                Text(notesText)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(Array(group.trimRows.enumerated()), id: \.offset) { _, trim in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(trim.text)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(trim.accessibilityLabel)
            }
            let offers = group.members.flatMap { member in
                member.capture.allUnblockedRows + member.capture.allKeepMovingRows
                    + member.capture.allRelationSuccessors
            }
            let held = group.members.flatMap(\.capture.allRelationHeld)
            let check: String? = {
                var seen: String?
                for member in group.members {
                    if let value = member.capture.allRelationCheck {
                        if value == "unavailable" {
                            return value
                        }
                        seen = value
                    }
                }
                return seen
            }()
            pullInPreviewSummary(
                for: offers,
                pullIn: pullIn,
                held: held,
                check: check
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(isPending ? 0.6 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(group.accessibilitySummary)
    }

    /// The fixed-width leading number badge for a close row: a filled
    /// `N.circle` when the row is listed, an open one otherwise, tinted by
    /// outcome (in progress orange, complete green, deferred secondary) and
    /// dimmed when unlisted. Numbers above 50 fall back to monospaced digits
    /// in a capsule; unnumbered rows get an equal-width clear spacer so text
    /// stays aligned.
    @ViewBuilder
    private func closeNumberBadge(
        for row: CapturePomodoroClosePresentation.TaskRow
    ) -> some View {
        let badgeWidth: CGFloat = 26
        if row.usesNumericBadgeFallback, let index = row.index {
            Text("\(index)")
                .font(.system(.caption, design: .monospaced))
                .fontWeight(.semibold)
                .foregroundStyle(closeOutcomeColor(for: row))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.quaternary, in: Capsule())
                .frame(width: badgeWidth + 14, alignment: .center)
                .opacity(row.isDimmed ? 0.5 : 1)
                .accessibilityHidden(true)
        } else if let symbolName = row.badgeSymbolName {
            Image(systemName: symbolName)
                .foregroundStyle(closeOutcomeColor(for: row))
                .frame(width: badgeWidth, alignment: .center)
                .opacity(row.isDimmed ? 0.5 : 1)
                .accessibilityHidden(true)
        } else {
            Color.clear
                .frame(width: badgeWidth, height: 1)
                .accessibilityHidden(true)
        }
    }

    private func closeOutcomeColor(
        for row: CapturePomodoroClosePresentation.TaskRow
    ) -> Color {
        switch row.outcome {
        case .inProgress:
            return .orange
        case .parked:
            return .teal
        case .complete:
            return .green
        case .dropped:
            return .gray
        case .deferred, nil:
            return .secondary
        }
    }

    @ViewBuilder
    private func closeTaskGlyph(
        for row: CapturePomodoroClosePresentation.TaskRow
    ) -> some View {
        switch row.glyph {
        case .transition:
            Text(row.transitionText)
                .font(.system(.callout, design: .monospaced))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .textSelection(.enabled)
        case .deferred:
            Image(systemName: "arrow.uturn.forward")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        case .struck:
            Image(systemName: "checkmark.circle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        case .dropped:
            Image(systemName: "minus.circle")
                .foregroundStyle(.gray)
                .accessibilityHidden(true)
        case .embedded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(row.outcome == .complete ? .green : .secondary)
                .accessibilityHidden(true)
        case .unresolved:
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
        case .neutral:
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    private func closeTimingChipColor(
        _ tone: CapturePomodoroClosePresentation.TimingTone
    ) -> Color {
        switch tone {
        case .early:
            return .orange
        case .onTime:
            return .green
        case .over:
            return .secondary
        }
    }

    @ViewBuilder
    private func startPreviewItem(
        _ start: CapturePomodoroStartPresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int
    ) -> some View {
        // The start card renders Bob's resolved `pomodoro_start` object exactly
        // as the presentation words it: no Swift-side clock or ledger math. It
        // is the visual sibling of the close card — a play glyph answering its
        // stop glyph — with the session, the day-file destination, and the
        // numbered queued Task Links Bob reported, dropped rows struck and
        // dimmed in place. The locator truncates first at narrow widths, so
        // the task text always stays legible.
        let sessionTint = CaptureEditorPalette.color(for: .pomodoroStart)
        // A pending list previews the trimmed draft: the card stays live but
        // dimmed, and Start is disabled until a task number is typed.
        let isPending = model.closePendingText != nil
        let showsBadges = start.taskRows.contains { $0.index != nil }
        VStack(alignment: .leading, spacing: 6) {
            if let warning = start.overrideWarning {
                overrideWarningBanner(warning, sessionTint: sessionTint)
            }
            if let eventRunText = start.eventRunText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "calendar")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(eventRunText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(eventRunText)
                if let warning = eventRunLaterWarning(in: success) {
                    eventWarningBanner(
                        headline: warning.message,
                        detail: nil,
                        fit: nil,
                        accessibilityText: warning.message.replacingOccurrences(
                            of: "`",
                            with: ""
                        ),
                        interpretingInlineMarkdown: true
                    )
                }
            }
            if let conflict = start.eventConflict {
                eventWarningBanner(
                    conflict: conflict
                )
            }
            if let fit = start.defaultFit {
                defaultFitBanner(fit: fit)
            }
            if let warning = start.startsDuringEventWarning {
                eventWarningBanner(
                    headline: warning,
                    detail: nil,
                    fit: nil,
                    accessibilityText: warning,
                    interpretingInlineMarkdown: true
                )
            }
            if let warning = start.pomodoroClockMixedWarning {
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
                    .accessibilityLabel("Warning: \(warning)")
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if total > 1 {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: startIconName(for: start.variant))
                    .foregroundStyle(sessionTint)
                    .accessibilityHidden(true)
                Text(start.title)
                    .fontWeight(.semibold)
                // The session name wears its theme pills (PT6), tinted for
                // created sessions and neutral otherwise.
                PomodoroPreviewThemePillsView(
                    name: success.pomodoroName,
                    budget: success.planBudget
                )
                // A created session carries a small pink New/Created capsule
                // next to the title so the fresh entry reads at a glance; a
                // kept-ledger swap adds a Takes over capsule the same way.
                if let badge = start.createdBadgeText {
                    Text(badge)
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(.pink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.pink.opacity(0.15), in: Capsule())
                        .accessibilityHidden(true)
                }
                if let takesOver = start.takesOverBadgeText {
                    Text(takesOver)
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(.pink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.pink.opacity(0.15), in: Capsule())
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 4)
                if start.defaultFit != nil {
                    (Text("\(start.start)-\(start.end) ")
                        + Text("(\(start.durationMinutes)m)").foregroundStyle(.teal))
                        .font(.system(.callout, design: .monospaced))
                        .fontWeight(.semibold)
                        .lineLimit(1)
                } else {
                    Text(start.sessionText)
                        .font(.system(.callout, design: .monospaced))
                        .fontWeight(.semibold)
                        .lineLimit(1)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(start.destinationText)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }

            // Override captions under the destination: the pre-image range a
            // restart leaves behind, or the session a swap returns to first
            // future. The orange banner above the title is the warning.
            if let was = start.restartWasText {
                Text(was)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if let demoted = start.demotedText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "arrow.uturn.down")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(demoted)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            // The teaching hint (before a drop is typed), the drop summary
            // (after), or the pending notice (while a list dangles): one
            // caption row under the destination. Example tokens share the
            // editor span colors of the badges they select; prose stays
            // secondary.
            if let pending = model.closePendingText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "number.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(pending)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } else if let summary = start.dropSummary {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "list.number")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } else if let hint = start.teachingHint {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "number.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(startHintText(hint))
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }

            if start.taskRows.isEmpty {
                Text(start.emptyText)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(start.visibleTaskRows.enumerated()), id: \.offset) {
                        _, row in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if showsBadges {
                                    startNumberBadge(for: row)
                                }
                                startTaskGlyph(for: row)
                                TaskTitleMarksRow(marks: row.marks) {
                                    Text(row.displayTitle.text)
                                        .strikethrough(row.isStruck)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .textSelection(.enabled)
                                }
                                .layoutPriority(1)
                                Spacer(minLength: 4)
                                if !row.locatorText.isEmpty {
                                    Text(row.locatorText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .frame(minWidth: 36, alignment: .trailing)
                                        .textSelection(.enabled)
                                }
                            }
                            if let warning = row.warning {
                                Text(warning)
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                    .textSelection(.enabled)
                                    .accessibilityLabel("Warning: \(warning)")
                            }
                            if let caption = row.caption {
                                Text(caption)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                        .opacity(row.isDimmed ? 0.5 : 1)
                    }
                    if start.overflowTaskCount > 0 {
                        Text("+\(start.overflowTaskCount) more")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(
                Array(
                    CapturePomodoroStartPresentation.startCardWarningRows(
                        for: success,
                        start: start
                    )
                    .enumerated()
                ),
                id: \.offset
            ) { _, warning in
                Text(warning.text)
                    .font(.caption)
                    .foregroundStyle(
                        warning.style == .cancelled
                            ? CaptureEditorPalette.color(for: .relationCancelLabel)
                            : warning.style == .completed
                                ? CaptureEditorPalette.color(for: .relationCompleteLabel)
                                : Color.orange
                    )
                    .textSelection(.enabled)
                    .accessibilityLabel(warning.accessibilityLabel)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(isPending ? 0.6 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            isPending ? "\(start.accessibilitySummary), \(model.closePendingText ?? "")"
                : start.accessibilitySummary
        )
    }

    /// The start-card glyph. Restarts and swaps keep the start pink but
    /// answer the play glyph with their own: a restart re-runs the clock, a
    /// swap exchanges it. A plain function, not a `@ViewBuilder` switch,
    /// because result builders reject statement-only `switch` branches.
    private func startIconName(
        for variant: CapturePomodoroStartPresentation.Variant
    ) -> String {
        switch variant {
        case .restart:
            return "arrow.clockwise.circle.fill"
        case .swap:
            return "arrow.left.arrow.right.circle.fill"
        case .start:
            return "play.circle.fill"
        }
    }

    /// The orange override banner: triangle glyph, headline with the
    /// session range on the right, a secondary detail line, and an optional
    /// `Type` / chip / `to close it first` row from Bob's `close_first`.
    private func overrideWarningBanner(
        _ warning: CapturePomodoroStartPresentation.OverrideWarning,
        sessionTint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(warning.headline)
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
                if !warning.rangeText.isEmpty {
                    Text(warning.rangeText)
                        .font(.system(.callout, design: .monospaced))
                }
            }
            Text(warning.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let closeFirst = warning.closeFirst {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Type")
                    Text(closeFirst)
                        .font(.system(.caption, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .foregroundStyle(sessionTint)
                        .background(
                            sessionTint.opacity(0.18),
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                        )
                    Text("to close it first")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.orange.opacity(0.4))
        )
        .accessibilityHidden(true)
    }

    private func eventRunLaterWarning(
        in success: CaptureCommandSuccess
    ) -> StructuredCaptureWarning? {
        success.warnings.lazy.compactMap { warning -> StructuredCaptureWarning? in
            guard case .structured(let structured) = warning,
                structured.code == "pomodoro_event_run_later"
            else {
                return nil
            }
            return structured
        }.first
    }

    private func eventWarningBanner(
        conflict: CaptureEventConflictPresentation
    ) -> some View {
        eventWarningBanner(
            headline: conflict.headline,
            detail: conflict.detail,
            fit: conflict.fit,
            accessibilityText: conflict.accessibilityText
        )
    }

    /// The calm fit banner for a default-length start Bob shortened before
    /// the next event. Same geometry as `eventWarningBanner`, tinted teal
    /// with the CLI's ⇥ mark (`arrow.right.to.line`).
    private func defaultFitBanner(fit: CaptureDefaultFitPresentation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "arrow.right.to.line")
                    .foregroundStyle(.teal)
                    .accessibilityHidden(true)
                Text(fit.headline)
                    .fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(fit.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 5) {
                Text(fit.fullLabel)
                Text(fit.fullToken)
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.teal)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(
                        Color.teal.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                    )
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.teal.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.teal.opacity(0.4))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(fit.accessibilityText)
    }

    private func eventWarningBanner(
        headline: String,
        detail: String?,
        fit: String?,
        accessibilityText: String,
        interpretingInlineMarkdown: Bool = false
    ) -> some View {
        let displayHeadline: Text
        if interpretingInlineMarkdown,
            let attributed = try? AttributedString(
                markdown: headline,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            )
        {
            displayHeadline = Text(attributed)
        } else {
            displayHeadline = Text(headline)
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                displayHeadline
                    .fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let fit, !fit.isEmpty {
                HStack(spacing: 5) {
                    Text("Fit draft")
                    Text(fit)
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(
                            Color.orange.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                        )
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.orange.opacity(0.4))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    /// Renders the start-card teaching-hint tokens: example tokens share the
    /// editor span colors of the badges they select (`~N` the drop gray,
    /// `#name` the name color); prose stays secondary, matching the close
    /// card's hint rendering.
    private func startHintText(
        _ hint: CapturePomodoroStartPresentation.TeachingHint
    ) -> AttributedString {
        hint.tokens.map { token in
            var part = AttributedString(token.text)
            part.foregroundColor = token.category == .neutral
                ? .secondary
                : CaptureEditorPalette.color(for: token.category)
            return part
        }.reduce(AttributedString()) { $0 + $1 }
    }

    private func mergeHintText(
        _ hint: CapturePomodoroMergePresentation.TeachingHint
    ) -> AttributedString {
        hint.tokens.map { token in
            var part = AttributedString(token.text)
            part.foregroundColor = token.category == .neutral
                ? .secondary
                : CaptureEditorPalette.color(for: token.category)
            if token.category == .pomodoroStart {
                part.font = .system(.caption, design: .monospaced)
            }
            return part
        }.reduce(AttributedString()) { $0 + $1 }
    }

    /// The fixed-width leading number badge for a start row: an open
    /// `N.circle` for kept rows, a filled one for dropped (listed) rows.
    /// Numbers above 50 fall back to monospaced digits in a capsule;
    /// unnumbered rows get an equal-width clear spacer so text stays aligned.
    @ViewBuilder
    private func startNumberBadge(
        for row: CapturePomodoroStartPresentation.TaskRow
    ) -> some View {
        let badgeWidth: CGFloat = 26
        if row.usesNumericBadgeFallback, let index = row.index {
            Text("\(index)")
                .font(.system(.caption, design: .monospaced))
                .fontWeight(.semibold)
                .foregroundStyle(row.isDropped ? .gray : .secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.quaternary, in: Capsule())
                .frame(width: badgeWidth + 14, alignment: .center)
                .opacity(row.isDimmed ? 0.5 : 1)
                .accessibilityHidden(true)
        } else if let symbolName = row.badgeSymbolName {
            Image(systemName: symbolName)
                .foregroundStyle(row.isDropped ? .gray : .secondary)
                .frame(width: badgeWidth, alignment: .center)
                .opacity(row.isDimmed ? 0.5 : 1)
                .accessibilityHidden(true)
        } else {
            Color.clear
                .frame(width: badgeWidth, height: 1)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func startTaskGlyph(
        for row: CapturePomodoroStartPresentation.TaskRow
    ) -> some View {
        switch row.glyph {
        case .ready:
            Image(systemName: "circle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        case .next:
            Image(systemName: "circle.inset.filled")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        case .inProgress:
            Image(systemName: "circle.lefthalf.filled")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        case .other:
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        case .dropped:
            Image(systemName: "minus.circle")
                .foregroundStyle(.gray)
                .accessibilityHidden(true)
        case .unresolved:
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
        }
    }

    private func standardHeader(
        _ success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if total > 1 {
                Text("\(index + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(success.routeLabel.isEmpty ? success.relativeTarget : success.routeLabel)
                .fontWeight(.semibold)
            if isLocalOverride {
                Text("local override")
                    .foregroundStyle(.secondary)
            }
            Text(success.placement)
                .foregroundStyle(.secondary)
            Text(success.kind)
                .foregroundStyle(.secondary)
            if let scheduled = success.scheduled {
                Text(scheduled)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }

    @ViewBuilder
    private func subBulletHeader(
        _ subBullet: CaptureSubBulletPresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> some View {
        // A covered sub-bullet item names what it did; the task card below
        // names where it landed. Wire words (`placement`, `kind`) and the
        // route label stay off: the caption names the note.
        let header = HStack(alignment: .firstTextBaseline, spacing: 8) {
            if total > 1 {
                Text("\(index + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Image(systemName: "arrow.turn.down.right")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Sub-bullet")
                .fontWeight(.semibold)
            Text(subBullet.headerDetail)
                .foregroundStyle(.secondary)
            if subBullet.isMultiNote {
                ForEach(subBullet.drawerCapsules) { drawer in
                    subBulletDrawerCapsule(drawer)
                }
            } else if subBullet.createsDrawer {
                Text(CaptureSubBulletPresentation.newDrawerBadge)
                    .font(.caption2)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                CaptureEditorPalette.color(for: .priority).opacity(0.7),
                                style: StrokeStyle(lineWidth: 0.7, dash: [3, 2])
                            )
                    )
                    .foregroundStyle(CaptureEditorPalette.color(for: .priority))
                    .accessibilityHidden(true)
            }
            if isLocalOverride {
                Text("local override")
                    .foregroundStyle(.secondary)
            }
            if let scheduled = success.scheduled {
                Text(scheduled)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)

        if subBullet.isMultiNote {
            header
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(subBullet.accessibilityText)
        } else {
            header
        }
    }

    private func subBulletDrawerCapsule(
        _ drawer: CaptureSubBulletPresentation.DrawerCapsule
    ) -> some View {
        HStack(spacing: 4) {
            Text(drawer.title)
            if drawer.creates {
                Text(CaptureSubBulletPresentation.newDrawerBadge)
                    .font(.caption2)
                    .foregroundStyle(CaptureEditorPalette.color(for: .priority))
            }
        }
        .font(.caption2)
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .overlay(
            Capsule().strokeBorder(
                CaptureEditorPalette.color(for: .section).opacity(0.7), lineWidth: 0.7
            )
        )
        .foregroundStyle(CaptureEditorPalette.color(for: .section))
        .accessibilityHidden(true)
    }

    private func taskDependencyHeader(
        _ owner: CaptureTaskDependencyOwnerHeader,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if total > 1 {
                Text("\(index + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(owner.text)
                .fontWeight(.semibold)
            if !owner.locationText.isEmpty {
                Text(owner.locationText)
                    .foregroundStyle(.secondary)
            }
            if !owner.statusText.isEmpty {
                Text(owner.statusText)
                    .foregroundStyle(.secondary)
            }
            if isLocalOverride {
                Text("local override")
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(owner.accessibilitySummary)
    }

    @ViewBuilder
    private func taskTypePreviewRows(_ success: CaptureCommandSuccess) -> some View {
        if let change = success.taskTheme,
           let line = CaptureTaskThemePresentation.line(for: change, isDryRun: success.dryRun)
        {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Type")
                    .foregroundStyle(.secondary)
                if let theme = change.theme {
                    PomodoroThemePillView(name: theme.name, swatch: CaptureThemeSwatch(theme))
                }
                Text(line)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(line)
        }
        if let relocation = CaptureTaskThemePresentation.relocationLine(
            for: success.typeRelocation)
        {
            Text(relocation)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .accessibilityLabel(relocation)
        }
    }

    @ViewBuilder
    private func recordNotePreviewItem(
        _ success: CaptureCommandSuccess,
        noteFile: CaptureNoteFile?,
        index: Int,
        total: Int,
        isLocalOverride: Bool,
        blocks: [CapturePomodoroBlock],
        taskBlocks: [CaptureTaskBlock]
    ) -> some View {
        let expectedAction: String = {
            if let action = success.recordNote?.action, !action.isEmpty {
                return action
            }
            return success.kind == "record_update" ? "update" : "create"
        }()
        if let noteFile, noteFile.isUsable, noteFile.action == expectedAction {
            RecordNotePreviewView(item: success, file: noteFile)
                .id("record-note-\(success.relativeTarget)-\(noteFile.action)")
        } else {
            standardPreviewItem(
                success,
                index: index,
                total: total,
                isLocalOverride: isLocalOverride,
                blocks: blocks,
                taskBlocks: taskBlocks
            )
        }
    }

    /// True when this item renders through the standard preview item and
    /// that item shows Bob's verbatim stack. Notebook notes and usable record
    /// files render their own previews, so their clip text stays on the card.
    private func standardStackShowsPreviewRows(
        _ success: CaptureCommandSuccess,
        blocks: [CapturePomodoroBlock],
        taskBlocks: [CaptureTaskBlock],
        noteFile: CaptureNoteFile?
    ) -> Bool {
        if CaptureNotebookPresentation.isNotebook(success) {
            return false
        }
        if success.kind == "record_note" || success.kind == "record_update",
            noteFile?.isUsable == true
        {
            return false
        }
        return CaptureStandardPreviewCoverage(
            capture: success,
            blocks: blocks,
            taskBlocks: taskBlocks
        ).showsStack
    }

    @ViewBuilder
    private func standardPreviewItem(
        _ success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool,
        blocks: [CapturePomodoroBlock],
        taskBlocks: [CaptureTaskBlock] = []
    ) -> some View {
        let relationship = CaptureRelationshipPresentation(
            capture: success,
            now: preview.markClockNow
        )
        let subBullet = CaptureSubBulletPresentation(capture: success)
        // When the batch blocks already show every verbatim preview line,
        // the item omits its `previewBlockLines` stack so the headline never
        // prints twice. VoiceOver still announces the item summary once,
        // from the header row. A covered sub-bullet item switches to the
        // compact header and drops both the verbatim stack and the trailing
        // `relativeTarget` line; the task card below shows where it landed.
        // The Clip card reads the same coverage to decide whether Bob's rows
        // already show the clip text in place.
        let coverage = CaptureStandardPreviewCoverage(
            capture: success,
            blocks: blocks,
            taskBlocks: taskBlocks,
            hasSubBullet: subBullet != nil,
            hasOwnerHeader: relationship.ownerHeader != nil
        )
        let covered = coverage.covered
        let createdMergeTarget = coverage.createdMergeTarget
        let compactSubBullet = coverage.compactSubBullet
        let taskDependencyCovered = coverage.taskDependencyCovered
        if let owner = relationship.ownerHeader {
            taskDependencyHeader(
                owner,
                index: index,
                total: total,
                isLocalOverride: isLocalOverride
            )
        } else if compactSubBullet, let subBullet {
            subBulletHeader(
                subBullet,
                success: success,
                index: index,
                total: total,
                isLocalOverride: isLocalOverride
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel(subBulletAccessibilityLabel(
                for: success,
                subBullet: subBullet,
                index: index,
                total: total,
                isLocalOverride: isLocalOverride
            ))
        } else if covered || createdMergeTarget {
            standardHeader(
                success,
                index: index,
                total: total,
                isLocalOverride: isLocalOverride
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel(previewAccessibilityLabel(
                for: success,
                index: index,
                total: total,
                isLocalOverride: isLocalOverride,
                includeBlockLines: false
            ))
        } else {
            standardHeader(
                success,
                index: index,
                total: total,
                isLocalOverride: isLocalOverride
            )
        }

        // The atomic-start session comes straight from Bob's resolved `pomodoro_start`
        // object (dry-run JSON for preview, committed JSON after capture). No Swift-side
        // clock or ledger math: show the 5-minute-rounded start/end, duration, and
        // created-entry state exactly as Bob reported them.
        if let pomodoroStart = CapturePomodoroStartPresentation(
            capture: success,
            now: preview.markClockNow
        ) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "timer")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(pomodoroStart.sessionText)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                Text(pomodoroStart.destinationText)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(pomodoroStart.accessibilitySummary)
        }

        // The duration adjustment comes straight from Bob's resolved
        // `pomodoro_adjust` object (dry-run JSON for preview, committed JSON
        // after capture). No Swift-side clock or ledger math: show the
        // before-to-after timing, signed minute effect, and target line exactly
        // as Bob reported them.
        if let pomodoroAdjust = CapturePomodoroAdjustPresentation(capture: success) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "timer.badge.plus")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(pomodoroAdjust.sessionText)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                Text(pomodoroAdjust.destinationText)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(pomodoroAdjust.accessibilitySummary)
            if let conflict = success.pomodoroAdjust?.eventConflict {
                eventWarningBanner(
                    conflict: CaptureEventConflictPresentation(
                        conflict,
                        sessionName: success.pomodoroAdjust?.pomodoroName ?? "Session"
                    )
                )
            }
        }

        // The whole-session shift comes straight from Bob's resolved
        // `pomodoro_shift` object (dry-run JSON for preview, committed JSON
        // after capture). No Swift-side clock or ledger math: show the
        // before-to-after timing, minute effect with direction, and target
        // line exactly as Bob reported them. The doubled chevron echoes the
        // doubled sign.
        if let pomodoroShift = CapturePomodoroShiftPresentation(capture: success) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: pomodoroShift.symbolName)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(pomodoroShift.sessionText)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                Text(pomodoroShift.destinationText)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(pomodoroShift.accessibilitySummary)
            if let conflict = success.pomodoroShift?.eventConflict {
                eventWarningBanner(
                    conflict: CaptureEventConflictPresentation(
                        conflict,
                        sessionName: success.pomodoroShift?.pomodoroName ?? "Session"
                    )
                )
            }
        }

        // A project note that links tasks into the Pomodoro names them from
        // Bob's resolved `project_note.task_links`: a link symbol, the
        // destination header, then one row per task showing its text and
        // `^id`. No Swift-side ledger math — only Bob's rows and wording.
        taskTypePreviewRows(success)

        if let projectNote = CaptureProjectNotePresentation(
            capture: success,
            now: preview.markClockNow
        ) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "link")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(projectNote.headerText)
                        .font(.system(.callout, design: .monospaced))
                        .fontWeight(.semibold)
                    // The destination Pomodoro wears its theme pills (PT6).
                    PomodoroPreviewThemePillsView(
                        name: success.pomodoroName,
                        budget: success.planBudget
                    )
                }
                ForEach(Array(projectNote.linkedTasks.enumerated()), id: \.offset) { _, task in
                    if task.marks.isEmpty {
                        Text("\(task.text) ^\(task.blockID)")
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            TaskTitleMarksRow(marks: task.marks) {
                                Text(task.text)
                                    .font(.system(.callout, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .textSelection(.enabled)
                            }
                            .layoutPriority(1)
                            Spacer(minLength: 4)
                            Text("^\(task.blockID)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(minWidth: 36, alignment: .trailing)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(projectNote.previewAccessibilitySummary)
        }

        // Dependency effects come from Bob's ordered `dependency_updates[]`;
        // the normalized model falls back to the legacy singular key.
        if !relationship.rows.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(relationship.rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        TaskTitleMarksRow(marks: row.marks) {
                            Text(row.text)
                                .font(.system(.callout, design: .monospaced))
                                .foregroundStyle(
                                    row.usesAmberTint
                                        ? Color.orange
                                        : row.usesMutedTint
                                            ? Color.secondary
                                            : row.usesCancelledTint
                                                ? CaptureEditorPalette.color(
                                                    for: .relationCancelLabel
                                                )
                                                : row.usesCompletedTint
                                                    ? CaptureEditorPalette.color(
                                                        for: .relationCompleteLabel
                                                    )
                                                    : Color.primary
                                )
                                .textSelection(.enabled)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(row.accessibilityLabel)
                        if row.isInDraft {
                            Text(CaptureRelationshipRow.draftPillText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.secondary.opacity(0.12), in: Capsule())
                                .accessibilityHidden(true)
                        }
                    }
                    .help(row.labelDescription ?? "")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if !success.dependencyUpdates.isEmpty {
            // Older Bob versions may send the summary without the resolved
            // relationship rows. Keep their previous copy as a tolerant
            // fallback until the CLI supplies the additive details.
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(success.dependencyUpdates.enumerated()), id: \.offset) { _, dependency in
                    if dependency.role == "blocked_task" {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("🧱 Blocks \"\(dependency.dependentText)\" · [\(dependency.previousStatus)] → [\(dependency.dependentStatus)] \(dependency.dependentStatusName)")
                                .font(.system(.callout, design: .monospaced))
                                .fontWeight(.semibold)
                            Text("⛓️ \(dependency.managedLineText)")
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                            if dependency.blockedResidents > 0 {
                                let noun = dependency.blockedResidents == 1 ? "task" : "tasks"
                                Text("· blocks \(dependency.blockedResidents) project \(noun)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "link")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                Text(dependency.headline)
                                    .font(.system(.callout, design: .monospaced))
                                    .fontWeight(.semibold)
                            }
                            Text("⛓️ \(dependency.managedLineText)")
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                            Text(dependency.waitingText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(dependency.previewAccessibilitySummary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        if let minted = success.mintedBlockerBlockID {
            Text("🧱 New blocker ID · \(minted.path) ^\(minted.blockID)")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }

        if !success.mintedRelationBlockIDs.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(success.mintedRelationBlockIDs.enumerated()), id: \.offset) { _, minted in
                    Text("🪢 New relation ID · \(minted.path) ^\(minted.blockID) (\(minted.role))")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        let previewWarnings = CaptureRelationCancelPresentation.previewWarningRows(for: success)
            + CaptureRelationCompletePresentation.previewWarningRows(for: success)
            + CapturePreviewWarningRow.leftoverRows(for: success)
        if !previewWarnings.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(previewWarnings.enumerated()), id: \.offset) { _, warning in
                    Text(warning.text)
                        .font(.caption)
                        .foregroundStyle(
                            warning.style == .cancelled
                                ? CaptureEditorPalette.color(for: .relationCancelLabel)
                                : warning.style == .completed
                                    ? CaptureEditorPalette.color(for: .relationCompleteLabel)
                                    : Color.orange
                        )
                        .textSelection(.enabled)
                        .accessibilityLabel(warning.accessibilityLabel)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        if !success.consumedLinks.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(success.consumedLinks.enumerated()), id: \.offset) { _, consumed in
                    Text(consumed.previewText(dryRun: success.dryRun))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(consumed.pomodoro.removed ? .red : .secondary)
                        .textSelection(.enabled)
                        .accessibilityLabel(consumed.previewText(dryRun: success.dryRun))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        // Bob's `preview_rows` projection of the exact staged bytes, in the
        // order Bob writes them and already carrying the target note's
        // indentation; older Bob falls back to the stitched parent, authored
        // children, clipboard children, and schedule log. Lines the batch
        // blocks already cover are omitted: the block view below shows them.
        // Covered sub-bullet items omit the stack too: the task card shows
        // where the bullet landed.
        if coverage.showsStack {
            PreviewBlockStackView(success: success, now: preview.markClockNow)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(previewAccessibilityLabel(
                    for: success,
                    index: index,
                    total: total,
                    isLocalOverride: isLocalOverride
                ))
        }

        // Covered sub-bullet items drop the trailing `relativeTarget` line:
        // the task card caption already names the note.
        if !compactSubBullet, !taskDependencyCovered {
            Text(success.relativeTarget)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .textSelection(.enabled)
        }

        gmailPreviewSection(for: success)
        mergeInBand(for: success)
        similarTasksBand(forCaptureIndex: index)
    }

    /// Gmail link lines come straight from Bob's dry-run `gmail[]`: one
    /// ready-made `message` line per Gmail URL in the item text. After
    /// typing settles, the `bob gmail peek` line replaces the offline line
    /// for its URL; a URL with no settled peek keeps the offline line.
    /// Bob owns detection, wording, and the peek — the panel only paints.
    @ViewBuilder
    private func gmailPreviewSection(for success: CaptureCommandSuccess) -> some View {
        if !success.gmail.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(success.gmail.enumerated()), id: \.offset) { _, preview in
                    let line = model.gmailPeekMessage(for: preview.url) ?? preview.message
                    Text(line)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .accessibilityLabel(line)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func mergeInBand(for success: CaptureCommandSuccess) -> some View {
        if let presentation = CaptureMergeInPresentation(capture: success) {
            let offers = success.allUnblockedRows + success.allKeepMovingRows
                + success.allRelationSuccessors
            let offerContent: AnyView? = offers.isEmpty
                ? nil
                : AnyView(
                    pullInPreviewSummary(
                        for: offers,
                        pullIn: success.pullIn,
                        held: success.allRelationHeld,
                        check: success.allRelationCheck,
                        showsInvitation: false
                    )
                )
            CaptureMergeInBandView(
                presentation: presentation,
                offerContent: offerContent
            )
        }
    }

    @ViewBuilder
    private func similarTasksBand(forCaptureIndex index: Int) -> some View {
        if model.caretGoto == nil,
           let item = SimilarTasksBandPolicy.visibleItem(
            in: model.similarTasks,
            captureIndex: index,
            parseItems: model.similarTasksParseItems
        ) {
            SimilarTasksBandView(
                item: item,
                folded: model.similarTasksFolded,
                focusedRowID: model.similarTasks.focusedRowID,
                chosenAction: model.similarChosenAction,
                now: model.taskMarksNow,
                onFocusRow: { row in
                    model.focusSimilarRow(id: row.id)
                },
                onApplyAction: { row, action in
                    if model.similarTasks.focusedRowID != row.id {
                        model.focusSimilarRow(id: row.id)
                    }
                    model.similarApply(action)
                }
            )
        }
    }

    @ViewBuilder
    private func refPreviewItem(
        _ ref: CaptureRefPresentation,
        success _: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> some View {
        // The reference card renders Bob's resolved `ref` object exactly as
        // the presentation words it: a link glyph, the display URL (or the
        // library path when already known), bob's own detail line, the route
        // or reading-state chips, and the inbox fallback hint. No Swift-side
        // library or network math — only Bob's verdict and wording.
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if total > 1 {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "link")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(ref.headline)
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
                Text(ref.destinationLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
                if isLocalOverride {
                    Text("local override")
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)

            Text(ref.detailText)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            // A queued link names its resolved parent (`📖 Queue ·
            // example.com/essay → sase`, or `→ mac_inbox · file it later`
            // for the default inbox); an explicit `@route` also names the
            // parent's kind. Older-Bob payloads without a parent show
            // neither line.
            if let queueSummary = ref.queueSummary {
                Text(queueSummary)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if let parentCaption = ref.parentCaption {
                Text(parentCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if !ref.chips.isEmpty {
                HStack(spacing: 6) {
                    ForEach(ref.chips, id: \.self) { chip in
                        Text(chip)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                    }
                }
            }

            if let fallbackHint = ref.fallbackHint {
                Text(fallbackHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(ref.previewAccessibilitySummary)
    }

    @ViewBuilder
    private func completePreviewItem(
        _ complete: CaptureTaskCompletePresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> some View {
        // The completion card renders Bob's resolved `task_complete` object
        // exactly as the presentation words it: no Swift-side status or
        // ledger math. The locator truncates first at narrow widths, so the
        // task text and transition always stay legible.
        let sealColor: Color = complete.isAlreadyDone ? .gray : .green
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if total > 1 {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(sealColor)
                    .accessibilityHidden(true)
                Text(complete.headline)
                    .fontWeight(.semibold)
                    .foregroundStyle(complete.isAlreadyDone ? .gray : .primary)
                Spacer(minLength: 4)
                Text(complete.destinationLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
                if isLocalOverride {
                    Text("local override")
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)

            TaskTitleMarksRow(marks: complete.marks) {
                completeTransitionLine(complete)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
            }

            ForEach(Array(complete.subtaskRows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "list.bullet.indent")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TaskTitleMarksRow(marks: row.marks) {
                        Text(row.transitionText)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 4)
                    Text(row.locatorText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .textSelection(.enabled)
                }
            }

            ForEach(Array(complete.leftOpenRows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "list.bullet.indent")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TaskTitleMarksRow(marks: row.marks) {
                        Text(row.displayText)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 4)
                    Text(row.locatorText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .textSelection(.enabled)
                }
            }

            if let took = complete.tookSummary {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "timer")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(took.text)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    if let ribbonInput = took.ribbonInput {
                        CaptureTookRibbonView(input: ribbonInput)
                    }
                }
            } else if let ledgerText = complete.ledgerText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "timer")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(ledgerText)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                }
            }

            ForEach(Array(complete.unblockedRows.filter { $0.kind != .offered }.enumerated()), id: \.offset) { _, row in
                // Linked rows wear the Next tint with a trailing destination
                // capsule; recovered rows stay secondary with a reason
                // caption. The locator truncates first at narrow widths.
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "lock.open.fill")
                            .foregroundStyle(row.kind == .linked ? .green : .secondary)
                            .accessibilityHidden(true)
                        TaskTitleMarksRow(marks: row.marks) {
                            Text(row.transitionText)
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                        }
                        Spacer(minLength: 4)
                        if let destination = row.destinationText {
                            Text(destination)
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.green)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.quaternary, in: Capsule())
                                .fixedSize()
                        }
                        if row.isInbox {
                            Text("inbox")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.quaternary, in: Capsule())
                                .fixedSize()
                        }
                        Text(row.locatorText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .textSelection(.enabled)
                    }
                    if let caption = row.captionText {
                        Text(caption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }

            ForEach(Array(complete.stillBlockedRows.enumerated()), id: \.offset) { _, row in
                // Still-blocked rows stay muted: tertiary lock, plain text,
                // and a `stays …` caption.
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                        TaskTitleMarksRow(marks: row.marks) {
                            Text(row.text)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        Spacer(minLength: 4)
                        Text(row.locatorText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .textSelection(.enabled)
                    }
                    Text(row.captionText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(completePreviewAccessibilityLabel(
            for: complete,
            success: success,
            index: index,
            total: total,
            isLocalOverride: isLocalOverride
        ))
    }

    private func completeTransitionLine(
        _ complete: CaptureTaskCompletePresentation
    ) -> some View {
        // Only the post-arrow task text is struck and dimmed; the status
        // markers stay legible. The presentation guarantees `transitionText`
        // ends with `previewText` except when the preview is empty.
        let transition = complete.transitionText
        let preview = complete.previewText
        if !preview.isEmpty, transition.hasSuffix(preview) {
            let prefix = String(transition.dropLast(preview.count))
            return AnyView(HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(prefix)
                Text(preview)
                    .strikethrough(true)
                    .foregroundStyle(.secondary)
            })
        }
        return AnyView(Text(transition)
            .strikethrough(true)
            .foregroundStyle(complete.isAlreadyDone ? .gray : .secondary))
    }

    @ViewBuilder
    private func togglePreviewItem(
        _ toggle: CaptureTogglePresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if total > 1 {
                Text("\(index + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(toggle.routeDestinationLabel)
                .fontWeight(.semibold)
            // The toggled Pomodoro wears its theme pills (PT6).
            PomodoroPreviewThemePillsView(
                name: toggle.pomodoroName,
                budget: success.planBudget
            )
            if isLocalOverride {
                Text("local override")
                    .foregroundStyle(.secondary)
            }
            Text(success.kind)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)

        VStack(alignment: .leading, spacing: 3) {
            TaskTitleMarksRow(marks: toggle.marks) {
                Text(toggle.transitionText)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
            }
            if let dayFileDestinationLabel = toggle.dayFileDestinationLabel {
                Text(dayFileDestinationLabel)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }
            if let addedLinkText = toggle.addedLinkText {
                toggleLinkLine(prefix: "+", color: .green, text: addedLinkText)
            }
            if let removedLinksText = toggle.removedLinksText {
                toggleLinkLine(prefix: "\u{2212}", color: .red, text: removedLinksText)
            }
            taskTypePreviewRows(success)
            if !toggle.chips.isEmpty {
                HStack(spacing: 6) {
                    ForEach(toggle.chips, id: \.self) { chip in
                        Text(chip)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(togglePreviewAccessibilityLabel(
            for: toggle,
            success: success,
            index: index,
            total: total,
            isLocalOverride: isLocalOverride
        ))
    }

    @ViewBuilder
    private func linkPreviewItem(
        _ link: CapturePomodoroLinkPresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if total > 1 {
                Text("\(index + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(link.routeDestinationLabel)
                .fontWeight(.semibold)
            if isLocalOverride {
                Text("local override")
                    .foregroundStyle(.secondary)
            }
            Text(success.kind)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)

        VStack(alignment: .leading, spacing: 3) {
            TaskTitleMarksRow(marks: link.marks) {
                Text(link.transitionText)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
            }
            if let dayFileDestinationLabel = link.dayFileDestinationLabel {
                Text(dayFileDestinationLabel)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }
            Text(link.ledgerText)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
            if let mergedText = link.mergedText {
                Text(mergedText)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            taskTypePreviewRows(success)
            if !link.chips.isEmpty {
                HStack(spacing: 6) {
                    ForEach(link.chips, id: \.self) { chip in
                        Text(chip)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(linkPreviewAccessibilityLabel(
            for: link,
            success: success,
            index: index,
            total: total,
            isLocalOverride: isLocalOverride
        ))

        // The atomic-start session comes straight from Bob's resolved
        // `pomodoro_start` object, exactly like the standard item row above: show
        // the 5-minute-rounded start/end, duration, and created-entry state as Bob
        // reported them.
        if let pomodoroStart = CapturePomodoroStartPresentation(
            capture: success,
            now: preview.markClockNow
        ) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "timer")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(pomodoroStart.sessionText)
                    .font(.system(.callout, design: .monospaced))
                    .fontWeight(.semibold)
                Text(pomodoroStart.destinationText)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(pomodoroStart.accessibilitySummary)
        }
    }

    private func toggleLinkLine(prefix: String, color: Color, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(prefix)
                .fontWeight(.semibold)
                .foregroundStyle(color)
            Text(text)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
        }
    }

    private func previewAccessibilityLabel(
        for success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool,
        includeBlockLines: Bool = true
    ) -> String {
        let position = total > 1 ? "Item \(index + 1) of \(total), " : ""
        let destination = success.routeLabel.isEmpty ? success.relativeTarget : success.routeLabel
        let override = isLocalOverride ? ", local override" : ""
        let markNow = preview.markClockNow
        let startSummary =
            CapturePomodoroStartPresentation(capture: success, now: markNow)
            .map { ", \($0.accessibilitySummary)" } ?? ""
        let adjustSummary = CapturePomodoroAdjustPresentation(capture: success)
            .map { ", \($0.accessibilitySummary)" } ?? ""
        let shiftSummary = CapturePomodoroShiftPresentation(capture: success)
            .map { ", \($0.accessibilitySummary)" } ?? ""
        let resetSummary = CapturePomodoroResetPresentation(capture: success)
            .map { ", \($0.accessibilitySummary)" } ?? ""
        let splitSummary =
            CapturePomodoroSplitPresentation(capture: success)
            .map { ", \($0.previewAccessibilitySummary)" } ?? ""
        let mergeSummary =
            CapturePomodoroMergePresentation(capture: success)
            .map { ", \($0.previewAccessibilitySummary)" } ?? ""
        let closeSummary =
            CapturePomodoroClosePresentation(capture: success, now: markNow)
            .map { ", \($0.accessibilitySummary)" } ?? ""
        let projectNoteSummary =
            CaptureProjectNotePresentation(capture: success, now: markNow)
            .map { ", \($0.previewAccessibilitySummary)" } ?? ""
        let typeSummary = CaptureTaskThemePresentation.line(
            for: success.taskTheme, isDryRun: success.dryRun)
            .map { ", \($0)" } ?? ""
        let relocationSummary = CaptureTaskThemePresentation.relocationLine(
            for: success.typeRelocation)
            .map { ", \($0)" } ?? ""
        let summary =
            "\(position)\(success.kind), \(destination)\(override)\(startSummary)\(adjustSummary)\(shiftSummary)\(resetSummary)\(splitSummary)\(mergeSummary)\(closeSummary)\(projectNoteSummary)\(typeSummary)\(relocationSummary)"
        guard includeBlockLines else {
            return summary
        }
        return "\(summary), \(success.previewSpokenLines(at: markNow).joined(separator: ", "))"
    }

    private func subBulletAccessibilityLabel(
        for success: CaptureCommandSuccess,
        subBullet: CaptureSubBulletPresentation,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> String {
        // VoiceOver announces the compact item once, from the header: the
        // sub-bullet phrase plus the item text, with position and override.
        let position = total > 1 ? "Item \(index + 1) of \(total), " : ""
        let override = isLocalOverride ? ", local override" : ""
        return "\(position)\(subBullet.accessibilityText)\(override), \(success.taskLine)"
    }

    private func togglePreviewAccessibilityLabel(
        for toggle: CaptureTogglePresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> String {
        let position = total > 1 ? "Item \(index + 1) of \(total), " : ""
        let override = isLocalOverride ? ", local override" : ""
        return "\(position)\(success.kind)\(override), \(toggle.previewAccessibilitySummary)"
    }

    private func completePreviewAccessibilityLabel(
        for complete: CaptureTaskCompletePresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> String {
        let position = total > 1 ? "Item \(index + 1) of \(total), " : ""
        let override = isLocalOverride ? ", local override" : ""
        return "\(position)\(success.kind)\(override), \(complete.previewAccessibilitySummary)"
    }

    private func linkPreviewAccessibilityLabel(
        for link: CapturePomodoroLinkPresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> String {
        let position = total > 1 ? "Item \(index + 1) of \(total), " : ""
        let override = isLocalOverride ? ", local override" : ""
        return "\(position)\(success.kind)\(override), \(link.previewAccessibilitySummary)"
    }

    @ViewBuilder
    private func linkGuardPreviewItem(
        _ linkGuard: CaptureLinkGuardPresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if total > 1 {
                Text("\(index + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Image(systemName: linkGuard.glyphName)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(linkGuard.headline)
                .fontWeight(.semibold)
            if isLocalOverride {
                Text("local override")
                    .foregroundStyle(.secondary)
            }
            Text(success.kind)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)

        VStack(alignment: .leading, spacing: 3) {
            if !linkGuard.detail.isEmpty {
                Text(linkGuard.detail)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            ForEach(linkGuard.promoted, id: \.self) { identity in
                Text(identity)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(linkGuardPreviewAccessibilityLabel(
            for: linkGuard,
            success: success,
            index: index,
            total: total,
            isLocalOverride: isLocalOverride
        ))
    }

    private func linkGuardPreviewAccessibilityLabel(
        for linkGuard: CaptureLinkGuardPresentation,
        success: CaptureCommandSuccess,
        index: Int,
        total: Int,
        isLocalOverride: Bool
    ) -> String {
        let position = total > 1 ? "Item \(index + 1) of \(total), " : ""
        let override = isLocalOverride ? ", local override" : ""
        return "\(position)\(success.kind)\(override), \(linkGuard.previewAccessibilitySummary)"
    }
}
