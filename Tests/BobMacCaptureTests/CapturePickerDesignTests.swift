import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Design-phase tests for the capture picker card: fixed-height sizing,
/// panel metrics wiring, footer hints, and the gated rendered-image review.
final class CapturePickerDesignTests: XCTestCase {
    func testPickerHeightPolicyMath() {
        let policy = CapturePickerHeightPolicy(visibleRowBudget: 11, displayScale: 1)

        // listViewport = 2·padding + row·budget = 12 + 374
        XCTAssertEqual(policy.listViewportHeight, 386)
        // ideal = filterBar + 1 + listViewport + 1 + detail = 46 + 1 + 386 + 1 + 80
        XCTAssertEqual(policy.idealHeight, 514)
        // minimum uses 3 rows: 46 + 1 + (12 + 102) + 1 + 80
        XCTAssertEqual(policy.minimumVisibleHeight, 242)
        XCTAssertEqual(policy.auxiliaryHeight.idealHeight, 514)
        XCTAssertEqual(policy.auxiliaryHeight.minimumVisibleHeight, 242)
    }

    func testPickerHeightPolicyClampsBudget() {
        let oversized = CapturePickerHeightPolicy(visibleRowBudget: 99, displayScale: 1)
        let maxed = CapturePickerHeightPolicy(
            visibleRowBudget: CapturePanelLayout.pickerMaxRows,
            displayScale: 1
        )
        XCTAssertEqual(oversized.clampedBudget, CapturePanelLayout.pickerMaxRows)
        XCTAssertEqual(oversized.idealHeight, maxed.idealHeight)
        XCTAssertEqual(oversized.minimumVisibleHeight, maxed.minimumVisibleHeight)

        let empty = CapturePickerHeightPolicy(visibleRowBudget: 0, displayScale: 1)
        let single = CapturePickerHeightPolicy(visibleRowBudget: 1, displayScale: 1)
        XCTAssertEqual(empty.clampedBudget, 1)
        XCTAssertEqual(empty.idealHeight, single.idealHeight)
        // A one-row budget keeps its single row in the minimum too.
        XCTAssertEqual(empty.minimumRowCount, 1)
        XCTAssertEqual(empty.minimumVisibleHeight, empty.idealHeight)
    }

    func testPickerTipAddsItsFootRowToIdealHeightAndYieldsAtMinimum() {
        let base = CapturePickerHeightPolicy(visibleRowBudget: 4, displayScale: 1)
        let withTip = CapturePickerHeightPolicy(
            visibleRowBudget: 4,
            tipRowHeight: CapturePanelLayout.aliasTipRowHeight,
            displayScale: 1
        )

        XCTAssertEqual(
            withTip.idealHeight,
            base.idealHeight + CapturePanelLayout.aliasTipHostHeight
        )
        XCTAssertEqual(withTip.minimumVisibleHeight, base.minimumVisibleHeight)
    }

    func testPickerHeightPolicyPixelRounds() {
        let integral = CapturePickerHeightPolicy(visibleRowBudget: 7, displayScale: 2)
        // 2·6 + 34·7 = 250; 46 + 1 + 250 + 1 + 80 = 378
        XCTAssertEqual(integral.listViewportHeight, 250)
        XCTAssertEqual(integral.idealHeight, 378)

        let degenerateScale = CapturePickerHeightPolicy(visibleRowBudget: 7, displayScale: 0)
        XCTAssertEqual(degenerateScale.idealHeight, integral.idealHeight)
    }

    func testPickerHeightPolicyLayoutConstants() {
        XCTAssertEqual(CapturePanelLayout.pickerFilterBarHeight, 46)
        XCTAssertEqual(CapturePanelLayout.pickerRowHeight, 34)
        XCTAssertEqual(CapturePanelLayout.pickerSectionHeaderHeight, 26)
        XCTAssertEqual(CapturePanelLayout.pickerDetailStripHeight, 80)
        XCTAssertEqual(CapturePanelLayout.pickerMaxRows, 11)
        XCTAssertEqual(CapturePanelLayout.pickerMinRows, 3)
    }

    @MainActor
    func testPickerMetricsGrowFromCompactKeepHeightAcrossFiltersAndShrinkAfterCancel() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let visibleFrame = panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let displayScale = panel.screen?.backingScaleFactor ?? 1
        let contentPolicy = CapturePanelContentHeightPolicy(displayScale: displayScale)
        let compactMetrics = contentPolicy.metrics(editorHeight: 42, auxiliaryHeight: nil, footerHeight: 40)
        // The budget is fixed at open from the grouped snapshot, so two
        // different filters over the same snapshot share one height.
        let pickerAuxiliary = CapturePickerHeightPolicy(visibleRowBudget: 11, displayScale: displayScale)
            .auxiliaryHeight
        let pickerMetrics = contentPolicy.metrics(
            editorHeight: 42,
            auxiliary: pickerAuxiliary,
            footerHeight: 40
        )
        let sizer = CapturePanelWindowSizer(displayScale: displayScale)
        let expectedPickerContentHeight = sizer.contentHeight(
            for: pickerMetrics,
            availableScreenHeight: visibleFrame.height
        )
        let chromeHeight = panel.frame.height - panel.contentRect(forFrameRect: panel.frame).height
        let topY = min(
            visibleFrame.maxY - 20,
            visibleFrame.minY + expectedPickerContentHeight + chromeHeight + 80
        )
        panel.setFrame(
            NSRect(
                x: visibleFrame.minX + 80,
                y: topY - panel.frame.height,
                width: panel.frame.width,
                height: panel.frame.height
            ),
            display: false
        )

        controller.receiveContentMetrics(compactMetrics)
        let compactFrame = panel.frame
        let compactContentHeight = panel.contentRect(forFrameRect: compactFrame).height

        controller.receiveContentMetrics(pickerMetrics)
        let pickerFrame = panel.frame

        XCTAssertGreaterThan(pickerFrame.height, compactFrame.height)
        XCTAssertEqual(
            panel.contentRect(forFrameRect: pickerFrame).height,
            expectedPickerContentHeight,
            accuracy: 0.5
        )
        XCTAssertEqual(pickerFrame.maxY, compactFrame.maxY, accuracy: 0.5)

        // A filter change keeps the fixed budget, so re-reporting the same
        // metrics is a no-op on the frame.
        controller.receiveContentMetrics(pickerMetrics)
        XCTAssertEqual(panel.frame, pickerFrame)

