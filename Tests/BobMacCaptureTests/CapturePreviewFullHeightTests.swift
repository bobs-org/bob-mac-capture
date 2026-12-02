import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

final class CapturePreviewFullHeightTests: XCTestCase {
    func testContentHeightPolicyIncludesTitlebarSafeAreaInset() {
        let base = CapturePanelContentHeightPolicy(displayScale: 1)
        let inset = CapturePanelContentHeightPolicy(safeAreaTopInset: 32, displayScale: 1)

        let emptyBase = base.metrics(editorHeight: 40, auxiliaryHeight: nil, footerHeight: 30)
        let emptyInset = inset.metrics(editorHeight: 40, auxiliaryHeight: nil, footerHeight: 30)
        XCTAssertEqual(emptyInset.idealContentHeight, emptyBase.idealContentHeight + 32)
        XCTAssertEqual(emptyInset.minimumVisibleContentHeight, emptyBase.minimumVisibleContentHeight + 32)

        let auxBase = base.metrics(editorHeight: 40, auxiliaryHeight: 60, footerHeight: 30)
        let auxInset = inset.metrics(editorHeight: 40, auxiliaryHeight: 60, footerHeight: 30)
        XCTAssertEqual(auxInset.idealContentHeight, auxBase.idealContentHeight + 32)
        XCTAssertEqual(auxInset.minimumVisibleContentHeight, auxBase.minimumVisibleContentHeight + 32)

        XCTAssertEqual(
            inset.nonEditorChromeHeight(footerHeight: 30, hasAuxiliary: false),
            base.nonEditorChromeHeight(footerHeight: 30, hasAuxiliary: false) + 32
        )
        XCTAssertEqual(
            inset.nonEditorChromeHeight(footerHeight: 30, hasAuxiliary: true),
            base.nonEditorChromeHeight(footerHeight: 30, hasAuxiliary: true) + 32
        )

        let tallScreen: CGFloat = 1600
        let baseBudget = CaptureEditorHeightBudget(
            availableScreenHeight: tallScreen,
            footerHeight: 40,
            auxiliary: nil,
            contentPolicy: base
        )
        let insetBudget = CaptureEditorHeightBudget(
            availableScreenHeight: tallScreen,
            footerHeight: 40,
            auxiliary: nil,
            contentPolicy: inset
        )
        XCTAssertEqual(baseBudget.maximumHeight - insetBudget.maximumHeight, 32)

        let tinyBase = CaptureEditorHeightBudget(
            availableScreenHeight: 80,
            footerHeight: 40,
            auxiliary: .overflow(idealHeight: 200),
            contentPolicy: base
        )
        let tinyInset = CaptureEditorHeightBudget(
            availableScreenHeight: 80,
            footerHeight: 40,
            auxiliary: .overflow(idealHeight: 200),
            contentPolicy: inset
        )
        XCTAssertEqual(tinyBase.maximumHeight, tinyBase.minimumEditorHeight)
        XCTAssertEqual(tinyInset.maximumHeight, tinyInset.minimumEditorHeight)

        let negative = CapturePanelContentHeightPolicy(safeAreaTopInset: -10, displayScale: 1)
        XCTAssertEqual(
            negative.nonEditorChromeHeight(footerHeight: 30, hasAuxiliary: false),
            base.nonEditorChromeHeight(footerHeight: 30, hasAuxiliary: false)
        )
        let infinite = CapturePanelContentHeightPolicy(safeAreaTopInset: .infinity, displayScale: 1)
        XCTAssertEqual(
            infinite.nonEditorChromeHeight(footerHeight: 30, hasAuxiliary: false),
            base.nonEditorChromeHeight(footerHeight: 30, hasAuxiliary: false)
        )
        let notANumber = CapturePanelContentHeightPolicy(safeAreaTopInset: .nan, displayScale: 1)
        XCTAssertEqual(
            notANumber.nonEditorChromeHeight(footerHeight: 30, hasAuxiliary: false),
            base.nonEditorChromeHeight(footerHeight: 30, hasAuxiliary: false)
        )
    }