        controller.receiveContentMetrics(compactMetrics)
        XCTAssertEqual(
            panel.contentRect(forFrameRect: panel.frame).height,
            compactContentHeight,
            accuracy: 0.5
        )
        XCTAssertLessThan(panel.frame.height, pickerFrame.height)
    }

    /// The New ID composer fixes its budget at 6: the panel grows once on
    /// open, holds its frame while the availability badge and rows change,
    /// and shrinks on close — the same contract as the budget-11 test above.
    @MainActor
    func testNewIDPickerMetricsGrowKeepHeightAndShrinkAfterCancel() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let visibleFrame = panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let displayScale = panel.screen?.backingScaleFactor ?? 1
        let contentPolicy = CapturePanelContentHeightPolicy(displayScale: displayScale)
        let compactMetrics = contentPolicy.metrics(editorHeight: 42, auxiliaryHeight: nil, footerHeight: 40)
        let newIDAuxiliary = CapturePickerHeightPolicy(visibleRowBudget: 6, displayScale: displayScale)
            .auxiliaryHeight
        let newIDMetrics = contentPolicy.metrics(
            editorHeight: 42,
            auxiliary: newIDAuxiliary,
            footerHeight: 40
        )
        let sizer = CapturePanelWindowSizer(displayScale: displayScale)
        let expectedContentHeight = sizer.contentHeight(
            for: newIDMetrics,
            availableScreenHeight: visibleFrame.height
        )
        let chromeHeight = panel.frame.height - panel.contentRect(forFrameRect: panel.frame).height
        let topY = min(
            visibleFrame.maxY - 20,
            visibleFrame.minY + expectedContentHeight + chromeHeight + 80
        )
        panel.setFrame(
            NSRect(
                x: visibleFrame.minX + 80,
                y: topY - panel.frame.height,
                width: panel.frame.width,
                height: panel.frame.height
            ),
            display: false
        )

        controller.receiveContentMetrics(compactMetrics)
        let compactFrame = panel.frame

        controller.receiveContentMetrics(newIDMetrics)
        let pickerFrame = panel.frame

        XCTAssertGreaterThan(pickerFrame.height, compactFrame.height)
        XCTAssertEqual(
            panel.contentRect(forFrameRect: pickerFrame).height,
            expectedContentHeight,
            accuracy: 0.5
        )
        XCTAssertEqual(pickerFrame.maxY, compactFrame.maxY, accuracy: 0.5)

        // Typing swaps the badge and rows inside the fixed viewport, so
        // re-reporting the same metrics is a no-op on the frame.
        controller.receiveContentMetrics(newIDMetrics)
        XCTAssertEqual(panel.frame, pickerFrame)

        controller.receiveContentMetrics(compactMetrics)
        XCTAssertLessThan(panel.frame.height, pickerFrame.height)
    }

    func testPickerMinimumHoldsOnShortScreen() {
        let displayScale: CGFloat = 1
        let contentPolicy = CapturePanelContentHeightPolicy(displayScale: displayScale)
        let pickerAuxiliary = CapturePickerHeightPolicy(visibleRowBudget: 11, displayScale: displayScale)
            .auxiliaryHeight
        let metrics = contentPolicy.metrics(
            editorHeight: 42,
            auxiliary: pickerAuxiliary,
            footerHeight: 40
        )
        let sizer = CapturePanelWindowSizer(displayScale: displayScale)

        let tallContentHeight = sizer.contentHeight(for: metrics, availableScreenHeight: 1600)
        XCTAssertEqual(tallContentHeight, metrics.idealContentHeight)

        // A short screen clamps to the visible frame, never below it, while
        // the picker's required minimum stays the floor for the editor budget.
        let shortContentHeight = sizer.contentHeight(for: metrics, availableScreenHeight: 300)
        XCTAssertEqual(shortContentHeight, 300 - 2 * CapturePanelLayout.panelScreenMargin)

        let budget = CaptureEditorHeightBudget(
            availableScreenHeight: 300,
            footerHeight: 40,
            auxiliary: pickerAuxiliary,
            contentPolicy: contentPolicy
        )
        XCTAssertGreaterThanOrEqual(
            budget.maximumHeight,
            CaptureEditorHeightPolicy(displayScale: displayScale).minimumHeight
        )
    }

    func testEditorBudgetReservesPickerMinimum() {
        let footerHeight: CGFloat = 40
        let tallScreen: CGFloat = 1600
        let contentPolicy = CapturePanelContentHeightPolicy()
        let none = CaptureEditorHeightBudget(
            availableScreenHeight: tallScreen,
            footerHeight: footerHeight,
            auxiliary: nil,
            contentPolicy: contentPolicy
        )
        let picker = CapturePickerHeightPolicy(visibleRowBudget: 11).auxiliaryHeight
        let withPicker = CaptureEditorHeightBudget(
            availableScreenHeight: tallScreen,
            footerHeight: footerHeight,
            auxiliary: picker,
            contentPolicy: contentPolicy
        )
        XCTAssertGreaterThanOrEqual(
            none.maximumHeight - withPicker.maximumHeight,
            CapturePanelLayout.sectionSpacing + picker.minimumVisibleHeight
        )
    }

    func testKeyHintsDocumentPickerKeyboardContract() {
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .activeTask).map { $0.keys },
            ["↑↓", "↩", "⌘↩", "⌃↩", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .activeTask).map { $0.action },
            ["Move", "Insert", "Insert & Capture", "Capture & Open", "Clear / Cancel"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .taskLink).map { $0.keys },
            ["↑↓", "↩", "⇧↩", "⌘↩", "⌃↩", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .taskLink).map { $0.action },
            ["Move", "Link", "Link & Start", "Link & Capture", "Capture & Open", "Clear / Cancel"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .dependency).map { $0.keys },
            ["↑↓", "↩", "⌘↩", "⌃↩", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .dependency).map { $0.action },
            ["Move", "Use task", "Capture", "Capture & Open", "Clear / Cancel"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .linksTo).map { $0.keys },
            ["↑↓", "↩", "⌃↩", "~", "⌘↩", "⌘X", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .linksTo).map { $0.action },
            [
                "Move", "Link", "Link with a relation", "Flip direction", "Capture",
                "Show Closed", "Clear / Cancel",
            ]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .linkedFrom).map { $0.keys },
            ["↑↓", "↩", "⌃↩", "~", "⌘↩", "⌘X", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .linkedFrom, includesClosedTasks: true).map {
                $0.action
            },
            [
                "Move", "Link", "Link with a relation", "Flip direction", "Capture",
                "Show Open", "Clear / Cancel",
            ]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .blockID(Self.linkContext)).map { $0.keys },
            ["↑↓", "↩", "⌘↩", "⌃↩", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .blockID(Self.linkContext)).map { $0.action },
            ["Move", "Insert", "Insert & Capture", "Capture & Open", "Clear / Cancel"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .blockID(Self.newIDContext)).map { $0.keys },
            ["↑↓", "↩", "⌘↩", "␣", "⌃↩", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .blockID(Self.newIDContext)).map { $0.action },
            [
                "Move", "Insert", "Insert & Capture", "Insert & keep typing", "Capture & Open",
                "Clear / Cancel",
            ]
        )
        let parentTask = CapturePickerSource.parentTask(
            .vault(markerRange: CaptureRange(start: 0, end: 1), actionContinuationKeys: ["+"])
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: parentTask).map { $0.keys },
            ["↑↓", "↩", "⌘↩", "⌃↩", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: parentTask).map { $0.action },
            ["Move", "Select Task", "Select & Capture", "Capture & Open", "Clear / Cancel"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .taskGoto).map { $0.keys },
            ["↑↓", "↩", "⌃F", "⌘X", "⌘D", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .taskGoto).map { $0.action },
            ["Move", "Open", "Notes", "Show Closed", "Duplicate", "Clear / Cancel"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .taskGoto, includesClosedTasks: true)
                .first(where: { $0.keys == "⌘X" })?.action,
            "Show Open"
        )
        let wikilinkTask = CapturePickerSource.wikilinkTask(
            WikilinkTaskPickerContext(
                markerRange: CaptureRange(start: 0, end: 2),
                triggerRemovalRange: CaptureRange(start: 1, end: 2),
                query: ""
            )
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: wikilinkTask).map { $0.keys },
            ["↑↓", "↩", "⌘↩", "⌘X", "⌃↩", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: wikilinkTask)
                .first(where: { $0.keys == "⌘X" })?.action,
            "Show Closed"
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: wikilinkTask, includesClosedTasks: true)
                .first(where: { $0.keys == "⌘X" })?.action,
            "Show Open"
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .noteGoto).map { $0.keys },
            ["↑↓", "↩", "⌃F", "⌘X", "esc"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .noteGoto).map { $0.action },
            ["Move", "Open", "Tasks", "Show Archive", "Clear / Cancel"]
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .noteGoto, includesArchivedNotes: true)
                .first(where: { $0.keys == "⌘X" })?.action,
            "Show Notes"
        )
        XCTAssertEqual(
            CapturePickerKeyHints.items(for: .taskComplete).map { $0.action },
            ["Move", "Insert", "Insert & next", "Complete", "Complete & Open", "Clear / Cancel"]
        )
        XCTAssertEqual(
            CapturePickerSource.activeTask.keyHintVariants().map { $0.map(\.keys) },
            [
                ["↑↓", "↩", "⌘↩", "⌃↩", "esc"],
                ["↑↓", "↩", "⌘↩", "esc"],
            ]
        )
        XCTAssertEqual(
            CapturePickerSource.linksTo.keyHintVariants().map { $0.map(\.keys) },
            [
                ["↑↓", "↩", "⌃↩", "~", "⌘↩", "⌘X", "esc"],
            ]
        )
        XCTAssertTrue(
            CapturePickerSource.linksTo.keyHintVariants().allSatisfy { variant in
                variant.contains(where: { $0.keys == "⌃↩" && $0.action == "Link with a relation" })
            }
        )
        XCTAssertFalse(
            CapturePickerSource.activeTask.keyHintVariants()[1].contains(where: { $0.keys == "⌃↩" })
        )
    }

    @MainActor
    func testProjectTaskScopeMountsWithoutRoute() {
        let model = CapturePanelModel()
        model.installBlockIDPickerForPreviews(
            field: Self.projectTaskField,
            candidates: [],
            context: "project_task_block_id",
            replacement: CaptureRange(start: 45, end: 45),
            filter: "draft",
            draft: "Finish it @cash^goog-exit@\n- Draft the memo :"
        )

        guard case .blockID(let context) = model.picker?.source else {
            XCTFail("expected a block-ID picker source")
            return
        }
        XCTAssertEqual(context.scope, .projectTask)
        XCTAssertEqual(context.scopeToken, " :")
        XCTAssertEqual(model.picker?.source.scopeCaption, "Linked task")
        let row = model.pickerPresentation?.row(id: "new:draft")
        XCTAssertNil(row?.route)
        XCTAssertEqual(row?.blockID, "draft")
        XCTAssertEqual(row?.detail.insertionPrefix, "")
        XCTAssertTrue(
            row?.detail.summary.contains(
                "Next task in ▣ cash_goog_exit.md, linked into today's Pomodoro"
            ) ?? false
        )
    }

    /// Link intent without a field (older Bob): browse-only context.
    private static var linkContext: BlockIDPickerContext {
        BlockIDPickerContext(field: nil, route: "sase", marker: ":", intent: .link, rules: nil)
    }

    /// New ID composer context.
    private static var newIDContext: BlockIDPickerContext {
        BlockIDPickerContext(field: nil, route: "sase", marker: "^", intent: .new, rules: nil)
    }

    /// Rendered-image review for the picker card. Skipped unless
    /// `BOB_MAC_CAPTURE_RENDER_DIR` points at a writable directory; when set,
    /// writes light/dark PNGs at 760pt width for the grouped, filtered,
    /// no-matches, and no-active-tasks states. Inspect the PNGs with an image
    /// reader and iterate on spacing, contrast, truncation, and alignment.
    @MainActor
    func testRenderPickerCardStatesToPNG() throws {
        guard let renderDir = ProcessInfo.processInfo.environment["BOB_MAC_CAPTURE_RENDER_DIR"],
              !renderDir.isEmpty
        else {
            throw XCTSkip("Set BOB_MAC_CAPTURE_RENDER_DIR to render the picker card review images.")
        }
        let directory = URL(fileURLWithPath: renderDir, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let states: [(name: String, candidates: [CaptureCompletionCandidate], filter: String)] = [
            ("grouped", Self.renderCandidates, ""),
            ("filtered", Self.renderCandidates, "q weight"),
            ("no-matches", Self.renderCandidates, "zzz-no-match"),
            ("no-active-tasks", [], ""),
        ]
        for state in states {
            for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                let model = CapturePanelModel()
                model.installPickerForPreviews(
                    candidates: state.candidates,
                    filter: state.filter
                )
                let card = CapturePickerCard(model: model)
                    .frame(width: 760)
                    .environment(
                        \.colorScheme,
                        appearance == .darkAqua ? .dark : .light
                    )
                let renderer = ImageRenderer(content: card)
                renderer.scale = 2
                guard let image = renderer.nsImage else {
                    XCTFail("Could not render \(state.name) (\(appearance.rawValue))")
                    continue
                }
                let url = directory.appendingPathComponent(
                    "capture-picker-\(state.name)-\(appearance == .darkAqua ? "dark" : "light").png"
                )
                try Self.pngData(for: image).write(to: url)
            }
        }

        // Parent-task review: vault grouped/filtered/empty/no-matches/warning,
        // scoped note, ID-less row, and the lone-plus operator hint.
        let parentTaskStates: [(name: String, candidates: [CaptureCompletionCandidate], context: ParentTaskPickerContext, filter: String, draft: String, replacement: CaptureRange)] = [
            (
                "parent-task-vault-grouped",
                Self.parentTaskRenderCandidates,
                .vault(
                    markerRange: CaptureRange(start: 0, end: 1),
                    actionContinuationKeys: ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "+"]
                ),
                "",
                "+",
                CaptureRange(start: 0, end: 1)
            ),
            (
                "parent-task-vault-filtered",
                Self.parentTaskRenderCandidates,
                .vault(markerRange: CaptureRange(start: 0, end: 1)),
                "bank",
                "+",
                CaptureRange(start: 0, end: 1)
            ),
            (
                "parent-task-vault-empty",
                [],
                .vault(markerRange: CaptureRange(start: 0, end: 1)),
                "",
                "+",
                CaptureRange(start: 0, end: 1)
            ),
            (
                "parent-task-scoped",
                Self.parentTaskScopedCandidates,
                .note(
                    route: "cash",
                    noteTarget: "cash.md",
                    markerRange: CaptureRange(start: 0, end: 6),
                    triggerRemovalRange: CaptureRange(start: 5, end: 6)
                ),
                "",
                "@cash+",
                CaptureRange(start: 6, end: 6)
            ),
            (
                "parent-task-vault-no-matches",
                Self.parentTaskRenderCandidates,
                .vault(markerRange: CaptureRange(start: 0, end: 1)),
                "zzz-no-match",
                "+",
                CaptureRange(start: 0, end: 1)
            ),
            (
                "parent-task-vault-warning",
                [],
                .vault(
                    markerRange: CaptureRange(start: 0, end: 1),
                    actionContinuationKeys: ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "+"]
                ),
                "",
                "+",
                CaptureRange(start: 0, end: 1)
            ),
            (
                "parent-task-scoped-empty",
                [],
                .note(
                    route: "empty",
                    noteTarget: "empty.md",
                    markerRange: CaptureRange(start: 0, end: 7),
                    triggerRemovalRange: CaptureRange(start: 6, end: 7)
                ),
                "",
                "@empty+",
                CaptureRange(start: 7, end: 7)
            ),
        ]
        for state in parentTaskStates {
            for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                let model = CapturePanelModel()
                model.installParentTaskPickerForPreviews(
                    candidates: state.candidates,
                    context: state.context,
                    warnings: state.name == "parent-task-vault-warning"
                        ? ["no open tasks in capture notes"]
                        : [],
                    filter: state.filter,
                    draft: state.draft,
                    replacement: state.replacement
                )
                let card = CapturePickerCard(model: model)
                    .frame(width: 760)
                    .environment(
                        \.colorScheme,
                        appearance == .darkAqua ? .dark : .light
                    )
                let renderer = ImageRenderer(content: card)
                renderer.scale = 2
                guard let image = renderer.nsImage else {
                    XCTFail("Could not render \(state.name) (\(appearance.rawValue))")
                    continue
                }
                let url = directory.appendingPathComponent(
                    "capture-picker-\(state.name)-\(appearance == .darkAqua ? "dark" : "light").png"
                )
                try Self.pngData(for: image).write(to: url)
            }
        }

        // Block ID review: Link grouped and filtered (with a New ID row), New
        // ID empty/available/taken/project-note, and the missing-note empty
        // state — at full and minimum panel widths, in both appearances.
        // Inspect the PNGs with an image reader and iterate on spacing,
        // contrast, truncation, and alignment until both modes look polished
        // and consistent with `^`.
        let blockIDStates: [BlockIDRenderState] = [
            BlockIDRenderState(
                name: "blockid-link-grouped",
                field: Self.linkField,
                candidates: Self.linkCandidates,
                context: "pomodoro_block_id",
                replacement: CaptureRange(start: 6, end: 6),
                filter: "",
                draft: "@sase:"
            ),
            BlockIDRenderState(
                name: "blockid-link-filtered-new-id",
                field: Self.linkField,
                candidates: Self.linkCandidates,
                context: "pomodoro_block_id",
                replacement: CaptureRange(start: 6, end: 11),
                filter: "flaky",
                draft: "@sase:flaky"
            ),
            BlockIDRenderState(
                name: "blockid-new-empty",
                field: Self.newIDField,
                candidates: [],
                context: "task_block_id",
                replacement: CaptureRange(start: 27, end: 27),
                filter: "",
                draft: "Fix flaky gkeep test @sase^"
            ),
            BlockIDRenderState(
                name: "blockid-new-available",
                field: Self.newIDField,
                candidates: [],
                context: "task_block_id",
                replacement: CaptureRange(start: 27, end: 42),
                filter: "fix-flaky-gkeep",
                draft: "Fix flaky gkeep test @sase^fix-flaky-gkeep"
            ),
            BlockIDRenderState(
                name: "blockid-new-taken",
                field: Self.newIDField,
                candidates: [],
                context: "task_block_id",
                replacement: CaptureRange(start: 27, end: 31),
                filter: "tool",
                draft: "Fix flaky gkeep test @sase^tool"
            ),
            BlockIDRenderState(
                name: "blockid-project-note",
                field: Self.projectNoteField,
                candidates: [],
                context: "task_block_id",
                replacement: CaptureRange(start: 11, end: 18),
                filter: "retreat",
                draft: "Plan @sase^retreat@"
            ),
            BlockIDRenderState(
                name: "blockid-note-missing",
                field: Self.missingNoteField,
                candidates: [],
                context: "pomodoro_block_id",
                replacement: CaptureRange(start: 5, end: 5),
                filter: "",
                draft: "@old:"
            ),
        ]
        for state in blockIDStates {
            for width in [760, 620] as [CGFloat] {
                for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                    let model = CapturePanelModel()
                    model.installBlockIDPickerForPreviews(
                        field: state.field,
                        candidates: state.candidates,
                        context: state.context,
                        replacement: state.replacement,
                        filter: state.filter,
                        draft: state.draft
                    )
                    let card = CapturePickerCard(model: model)
                        .frame(width: width)
                        .environment(
                            \.colorScheme,
                            appearance == .darkAqua ? .dark : .light
                        )
                    let renderer = ImageRenderer(content: card)
                    renderer.scale = 2
                    guard let image = renderer.nsImage else {
                        XCTFail("Could not render \(state.name) (\(appearance.rawValue))")
                        continue
                    }
                    let url = directory.appendingPathComponent(
                        "capture-picker-\(state.name)-\(Int(width))-\(appearance == .darkAqua ? "dark" : "light").png"
                    )
                    try Self.pngData(for: image).write(to: url)
                }
            }
        }

        // Dependency review: grouped with an existing dependent, filtered
        // with match highlights, the ownerless prompt, and already-added /
        // guard / completed-history rows — at full and minimum panel widths,
        // in both appearances. Inspect the PNGs with an image reader and
        // iterate on spacing, contrast, truncation, and focus before
        // completion.
        let dependencyStates: [(name: String, filter: String, draft: String, replacement: CaptureRange, owner: DependencyOwner?)] = [
            ("dependency-grouped", "", "Buy Groceries! &", CaptureRange(start: 15, end: 16), DependencyOwner(kind: "new_task")),
            ("dependency-filtered", "budget", "Buy Groceries! &budget", CaptureRange(start: 15, end: 22), DependencyOwner(kind: "new_task")),
            ("dependency-ownerless", "", "&", CaptureRange(start: 0, end: 1), nil),
        ]
        for state in dependencyStates {
            for width in [760, 620] as [CGFloat] {
                for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                    let model = CapturePanelModel()
                    model.installDependencyPickerForPreviews(
                        candidates: Self.dependencyRenderCandidates,
                        filter: state.filter,
                        draft: state.draft,
                        replacement: state.replacement,
                        owner: state.owner
                    )
                    let card = CapturePickerCard(model: model)
                        .frame(width: width)
                        .environment(
                            \.colorScheme,
                            appearance == .darkAqua ? .dark : .light
                        )
                    let renderer = ImageRenderer(content: card)
                    renderer.scale = 2
                    guard let image = renderer.nsImage else {
                        XCTFail("Could not render \(state.name) (\(appearance.rawValue))")
                        continue
                    }
                    let url = directory.appendingPathComponent(
                        "capture-picker-\(state.name)-\(Int(width))-\(appearance == .darkAqua ? "dark" : "light").png"
                    )
                    try Self.pngData(for: image).write(to: url)
                }
            }
        }

        // Complete review: Today-first grouped with per-Pomodoro sections,
        // filtered Today/All split, and an ID-less plus disabled row — at
        // full and minimum panel widths, in both appearances.
        let completeStates: [(name: String, filter: String, draft: String, replacement: CaptureRange)] = [
            ("complete-grouped", "", "!", CaptureRange(start: 0, end: 1)),
            ("complete-filtered", "fix", "!fix", CaptureRange(start: 0, end: 4)),
        ]
        for state in completeStates {
            for width in [760, 620] as [CGFloat] {
                for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                    let model = CapturePanelModel()
                    model.installTaskCompletePickerForPreviews(
                        candidates: Self.taskCompleteRenderCandidates,
                        filter: state.filter,
                        draft: state.draft,
                        replacement: state.replacement
                    )
                    let card = CapturePickerCard(model: model)
                        .frame(width: width)
                        .environment(
                            \.colorScheme,
                            appearance == .darkAqua ? .dark : .light
                        )
                    let renderer = ImageRenderer(content: card)
                    renderer.scale = 2
                    guard let image = renderer.nsImage else {
                        XCTFail("Could not render \(state.name) (\(appearance.rawValue))")
                        continue
                    }
                    let url = directory.appendingPathComponent(
                        "capture-picker-\(state.name)-\(Int(width))-\(appearance == .darkAqua ? "dark" : "light").png"
                    )
                    try Self.pngData(for: image).write(to: url)
                }
            }
        }
    }

    /// Rendered-image review for the Task Wikilink (`((`) picker card and its
    /// Add block ID prompt: grouped, filtered, ID-less-selected, and history
    /// states render the card production mounts, and the ID-prompt state
    /// renders the full panel with the wikilink prompt open — at full and
    /// minimum panel widths, in light and dark. Inspect the PNGs with an
    /// image reader and iterate on alignment, truncation (long paths
    /// middle-truncate so the filename survives), locator color balance, and
    /// dark-mode contrast until the card reads as calm and consistent with
    /// the `!` and `~` cards.
    @MainActor
    func testRenderWikilinkTaskCardStatesToPNG() throws {
        let cardStates: [(name: String, filter: String, draft: String, replacement: CaptureRange)] = [
            ("wikilink-task-grouped", "", "Follow up ((", CaptureRange(start: 10, end: 12)),
            ("wikilink-task-filtered", "blend", "Follow up ((blend", CaptureRange(start: 10, end: 17)),
            (
                "wikilink-task-id-less-selected", "", "Follow up ((",
                CaptureRange(start: 10, end: 12)
            ),
            ("wikilink-task-history", "", "Follow up ((", CaptureRange(start: 10, end: 12)),
        ]
        let cardCandidates: [[CaptureCompletionCandidate]] = [
            Self.wikilinkTaskRenderCandidates,
            Self.wikilinkTaskRenderCandidates,
            Self.wikilinkTaskIdlessFirstCandidates,
            Self.wikilinkTaskHistoryCandidates,
        ]
        for (state, candidates) in zip(cardStates, cardCandidates) {
            for width in [760, 620] as [CGFloat] {
                for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                    let model = CapturePanelModel()
                    model.installWikilinkTaskPickerForPreviews(
                        candidates: candidates,
                        filter: state.filter,
                        draft: state.draft,
                        replacement: state.replacement
                    )
                    let card = CapturePickerCard(model: model)
                        .frame(width: width)
                    try RenderFixtureWriter.write(
                        card,
                        name: "capture-picker-\(state.name)-\(width == 760 ? "wide" : "minimum")",
                        width: width,
                        appearance: appearance
                    )
                }
            }
        }

        // Closed scope: Bob's closed-only rows under the "· Closed"
        // caption. The full panel shows the `⌘X Show Open` footer, and the
        // hosted card shows the rows with their dated capsules.
        for width in [760, 620] as [CGFloat] {
            for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                for filter in ["", "footprint"] {
                    let model = CapturePanelModel()
                    model.installWikilinkTaskPickerForPreviews(
                        candidates: try Self.wikilinkTaskClosedCandidates(),
                        filter: filter,
                        draft: "Follow up ((",
                        replacement: CaptureRange(start: 10, end: 12),
                        includesClosedTasks: true
                    )
                    let state = filter.isEmpty ? "completed" : "completed-filtered"
                    let size = width == 760 ? "wide" : "minimum"
                    try RenderFixtureWriter.write(
                        CapturePanelView(model: model).frame(width: width),
                        name: "capture-picker-wikilink-task-\(state)-\(size)",
                        width: width,
                        appearance: appearance
                    )
                    try RenderFixtureWriter.writeHosted(
                        CapturePickerCard(model: model).frame(width: width),
                        name: "capture-picker-wikilink-task-\(state)-rows-\(size)",
                        size: CGSize(width: width, height: 420),
                        appearance: appearance
                    )
                }
            }
        }

        // ID prompt: accept the ID-less This-note row so the panel shows the
        // wikilink-mode Add block ID prompt, then render the full panel.
        for width in [760, 620] as [CGFloat] {
            for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                let model = CapturePanelModel()
                model.installWikilinkTaskPickerForPreviews(
                    candidates: Self.wikilinkTaskRenderCandidates,
                    draft: "Follow up ((",
                    replacement: CaptureRange(start: 10, end: 12)
                )
                model.acceptPickerRow(id: "mac_inbox.md|2:c37a3d45", submitAfterInsert: false)
                let panel = CapturePanelView(model: model)
                    .frame(width: width)
                try RenderFixtureWriter.write(
                    panel,
                    name: "capture-picker-wikilink-task-id-prompt-\(width == 760 ? "wide" : "minimum")",
                    width: width,
                    appearance: appearance
                )
            }
        }

        // The draft's own tasks, from a real Bob: long titles, IDs and note
        // names, the footer that names a second line, filtered badges, a
        // `^` miss, and rows Bob disables.
        let draftStates: [(name: String, fixture: String, filter: String, row: String?)] = [
            ("draft-named", "long", "", "draft:1.1"),
            ("draft-two-edit", "long", "", "draft:1.2"),
            ("draft-two-edit-short", "pick", "", "draft:3"),
            ("draft-filtered", "pick", "bead", nil),
            ("draft-miss", "pick", "^cables", nil),
            ("draft-disabled", "disabled", "", "draft:1.2"),
        ]
        for state in draftStates {
            let candidates = try Self.draftLinkCandidates(state.fixture)
            for width in [760, 620] as [CGFloat] {
                for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                    let model = CapturePanelModel()
                    model.installWikilinkTaskPickerForPreviews(
                        candidates: candidates, filter: state.filter)
                    if let row = state.row {
                        model.selectPickerRow(id: row)
                        XCTAssertEqual(model.picker?.selectedRowID, row, state.name)
                    }
                    let card = CapturePickerCard(model: model).frame(width: width)
                    let name =
                        "capture-picker-wikilink-task-\(state.name)-"
                        + (width == 760 ? "wide" : "minimum")
                    // Tall enough for the whole nine-row card.
                    let size = CGSize(width: width, height: 480)
                    try RenderFixtureWriter.writeHosted(
                        card, name: name, size: size, appearance: appearance)
                    try RenderFixtureWriter.writeHosted(
                        card.environment(\._colorSchemeContrast, .increased),
                        name: "\(name)-contrast", size: size, appearance: appearance)
                }
            }
        }
    }

    /// A long title must not squeeze a `((` row's link to a sliver, and a
    /// short link must not reserve room it does not need.
    func testALongTitleLeavesRoomForTheLink() {
        XCTAssertEqual(CapturePickerLinkWidth.width(natural: 400, proposed: 0), 160)
        XCTAssertEqual(CapturePickerLinkWidth.width(natural: 400, proposed: 200), 200)
        XCTAssertEqual(CapturePickerLinkWidth.width(natural: 400, proposed: nil), 260)
        XCTAssertEqual(CapturePickerLinkWidth.width(natural: 400, proposed: .infinity), 260)
        XCTAssertEqual(CapturePickerLinkWidth.width(natural: 70, proposed: 0), 70)
        XCTAssertEqual(CapturePickerLinkWidth.width(natural: 70, proposed: .infinity), 70)
    }

    private static func draftLinkCandidates(
        _ name: String
    ) throws -> [CaptureCompletionCandidate] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/draft-link-complete-\(name).json")
        return try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: Data(contentsOf: url)
        ).candidates
    }

    /// Task Wikilink render fixture: This-note (identified plus ID-less with
    /// a Keep-style Markdown link), In Progress, Next, a long-path open row
    /// that must middle-truncate to its filename, a hidden row, a guarded
    /// row, and Done plus Cancelled history.
    private static var wikilinkTaskRenderCandidates: [CaptureCompletionCandidate] {
        [
            CaptureCompletionCandidate(
                replacement: "[[mac_inbox#^inbox-chore]]",
                taskRef: "1:aaaa1111",
                blockID: "inbox-chore",
                statusSymbol: " ",
                statusName: "Todo",
                statusType: "TODO",
                text: "Inbox chore",
                cursorAfter: 26,
                linkTarget: "mac_inbox",
                group: "in_this_note",
                notePath: "mac_inbox.md",
                locator: "mac_inbox"
            ),
            CaptureCompletionCandidate(
                replacement: "",
                taskRef: "2:c37a3d45",
                requiresBlockID: true,
                statusSymbol: " ",
                statusName: "Todo",
                statusType: "TODO",
                text: "Try Opus with Blender. [💡](https://keep.google.com/u/0/#NOTE/x)",
                linkTarget: "mac_inbox",
                blockIDSuggestions: ["try-opus-blender"],
                group: "in_this_note",
                notePath: "mac_inbox.md",
                locator: "mac_inbox"
            ),
            CaptureCompletionCandidate(
                replacement: "[[sase_cleanup#^no-idle]]",
                taskRef: "3:cccc3333",
                blockID: "no-idle",
                statusSymbol: "/",
                statusName: "In Progress",
                statusType: "IN_PROGRESS",
                text: "Stop idling when no agents run",
                cursorAfter: 25,
                linkTarget: "sase_cleanup",
                group: "in_progress",
                notePath: "sase_cleanup.md",
                locator: "sase_cleanup"
            ),
            CaptureCompletionCandidate(
                replacement: "[[cash#^meals]]",
                taskRef: "4:dddd4444",
                blockID: "meals",
                statusSymbol: "*",
                statusName: "Next",
                statusType: "ON_HOLD",
                text: "Plan meals",
                cursorAfter: 15,
                linkTarget: "cash",
                group: "next",
                notePath: "cash.md",
                locator: "cash"
            ),
            CaptureCompletionCandidate(
                replacement: "[[projects/shopping#^weekly-list-with-a-very-long-block-id]]",
                taskRef: "5:eeee5555",
                blockID: "weekly-list-with-a-very-long-block-id",
                statusSymbol: " ",
                statusName: "Todo",
                statusType: "TODO",
                text: "Buy the weekly list for the very long quarterly household spending review",
                section: "Lists",
                cursorAfter: 60,
                linkTarget: "projects/shopping",
                group: "open",
                notePath: "projects/shopping.md",
                locator: "projects/shopping"
            ),
            CaptureCompletionCandidate(
                replacement: "[[sase#^hidden-chore]]",
                taskRef: "6:ffff6666",
                blockID: "hidden-chore",
                statusSymbol: " ",
                statusName: "Todo",
                statusType: "TODO",
                text: "Hidden housekeeping",
                cursorAfter: 24,
                linkTarget: "sase",
                group: "open",
                notePath: "sase.md",
                locator: "sase",
                hidden: true
            ),
            CaptureCompletionCandidate(
                replacement: "",
                taskRef: "7:gggg7777",
                blockID: "twin",
                statusSymbol: " ",
                statusName: "Todo",
                statusType: "TODO",
                text: "Second twin",
                linkTarget: "twin",
                group: "open",
                notePath: "twin.md",
                locator: "twin",
                disabledReason: "duplicate block ID ^twin in twin.md"
            ),
            CaptureCompletionCandidate(
                replacement: "[[home#^done-deed]]",
                taskRef: "8:hhhh8888",
                blockID: "done-deed",
                statusSymbol: "x",
                statusName: "Done",
                statusType: "DONE",
                text: "Done deed",
                section: "Home",
                cursorAfter: 19,
                linkTarget: "home",
                group: "completed",
                notePath: "home.md",
                locator: "home"
            ),
            CaptureCompletionCandidate(
                replacement: "",
                taskRef: "9:history000",
                requiresBlockID: true,
                statusSymbol: "-",
                statusName: "Cancelled",
                statusType: "CANCELLED",
                text: "Old cancelled chore without an id",
                linkTarget: "home",
                blockIDSuggestions: ["old-cancelled-chore"],
                group: "completed",
                notePath: "home.md",
                locator: "home"
            ),
        ]
    }

    /// Completed-scope fixture: Bob's real `--closed-tasks` answer, with
    /// dated, undated, cancelled, ID-less, and archived rows.
    private static func wikilinkTaskClosedCandidates() throws -> [CaptureCompletionCandidate] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/wikilink-task-complete-closed.json")
        return try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data(contentsOf: url)
        ).candidates
    }

    /// ID-less-selected fixture: the same rows in Bob order with the ID-less
    /// This-note row first, so the selected row (and its detail strip) is
    /// the ID-less one that opens the Add block ID prompt.
    private static var wikilinkTaskIdlessFirstCandidates: [CaptureCompletionCandidate] {
        var list = wikilinkTaskRenderCandidates
        list.insert(list.remove(at: 1), at: 0)
        return list
    }

    /// History fixture: one open row plus the Closed history rows, so the
    /// history section (including an ID-less completed row) is what the
    /// review judges.
    private static var wikilinkTaskHistoryCandidates: [CaptureCompletionCandidate] {
        [wikilinkTaskRenderCandidates[2]]
            + wikilinkTaskRenderCandidates.filter { $0.group == "completed" }
    }

    private static func pngData(for image: NSImage) throws -> Data {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:])
        else {
            throw NSError(
                domain: "CapturePickerDesignTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Could not encode picker render as PNG."]
            )
        }
        return png
    }

    /// Small fixture modeled on the real data profile: two SASE entries on
    /// different lines, a current timed entry, an unnamed placeholder, an
    /// unqueued In Progress and Next task, code spans, aliased and unaliased
    /// wikilinks, and a curly quote.
    private static var renderCandidates: [CaptureCompletionCandidate] {
        [
            CaptureCompletionCandidate(
                replacement: "sase:recovery-panel",
                route: "sase",
                blockID: "recovery-panel",
                statusSymbol: "/",
                statusName: "In Progress",
                text: "Read and act on core_schema_skew_outage_recovery_ux!",
                section: "Next & In Progress",
                pomodoro: ActiveTaskPomodoro(line: 53, name: "SASE")
            ),
            CaptureCompletionCandidate(
                replacement: "sase:tui-cli",
                route: "sase",
                blockID: "tui-cli",
                statusSymbol: "/",
                statusName: "In Progress",
                text: "Bug bash and improve sase TUI `command-mode` panel",
                section: "Next & In Progress",
                pomodoro: ActiveTaskPomodoro(line: 53, name: "SASE")
            ),
            CaptureCompletionCandidate(
                replacement: "sase:card-blocks",
                route: "sase",
                blockID: "card-blocks",
                statusSymbol: "*",
                statusName: "Next",
                text: "Add support for “card blocks”",
                section: "Next & In Progress",
                pomodoro: ActiveTaskPomodoro(line: 68, name: "SASE")
            ),
            CaptureCompletionCandidate(
                replacement: "sase:weight-queue",
                route: "sase",
                blockID: "weight-queue",
                statusSymbol: "*",
                statusName: "Next",
                text: "Queue weight calibration from [[ref/chat/notes|review notes]]",
                section: "Next & In Progress",
                pomodoro: ActiveTaskPomodoro(
                    line: 71,
                    name: "FAST TESTS",
                    timeRange: "0900-0930",
                    isCurrent: true
                )
            ),
            CaptureCompletionCandidate(
                replacement: "bob:later-cleanup",
                route: "bob",
                blockID: "later-cleanup",
                statusSymbol: "*",
                statusName: "Next",
                text: "Tidy [[ref/chat/later]] follow-ups",
                section: "Next & In Progress",
                pomodoro: ActiveTaskPomodoro(line: 90, name: "LATER")
            ),
            CaptureCompletionCandidate(
                replacement: "bob:unnamed-plan",
                route: "bob",
                blockID: "unnamed-plan",
                statusSymbol: "/",
                statusName: "In Progress",
                text: "Draft the unnamed plan",
                section: "Next & In Progress",
                pomodoro: ActiveTaskPomodoro(line: 95)
            ),
            CaptureCompletionCandidate(
                replacement: "sase:solo-fix",
                route: "sase",
                blockID: "solo-fix",
                statusSymbol: "/",
                statusName: "In Progress",
                text: "Fix solo `glitch` without a Pomodoro",
                section: "Next & In Progress"
            ),
            CaptureCompletionCandidate(
                replacement: "bob:solo-next",
                route: "bob",
                blockID: "solo-next",
                statusSymbol: "*",
                statusName: "Next",
                text: "Queue the solo next step",
                section: "Next & In Progress"
            ),
        ]
    }

    private static var parentTaskRenderCandidates: [CaptureCompletionCandidate] {
        [
            CaptureCompletionCandidate(
                replacement: "@sase+deep-fix",
                route: "sase",
                taskRef: "6:41d049f2",
                blockID: "deep-fix",
                statusSymbol: "*",
                statusName: "Next",
                text: "Fix deep bug",
                section: "Bugs",
                pomodoro: ActiveTaskPomodoro(line: 2, name: "BUGS"),
                noteKind: "project",
                group: "queued"
            ),
            CaptureCompletionCandidate(
                replacement: "",
                route: "mac_inbox",
                taskRef: "4:bf5e981c",
                requiresBlockID: true,
                statusSymbol: " ",
                statusName: "Todo",
                text: "Call the bank",
                noteKind: "inbox",
                blockIDSuggestions: ["call-bank"],
                group: "note"
            ),
            CaptureCompletionCandidate(
                replacement: "@cash+cafe",
                route: "cash",
                taskRef: "6:cafejp",
                blockID: "cafe",
                statusSymbol: " ",
                statusName: "Todo",
                text: "Café 日本語 — a very long task that should stay searchable in the plus picker even when the title wraps past the panel width",
                noteKind: "area",
                group: "note"
            ),
        ]
    }

    private static var parentTaskScopedCandidates: [CaptureCompletionCandidate] {
        [
            CaptureCompletionCandidate(
                replacement: "goog-exit",
                route: "cash",
                taskRef: "4:googexit",
                blockID: "goog-exit",
                statusSymbol: "*",
                statusName: "Next",
                text: "Finish Google Exit Packet!",
                section: "Tasks",
                noteKind: "area",
                group: "note"
            ),
        ]
    }

    /// One block-ID render state for the image review.
    private struct BlockIDRenderState {
        let name: String
        let field: CaptureBlockIDField?
        let candidates: [CaptureCompletionCandidate]
        let context: String
        let replacement: CaptureRange
        let filter: String
        let draft: String
    }

    /// Link field modeled on the real `sase.md` contract shape.
    private static var linkField: CaptureBlockIDField {
        CaptureBlockIDField(
            route: "sase",
            relativeTarget: "sase.md",
            marker: ":",
            markerRange: CaptureRange(start: 0, end: 6),
            intent: .link,
            allowedCharacter: "[A-Za-z0-9-]",
            allowedDescription: "A-Z, a-z, 0-9 or '-'",
            used: Self.sharedUsedIDs
        )
    }

    /// New ID field for `Fix flaky gkeep test @sase^`.
    private static var newIDField: CaptureBlockIDField {
        CaptureBlockIDField(
            route: "sase",
            relativeTarget: "sase.md",
            marker: "^",
            markerRange: CaptureRange(start: 21, end: 27),
            intent: .new,
            body: "Fix flaky gkeep test",
            allowedCharacter: "[A-Za-z0-9-]",
            allowedDescription: "A-Z, a-z, 0-9 or '-'",
            suggestions: ["fix-flaky-gkeep", "flaky-gkeep-test"],
            used: Self.sharedUsedIDs
        )
    }

    /// Project-note field for `Plan @sase^retreat@`.
    private static var projectNoteField: CaptureBlockIDField {
        CaptureBlockIDField(
            route: "sase",
            relativeTarget: "sase.md",
            marker: "^",
            markerRange: CaptureRange(start: 5, end: 19),
            intent: .projectNote,
            body: "Plan",
            allowedCharacter: "[A-Za-z0-9-]",
            allowedDescription: "A-Z, a-z, 0-9 or '-'",
            suggestions: ["retreat", "offsite-plan"]
        )
    }

    /// Dependency render fixture: long task/path text, match highlights via
    /// the `budget` filter, a nested-note row, an ID-less row, an
    /// already-added row, a guarded row, and closed history.
    private static var dependencyRenderCandidates: [CaptureCompletionCandidate] {
        [
            CaptureCompletionCandidate(
                replacement: "&cash:budget",
                taskRef: "12:cccc3333",
                blockID: "budget",
                statusSymbol: " ",
                statusName: "Todo",
                text: "Confirm grocery budget for the very long quarterly household spending review",
                section: "Errands",
                group: "open",
                notePath: "cash.md",
                locator: "cash"
            ),
            CaptureCompletionCandidate(
                replacement: "",
                taskRef: "1:dddd4444",
                requiresBlockID: true,
                statusSymbol: " ",
                statusName: "Todo",
                text: "Call the bank about the overdraft fee",
                blockIDSuggestions: ["call-bank"],
                group: "open",
                notePath: "cash.md",
                locator: "cash"
            ),
            CaptureCompletionCandidate(
                replacement: "&projects/shopping:weekly-list-with-a-very-long-block-id",
                taskRef: "4:eeee5555",
                blockID: "weekly-list-with-a-very-long-block-id",
                statusSymbol: "/",
                statusName: "In Progress",
                text: "Buy the weekly list",
                section: "Lists",
                group: "in_progress",
                notePath: "projects/shopping.md",
                locator: "projects/shopping"
            ),
            CaptureCompletionCandidate(
                replacement: "&cash:budget",
                taskRef: "12:cccc3333",
                blockID: "budget",
                statusSymbol: " ",
                statusName: "Todo",
                text: "Confirm grocery budget",
                group: "open",
                notePath: "cash.md",
                locator: "cash",
                alreadyDependency: true
            ),
            CaptureCompletionCandidate(
                replacement: "&sase:old-ship",
                taskRef: "2:ffff6666",
                blockID: "old-ship",
                statusSymbol: "x",
                statusName: "Done",
                text: "Ship old release",
                group: "completed",
                notePath: "sase.md",
                locator: "sase",
                disabledReason: "Completed tasks never block"
            ),
        ]
    }

    /// Complete render fixture: running and two worked today rows (most
    /// recent first, each with a Done capsule), an ID-less row, a sessions
    /// capsule, a disabled row, and per-note open rows. The filtered state
    /// also exercises the Today / All open tasks headers.
    private static var taskCompleteRenderCandidates: [CaptureCompletionCandidate] {
        [
            CaptureCompletionCandidate(
                replacement: "!sase:fix-flaky",
                taskRef: "1:41d049f2",
                blockID: "fix-flaky",
                statusSymbol: "*",
                statusName: "Next",
                statusType: "ON_HOLD",
                text: "Fix flaky gkeep test",
                group: "today",
                notePath: "sase.md",
                locator: "sase",
                today: TaskCompleteToday(
                    role: "running",
                    pomodoro: TaskCompleteTodayPomodoro(line: 2, name: "CAPTURE", timeRange: "0920-0950", status: "running"),
                    sessions: 1
                )
            ),
            CaptureCompletionCandidate(
                replacement: "!sase:evening-review",
                taskRef: "4:aa01bb02",
                blockID: "evening-review",
                statusSymbol: " ",
                statusName: "Ready",
                statusType: "TODO",
                text: "Evening review",
                group: "today",
                notePath: "sase.md",
                locator: "sase",
                today: TaskCompleteToday(
                    role: "worked",
                    pomodoro: TaskCompleteTodayPomodoro(line: 9, name: "EVENING", timeRange: "1800-1830", status: "completed"),
                    sessions: 0
                )
            ),
            CaptureCompletionCandidate(
                replacement: "!sase:outline",
                taskRef: "2:4911df91",
                blockID: "outline",
                statusSymbol: "/",
                statusName: "In Progress",
                statusType: "IN_PROGRESS",
                text: "Outline the talk",
                group: "today",
                notePath: "sase.md",
                locator: "sase",
                today: TaskCompleteToday(
                    role: "worked",
                    pomodoro: TaskCompleteTodayPomodoro(line: 5, name: "PLAN", timeRange: "0830-0855", status: "completed"),
                    sessions: 2
                )
            ),
            CaptureCompletionCandidate(
                replacement: "",
                taskRef: "3:f5826a74",
                requiresBlockID: true,
                statusSymbol: " ",
                statusName: "Ready",
                statusType: "TODO",
                text: "No id yet",
                blockIDSuggestions: ["no-id-yet"],
                group: "open",
                notePath: "sase.md",
                locator: "sase"
            ),
            CaptureCompletionCandidate(
                replacement: "",
                taskRef: "4:39f413d7",
                blockID: "water",
                statusSymbol: " ",
                statusName: "Ready",
                statusType: "TODO",
                text: "Water plants",
                group: "open",
                notePath: "sase.md",
                locator: "sase",
                disabledReason: "Recurring — complete it in Obsidian so Tasks writes the next occurrence",
                recurring: true
            ),
        ]
    }

    /// Project-task field for a trailing ` :` on a project-note bullet.
    private static var projectTaskField: CaptureBlockIDField {
        CaptureBlockIDField(
            route: "cash_goog_exit",
            relativeTarget: "cash_goog_exit.md",
            noteExists: false,
            marker: ":",
            markerRange: CaptureRange(start: 44, end: 45),
            intent: .new,
            body: "Draft the memo",
            allowedCharacter: "[A-Za-z0-9-]",
            allowedDescription: "A-Z, a-z, 0-9 or '-'",
            suggestions: ["draft-memo"],
            used: [
                CaptureUsedBlockID(
                    id: "prj",
                    line: 1,
                    isTask: true,
                    text: "Finish it"
                ),
            ]
        )
    }

    /// Missing-note Link field for `@old:`.
    private static var missingNoteField: CaptureBlockIDField {
        CaptureBlockIDField(
            route: "old",
            relativeTarget: "old.md",
            noteExists: false,
            marker: ":",
            markerRange: CaptureRange(start: 0, end: 5),
            intent: .link,
            allowedCharacter: "[A-Za-z0-9-]",
            allowedDescription: "A-Z, a-z, 0-9 or '-'"
        )
    }

    private static var sharedUsedIDs: [CaptureUsedBlockID] {
        [
            CaptureUsedBlockID(
                id: "tool",
                line: 36,
                isTask: true,
                statusSymbol: " ",
                statusName: "Todo",
                text: "Add `sase tool` command to wrap common tool calls!"
            ),
            CaptureUsedBlockID(
                id: "tool-registry",
                line: 41,
                isTask: true,
                statusSymbol: " ",
                statusName: "Todo",
                text: "Tool registry cleanup"
            ),
            CaptureUsedBlockID(
                id: "intro",
                line: 3,
                isTask: false,
                text: "Some paragraph"
            ),
        ]
    }

    /// Link candidates across two note headings with a nested depth-1 task,
    /// Pomodoro chips, and a sub-item count for the detail strip.
    private static var linkCandidates: [CaptureCompletionCandidate] {
        [
            CaptureCompletionCandidate(
                replacement: "tui-cli",
                route: "sase",
                blockID: "tui-cli",
                statusSymbol: "/",
                statusName: "In Progress",
                text: "Bug bash and improve sase TUI `command-mode` panel",
                section: "Next & In Progress",
                pomodoro: ActiveTaskPomodoro(line: 53, name: "SASE")
            ),
            CaptureCompletionCandidate(
                replacement: "recovery-panel",
                route: "sase",
                blockID: "recovery-panel",
                statusSymbol: "/",
                statusName: "In Progress",
                text: "Read and act on core_schema_skew_outage_recovery_ux!",
                section: "Next & In Progress",
                depth: 1,
                pomodoro: ActiveTaskPomodoro(
                    line: 71,
                    name: "FAST TESTS",
                    timeRange: "0900-0930",
                    isCurrent: true
                )
            ),
            CaptureCompletionCandidate(
                replacement: "tool",
                route: "sase",
                blockID: "tool",
                statusSymbol: " ",
                statusName: "Todo",
                text: "Add `sase tool` command to wrap common tool calls!",
                section: "Tasks",
                childCount: 12
            ),
        ]
    }
}