    func testPreviewPaneHeightPolicyHoldsSettledHeightWhileLoading() {
        let floor = CapturePanelLayout.previewMinimumHeight

        XCTAssertEqual(
            CapturePreviewPaneHeightPolicy.minimumHeight(for: .loading, settledHeight: nil),
            floor
        )
        XCTAssertEqual(
            CapturePreviewPaneHeightPolicy.minimumHeight(for: .loading, settledHeight: 180),
            180
        )
        XCTAssertEqual(
            CapturePreviewPaneHeightPolicy.minimumHeight(for: .loading, settledHeight: 20),
            floor
        )

        let success = sampleSuccess()
        XCTAssertEqual(
            CapturePreviewPaneHeightPolicy.minimumHeight(for: .ready(success), settledHeight: 180),
            floor
        )
        XCTAssertEqual(
            CapturePreviewPaneHeightPolicy.minimumHeight(for: .ready(success), settledHeight: nil),
            floor
        )
        XCTAssertEqual(
            CapturePreviewPaneHeightPolicy.minimumHeight(
                for: .updating(success),
                settledHeight: 180
            ),
            floor
        )
        XCTAssertEqual(
            CapturePreviewPaneHeightPolicy.minimumHeight(for: .failed("boom"), settledHeight: 180),
            floor
        )
        XCTAssertEqual(
            CapturePreviewPaneHeightPolicy.minimumHeight(for: .failed("boom"), settledHeight: nil),
            floor
        )
    }

    @MainActor
    func testControllerPublishesTitlebarSafeAreaInset() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        panel.contentView?.layoutSubtreeIfNeeded()

        let expected = panel.contentView?.safeAreaInsets.top ?? 0
        XCTAssertEqual(model.titlebarSafeAreaInset, expected, accuracy: 0.5)
        XCTAssertGreaterThan(model.titlebarSafeAreaInset, 0)
    }

    @MainActor
    @available(macOS 26.0, *)
    func testPreviewPaneTakesNaturalHeight() throws {
        let close = try closeSuccessFixture("pomodoro-close-worked.json")
        let model = CapturePanelModel()
        model.previewResult = close
        model.previewResults = [close]
        model.previewState = .ready(close)

        let height = hostedPreviewHeight(for: model, width: 724)
        XCTAssertGreaterThan(height, CapturePanelLayout.previewMinimumHeight + 20)

        let loadingModel = CapturePanelModel()
        loadingModel.previewState = .loading
        let loadingHeight = hostedPreviewHeight(for: loadingModel, width: 724)
        XCTAssertEqual(loadingHeight, CapturePanelLayout.previewMinimumHeight + 20, accuracy: 0.5)
    }

    @MainActor
    @available(macOS 26.0, *)
    func testPreviewPaneWithBlocksIsTallerThanWithout() throws {
        let close = try closeSuccessFixture("pomodoro-close-blocks.json")
        XCTAssertFalse(close.pomodoroBlocks.isEmpty)
        let emptied = try successStrippingBlocks(close)
        XCTAssertEqual(emptied.pomodoroBlocks, [])

        // The block view adds real height at full and minimum panel widths.
        for width in [724, 620] as [CGFloat] {
            let withBlocks = hostedPreviewHeight(for: readyModel(for: close), width: width)
            let withoutBlocks = hostedPreviewHeight(for: readyModel(for: emptied), width: width)
            XCTAssertGreaterThan(
                withBlocks,
                withoutBlocks,
                "blocks should grow the pane at width \(width)"
            )
        }
    }

    @MainActor
    @available(macOS 26.0, *)
    func testPreviewPaneWithTaskBlocksIsTallerThanWithout() throws {
        let success = try taskBlockFixture("sub-bullet-task-block.json")
        XCTAssertFalse(success.taskBlocks.isEmpty)
        let emptied = try successStrippingTaskBlocks(success)
        XCTAssertEqual(emptied.taskBlocks, [])

        // The task card adds real height at full and minimum panel widths.
        for width in [724, 620] as [CGFloat] {
            let withBlocks = hostedPreviewHeight(for: readyModel(for: success), width: width)
            let withoutBlocks = hostedPreviewHeight(for: readyModel(for: emptied), width: width)
            XCTAssertGreaterThan(
                withBlocks,
                withoutBlocks,
                "task blocks should grow the pane at width \(width)"
            )
        }
    }

    @MainActor
    @available(macOS 26.0, *)
    func testLongTaskBlockFoldsShorterThanExpanded() throws {
        let success = try taskBlockFixture("sub-bullet-long-task-block.json")
        let block = try XCTUnwrap(success.taskBlocks.first)
        let presentation = CaptureTaskBlockPresentation(block: block, dryRun: success.dryRun)
        XCTAssertGreaterThan(presentation.rows.count, CaptureTaskBlockPresentation.foldThreshold)
        let folded = presentation.items(expandedFolds: [])
        let foldIDs = Set(folded.compactMap { item -> Int? in
            if case .fold(let fold) = item { return fold.id }
            return nil
        })
        XCTAssertFalse(foldIDs.isEmpty, "the long Work Log tail should fold")
        let expanded = presentation.items(expandedFolds: foldIDs)
        XCTAssertLessThan(folded.count, expanded.count)
        XCTAssertEqual(expanded.count, presentation.rows.count)

        // The folded card measures shorter than the fully expanded card.
        let foldedHeight = hostedCardHeight(items: folded, width: 724)
        let expandedHeight = hostedCardHeight(items: expanded, width: 724)
        XCTAssertGreaterThan(expandedHeight, foldedHeight)
    }

    @MainActor
    @available(macOS 26.0, *)
    func testMergeOriginDisclosureFitsNarrowCardsAndExpands() throws {
        let success = try taskBlockFixture("capture-merge-in-complete-two.json")
        let block = try XCTUnwrap(success.taskBlocks.first { $0.roles.contains("merge_target") })
        let presentation = CaptureTaskBlockPresentation(
            block: block,
            dryRun: success.dryRun,
            merges: success.merges
        )
        let folded = presentation.items(expandedFolds: [])
        let fold = try XCTUnwrap(
            folded.compactMap { item -> CaptureTaskBlockPresentation.FoldRun? in
                guard case .fold(let fold) = item, fold.style == .mergeOrigin else { return nil }
                return fold
            }.first)
        XCTAssertEqual(fold.accessibilityLabel, "Show merged rows from Alpha task, 1 note")

        let expanded = presentation.items(expandedFolds: [fold.id])
        for width in [620, 420] as [CGFloat] {
            let foldedHeight = hostedCardHeight(
                items: folded,
                width: width,
                onExpandFold: { _ in }
            )
            let expandedHeight = hostedCardHeight(items: expanded, width: width)
            XCTAssertGreaterThan(foldedHeight, 0, "collapsed disclosure at width \(width)")
            XCTAssertGreaterThan(
                expandedHeight,
                foldedHeight,
                "expanded source rows should wrap and remain visible at width \(width)"
            )
        }
    }

    @MainActor
    @available(macOS 26.0, *)
    func testPreviewPaneStacksCloseCardAndPomodoroBlocksWhenReadyAndHeld() throws {
        let s0 = try closeSuccessMutatingPomodoroBlocks { $0 = [] }
        let s1 = try closeSuccessMutatingPomodoroBlocks { _ in }
        let s2 = try closeSuccessMutatingPomodoroBlocks { blocks in
            blocks.append(contentsOf: blocks)
        }
        XCTAssertEqual(s0.pomodoroBlocks, [])
        XCTAssertEqual(s1.pomodoroBlocks.count, 2)
        XCTAssertEqual(s2.pomodoroBlocks.count, 4)

        for width in [620, 760] as [CGFloat] {
            let ready0 = hostedPreviewHeight(for: readyModel(for: s0), width: width)
            let ready1 = hostedPreviewHeight(for: readyModel(for: s1), width: width)
            let ready2 = hostedPreviewHeight(for: readyModel(for: s2), width: width)
            XCTAssertGreaterThan(
                ready1 - ready0,
                40,
                "ready close card plus blocks should stack at width \(width)"
            )
            XCTAssertGreaterThan(
                ready2 - ready1,
                40,
                "ready doubled blocks should add the same stack at width \(width)"
            )
            XCTAssertEqual(
                ready1 - ready0,
                ready2 - ready1,
                accuracy: 2,
                "ready block-pair height should be additive at width \(width)"
            )

            let held0 = hostedPreviewHeight(for: heldModel(for: s0), width: width)
            let held1 = hostedPreviewHeight(for: heldModel(for: s1), width: width)
            let held2 = hostedPreviewHeight(for: heldModel(for: s2), width: width)
            XCTAssertGreaterThan(
                held1 - held0,
                40,
                "held close card plus blocks should stack at width \(width)"
            )
            XCTAssertGreaterThan(
                held2 - held1,
                40,
                "held doubled blocks should add the same stack at width \(width)"
            )
            XCTAssertEqual(
                held1 - held0,
                held2 - held1,
                accuracy: 2,
                "held block-pair height should be additive at width \(width)"
            )

            XCTAssertEqual(held0, ready0, accuracy: 1)
            XCTAssertEqual(held1, ready1, accuracy: 1)
            XCTAssertEqual(held2, ready2, accuracy: 1)
        }
    }

    @MainActor
    @available(macOS 26.0, *)
    func testPreviewPaneHoldsHeightWhileReloading() throws {
        let close = try closeSuccessFixture("pomodoro-close-worked.json")
        let model = CapturePanelModel()
        model.previewResult = close
        model.previewResults = [close]
        model.previewState = .ready(close)

        let pane = PreviewPane(model: model, preview: model.previewPresentation)
        let hostingView = NSHostingView(rootView: pane.frame(width: 724))
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        hostingView.layoutSubtreeIfNeeded()
        let readyHeight = hostingView.fittingSize.height
        XCTAssertGreaterThan(readyHeight, CapturePanelLayout.previewMinimumHeight + 20)

        model.previewState = .loading
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        hostingView.layoutSubtreeIfNeeded()
        let loadingHeight = hostingView.fittingSize.height
        XCTAssertGreaterThan(loadingHeight, CapturePanelLayout.previewMinimumHeight + 20)
        XCTAssertEqual(loadingHeight, readyHeight, accuracy: 1.0)
    }

    @MainActor
    @available(macOS 26.0, *)
    func testCloseRowLongTitleDoesNotGrowPreviewHeightWorked() throws {
        let original = try closeSuccessFixture("pomodoro-close-worked.json")
        let long = try closeSuccessLengtheningTaskText(in: "pomodoro-close-worked.json") {
            ($0["index"] as? NSNumber)?.intValue == 1
        }
        for width in [620, 760] as [CGFloat] {
            let originalHeight = hostedPreviewHeight(for: readyModel(for: original), width: width)
            let longHeight = hostedPreviewHeight(for: readyModel(for: long), width: width)
            XCTAssertEqual(
                longHeight,
                originalHeight,
                accuracy: 1.0,
                "long worked title should truncate, not wrap the transition at width \(width)"
            )
        }
    }

    @MainActor
    @available(macOS 26.0, *)
    func testCloseRowLongTitleDoesNotGrowPreviewHeightLinked() throws {
        let original = try closeSuccessFixture("pomodoro-close-link.json")
        let long = try closeSuccessLengtheningTaskText(in: "pomodoro-close-link.json") {
            ($0["block_id"] as? String) == "ready"
        }
        for width in [620, 760] as [CGFloat] {
            let originalHeight = hostedPreviewHeight(for: readyModel(for: original), width: width)
            let longHeight = hostedPreviewHeight(for: readyModel(for: long), width: width)
            XCTAssertEqual(
                longHeight,
                originalHeight,
                accuracy: 1.0,
                "long linked title should truncate, not wrap the transition at width \(width)"
            )
        }
    }

    private func closeSuccessMutatingPomodoroBlocks(
        _ mutate: (inout [[String: Any]]) -> Void
    ) throws -> CaptureCommandSuccess {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let data = try Data(
            contentsOf: fixtures.appendingPathComponent("pomodoro-close-blocks.json")
        )
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "CapturePreviewFullHeightTests", code: 8)
        }
        var blocks = object["pomodoro_blocks"] as? [[String: Any]] ?? []
        mutate(&blocks)
        object["pomodoro_blocks"] = blocks
        let mutated = try JSONSerialization.data(withJSONObject: object)
        let response = try JSONDecoder().decode(CaptureCommandResponse.self, from: mutated)
        guard case .success(let success) = response else {
            throw NSError(domain: "CapturePreviewFullHeightTests", code: 9)
        }
        return success
    }

    private func closeSuccessLengtheningTaskText(
        in fixture: String,
        matching matches: ([String: Any]) -> Bool
    ) throws -> CaptureCommandSuccess {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let data = try Data(contentsOf: fixtures.appendingPathComponent(fixture))
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            var close = object["pomodoro_close"] as? [String: Any],
            var tasks = close["tasks"] as? [[String: Any]]
        else {
            throw NSError(domain: "CapturePreviewFullHeightTests", code: 5)
        }
        let longTitle = String(repeating: "Long task title ", count: 20)
        guard let index = tasks.firstIndex(where: matches) else {
            throw NSError(domain: "CapturePreviewFullHeightTests", code: 6)
        }
        tasks[index]["text"] = longTitle
        close["tasks"] = tasks
        object["pomodoro_close"] = close
        let mutated = try JSONSerialization.data(withJSONObject: object)
        let response = try JSONDecoder().decode(CaptureCommandResponse.self, from: mutated)
        guard case .success(let success) = response else {
            throw NSError(domain: "CapturePreviewFullHeightTests", code: 7)
        }
        return success
    }

    @MainActor
    @available(macOS 26.0, *)
    private func hostedPreviewHeight(for model: CapturePanelModel, width: CGFloat) -> CGFloat {
        let pane = PreviewPane(model: model, preview: model.previewPresentation)
        let hostingView = NSHostingView(rootView: pane.frame(width: width))
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        hostingView.layoutSubtreeIfNeeded()
        return hostingView.fittingSize.height
    }

    @MainActor
    private func readyModel(for success: CaptureCommandSuccess) -> CapturePanelModel {
        let model = CapturePanelModel()
        model.previewResult = success
        model.previewResults = [success]
        model.previewState = .ready(success)
        return model
    }

    @MainActor
    private func heldModel(for success: CaptureCommandSuccess) -> CapturePanelModel {
        let model = CapturePanelModel()
        model.previewResult = success
        model.previewResults = [success]
        model.previewState = .updating(success)
        return model
    }

    @MainActor
    @available(macOS 26.0, *)
    private func hostedCardHeight(
        items: [CaptureTaskBlockPresentation.Item],
        width: CGFloat,
        onExpandFold: ((Int) -> Void)? = nil
    ) -> CGFloat {
        let hostingView = NSHostingView(
            rootView: BlockDiffCard(
                railTint: .orange,
                items: items,
                headlineEmphasis: true,
                onExpandFold: onExpandFold
            )
            .frame(width: width)
        )
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        hostingView.layoutSubtreeIfNeeded()
        return hostingView.fittingSize.height
    }

    private func taskBlockFixture(_ name: String) throws -> CaptureCommandSuccess {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let data = try Data(contentsOf: fixtures.appendingPathComponent(name))
        let response = try JSONDecoder().decode(CaptureCommandResponse.self, from: data)
        guard case .success(let success) = response else {
            XCTFail("expected a successful Bob task-block response in \(name)")
            throw NSError(domain: "CapturePreviewFullHeightTests", code: 3)
        }
        return success
    }

    private func successStrippingTaskBlocks(_ success: CaptureCommandSuccess) throws -> CaptureCommandSuccess {
        let data = try JSONEncoder().encode(success)
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "CapturePreviewFullHeightTests", code: 4)
        }
        object.removeValue(forKey: "task_blocks")
        let stripped = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(CaptureCommandSuccess.self, from: stripped)
    }

    private func successStrippingBlocks(_ success: CaptureCommandSuccess) throws -> CaptureCommandSuccess {
        let data = try JSONEncoder().encode(success)
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "CapturePreviewFullHeightTests", code: 2)
        }
        object.removeValue(forKey: "pomodoro_blocks")
        let stripped = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(CaptureCommandSuccess.self, from: stripped)
    }

    private func closeSuccessFixture(_ name: String) throws -> CaptureCommandSuccess {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        let data = try Data(contentsOf: fixtures.appendingPathComponent(name))
        let response = try JSONDecoder().decode(CaptureCommandResponse.self, from: data)
        guard case .success(let success) = response else {
            XCTFail("expected a successful Bob close response")
            throw NSError(domain: "CapturePreviewFullHeightTests", code: 1)
        }
        return success
    }

    private func sampleSuccess() -> CaptureCommandSuccess {
        CaptureCommandSuccess(
            ok: true,
            dryRun: true,
            routed: true,
            route: "Cash",
            routeLabel: "Cash.md",
            relativeTarget: "Cash.md",
            target: "/tmp/Cash.md",
            text: "Call bank",
            taskLine: "- [ ] Call bank",
            kind: "task",
            created: "2026-08-14",
            placement: "append"
        )
    }
}
