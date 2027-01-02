import AppKit
import Carbon
import Combine
import CaptureCore
import ServiceManagement
import XCTest

@testable import BobMacCapture

final class BobMacCaptureTests: XCTestCase {
    @MainActor
    func testPanelHasStableNonActivatingStyleInInitializer() {
        let panel = CapturePanelController.makePanel()

        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.styleMask.contains(.titled))
        XCTAssertTrue(panel.styleMask.contains(.fullSizeContentView))
        XCTAssertTrue(panel.styleMask.contains(.resizable))
        XCTAssertTrue(panel.isFloatingPanel)
        XCTAssertEqual(panel.level, .floating)
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertEqual(panel.contentMinSize.width, CapturePanelLayout.panelMinimumContentWidth)

        let contentSize = panel.contentRect(forFrameRect: panel.frame).size
        XCTAssertEqual(contentSize.height, CapturePanelLayout.panelFallbackContentHeight)
        XCTAssertLessThan(contentSize.height, 420)
        XCTAssertGreaterThanOrEqual(contentSize.width, panel.contentMinSize.width)
    }

    func testContentHeightPolicyComposesEmptyAndAuxiliaryStates() {
        let policy = CapturePanelContentHeightPolicy(
            titlebarDragInset: 20,
            rootPadding: 10,
            sectionSpacing: 5,
            displayScale: 1
        )

        let empty = policy.metrics(editorHeight: 40, auxiliaryHeight: nil, footerHeight: 30)
        XCTAssertEqual(empty.idealContentHeight, 105)
        XCTAssertEqual(empty.minimumVisibleContentHeight, 105)

        let withAuxiliary = policy.metrics(editorHeight: 40, auxiliaryHeight: 60, footerHeight: 30)
        XCTAssertEqual(withAuxiliary.idealContentHeight, 170)
        XCTAssertEqual(withAuxiliary.minimumVisibleContentHeight, 110)
    }

    func testStashPickerHeightPolicySizesRowsAndActionChrome() {
        let oneEntry = CanceledDraftStashPickerHeightPolicy(entryCount: 1)
        let fiveEntries = CanceledDraftStashPickerHeightPolicy(entryCount: 5)
        let moreThanFiveEntries = CanceledDraftStashPickerHeightPolicy(entryCount: 36)

        let oneRowViewport = CapturePanelLayout.stashListPadding * 2 + CapturePanelLayout.stashRowHeight
        let cappedViewport = CapturePanelLayout.stashListPadding * 2
            + CapturePanelLayout.stashRowHeight * CGFloat(CapturePanelLayout.stashVisibleRows)
            + CapturePanelLayout.stashRowSpacing * CGFloat(CapturePanelLayout.stashVisibleRows - 1)
        let actionChrome = CapturePanelLayout.stashPickerPadding * 2
            + CapturePanelLayout.stashPickerContentSpacing
            + CapturePanelLayout.stashClearButtonHeight

        XCTAssertEqual(oneEntry.visibleRowCount, 1)
        XCTAssertEqual(oneEntry.rowViewportHeight, oneRowViewport)
        XCTAssertEqual(oneEntry.minimumVisibleHeight, actionChrome)
        XCTAssertEqual(oneEntry.idealHeight, oneRowViewport + actionChrome)

        XCTAssertEqual(fiveEntries.visibleRowCount, 5)
        XCTAssertEqual(fiveEntries.rowViewportHeight, cappedViewport)
        XCTAssertEqual(fiveEntries.idealHeight, cappedViewport + actionChrome)

        XCTAssertEqual(moreThanFiveEntries.visibleRowCount, 5)
        XCTAssertEqual(moreThanFiveEntries.rowViewportHeight, fiveEntries.rowViewportHeight)
        XCTAssertEqual(moreThanFiveEntries.idealHeight, fiveEntries.idealHeight)
        XCTAssertLessThan(oneEntry.idealHeight, fiveEntries.idealHeight)
    }

    func testContentHeightPolicyIncludesStashRequiredVisibleAuxiliaryHeight() {
        let policy = CapturePanelContentHeightPolicy(
            titlebarDragInset: 20,
            rootPadding: 10,
            sectionSpacing: 5,
            displayScale: 1
        )
        let stashHeight = CanceledDraftStashPickerHeightPolicy(entryCount: 1).auxiliaryHeight

        let stash = policy.metrics(editorHeight: 40, auxiliary: stashHeight, footerHeight: 30)

        XCTAssertEqual(stash.idealContentHeight, 110 + stashHeight.idealHeight)
        XCTAssertEqual(stash.minimumVisibleContentHeight, 110 + stashHeight.minimumVisibleHeight)
        XCTAssertGreaterThan(stash.idealContentHeight, stash.minimumVisibleContentHeight)
        XCTAssertGreaterThan(stash.minimumVisibleContentHeight, 110)
    }

    func testContentHeightPolicyUsesMeasuredFooterAndDisplayScaleRounding() {
        let policy = CapturePanelContentHeightPolicy(
            titlebarDragInset: 28,
            rootPadding: 18,
            sectionSpacing: 12,
            displayScale: 2
        )

        let shortFooter = policy.metrics(
            editorHeight: 42.1,
            auxiliaryHeight: nil,
            footerHeight: 37.2
        )
        let tallFooter = policy.metrics(
            editorHeight: 42.1,
            auxiliaryHeight: nil,
            footerHeight: 47.2
        )

        XCTAssertEqual(shortFooter.idealContentHeight, 137.5)
        XCTAssertEqual(shortFooter.minimumVisibleContentHeight, 137.5)
        XCTAssertEqual(tallFooter.idealContentHeight, 147.5)
        XCTAssertEqual(tallFooter.minimumVisibleContentHeight, 147.5)
    }

    func testSizerClampsIdealHeightToFloorCeilingAndPixelRounding() {
        let sizer = CapturePanelWindowSizer(
            minimumContentHeight: 100,
            maximumContentHeight: 500,
            screenMargin: 20,
            displayScale: 1
        )

        XCTAssertEqual(
            sizer.contentHeight(for: contentMetrics(ideal: 10, minimum: 40), availableScreenHeight: nil),
            100
        )
        XCTAssertEqual(
            sizer.contentHeight(for: contentMetrics(ideal: 900, minimum: 120), availableScreenHeight: nil),
            500
        )
        XCTAssertEqual(
            sizer.contentHeight(for: contentMetrics(ideal: 234.2, minimum: 120), availableScreenHeight: nil),
            235
        )
        XCTAssertEqual(
            sizer.contentHeight(for: contentMetrics(ideal: 480, minimum: 120), availableScreenHeight: 300),
            260
        )
    }

    func testSizerPreservesPersistentMinimumUnlessScreenIsTooShort() {
        let sizer = CapturePanelWindowSizer(
            minimumContentHeight: 100,
            maximumContentHeight: 500,
            screenMargin: 20,
            displayScale: 1
        )

        XCTAssertEqual(
            sizer.contentHeight(for: contentMetrics(ideal: 120, minimum: 180), availableScreenHeight: 600),
            180
        )
        XCTAssertEqual(
            sizer.contentHeight(for: contentMetrics(ideal: 900, minimum: 180), availableScreenHeight: 300),
            260
        )
        XCTAssertEqual(
            sizer.contentHeight(for: contentMetrics(ideal: 900, minimum: 280), availableScreenHeight: 300),
            260
        )
    }

    func testSizerAppliesStashMetricsAndClampsOnlyWhenScreenIsTooShort() {
        let policy = CapturePanelContentHeightPolicy(
            titlebarDragInset: 20,
            rootPadding: 10,
            sectionSpacing: 5,
            displayScale: 1
        )
        let stashMetrics = policy.metrics(
            editorHeight: 40,
            auxiliary: CanceledDraftStashPickerHeightPolicy(entryCount: 1).auxiliaryHeight,
            footerHeight: 30
        )
        let normalSizer = CapturePanelWindowSizer(
            minimumContentHeight: 100,
            maximumContentHeight: 500,
            screenMargin: 20,
            displayScale: 1
        )
        let lowMaximumSizer = CapturePanelWindowSizer(
            minimumContentHeight: 100,
            maximumContentHeight: stashMetrics.minimumVisibleContentHeight - 10,
            screenMargin: 20,
            displayScale: 1
        )

        XCTAssertEqual(
            normalSizer.contentHeight(for: stashMetrics, availableScreenHeight: 900),
            stashMetrics.idealContentHeight
        )
        XCTAssertEqual(
            lowMaximumSizer.contentHeight(for: stashMetrics, availableScreenHeight: nil),
            stashMetrics.minimumVisibleContentHeight
        )
        XCTAssertEqual(
            normalSizer.contentHeight(
                for: stashMetrics,
                availableScreenHeight: stashMetrics.minimumVisibleContentHeight + 20
            ),
            stashMetrics.minimumVisibleContentHeight - 20
        )
    }

    func testSizerFramePreservesTopEdgeOriginXAndWidthWhenGrowingAndShrinking() {
        let sizer = CapturePanelWindowSizer()
        let visibleFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let currentFrame = NSRect(x: 100, y: 400, width: 760, height: 200)

        let grown = sizer.frame(
            forCurrentFrame: currentFrame,
            contentHeight: 300,
            chromeHeight: 0,
            visibleFrame: visibleFrame
        )
        XCTAssertEqual(grown.maxY, currentFrame.maxY)
        XCTAssertEqual(grown.origin.x, currentFrame.origin.x)
        XCTAssertEqual(grown.width, currentFrame.width)
        XCTAssertEqual(grown.height, 300)

        let shrunk = sizer.frame(
            forCurrentFrame: currentFrame,
            contentHeight: 100,
            chromeHeight: 0,
            visibleFrame: visibleFrame
        )
        XCTAssertEqual(shrunk.maxY, currentFrame.maxY)
        XCTAssertEqual(shrunk.origin.x, currentFrame.origin.x)
        XCTAssertEqual(shrunk.width, currentFrame.width)
        XCTAssertEqual(shrunk.height, 100)
    }

    func testSizerFramePushesUpWhenGrowingPastScreenBottom() {
        let sizer = CapturePanelWindowSizer()
        let visibleFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let currentFrame = NSRect(x: 100, y: 20, width: 760, height: 120)

        let grown = sizer.frame(
            forCurrentFrame: currentFrame,
            contentHeight: 600,
            chromeHeight: 0,
            visibleFrame: visibleFrame
        )

        XCTAssertTrue(visibleFrame.contains(grown))
        XCTAssertEqual(grown.height, 600)
    }

    func testSizerUsesScreenLimitAsSoleCeilingWhenMaximumIsNil() {
        let sizer = CapturePanelWindowSizer(
            minimumContentHeight: 100,
            maximumContentHeight: nil,
            screenMargin: 24,
            displayScale: 1
        )
        let availableScreenHeight: CGFloat = 800
        let screenLimit = availableScreenHeight - 2 * 24

        XCTAssertEqual(
            sizer.contentHeight(
                for: contentMetrics(ideal: 10_000, minimum: 120),
                availableScreenHeight: availableScreenHeight
            ),
            screenLimit
        )
        XCTAssertEqual(screenLimit, 752)
    }

    func testSizerDoesNotRoundAboveScreenLimit() {
        let sizer = CapturePanelWindowSizer(
            minimumContentHeight: 100,
            maximumContentHeight: nil,
            screenMargin: 24,
            displayScale: 2
        )
        let availableScreenHeight: CGFloat = 801.25
        let rawScreenLimit = availableScreenHeight - 2 * 24
        let result = sizer.contentHeight(
            for: contentMetrics(ideal: 10_000, minimum: 120),
            availableScreenHeight: availableScreenHeight
        )

        XCTAssertLessThanOrEqual(result, rawScreenLimit)
        XCTAssertEqual(result, 753)
        XCTAssertEqual(rawScreenLimit, 753.25)
    }

    @MainActor
    func testReceiveContentMetricsGrowsAndKeepsTopEdge() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let initialFrame = panel.frame
        let initialContentHeight = panel.contentRect(forFrameRect: panel.frame).size.height
        let metrics = contentMetrics(ideal: initialContentHeight + 120, minimum: initialContentHeight)
        let visibleFrame = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let expectedContentHeight = CapturePanelWindowSizer(
            displayScale: panel.screen?.backingScaleFactor ?? 1
        ).contentHeight(
            for: metrics,
            availableScreenHeight: visibleFrame?.height
        )
        let expectedFrame = CapturePanelWindowSizer(
            displayScale: panel.screen?.backingScaleFactor ?? 1
        ).frame(
            forCurrentFrame: initialFrame,
            contentHeight: expectedContentHeight,
            chromeHeight: initialFrame.height - initialContentHeight,
            visibleFrame: visibleFrame ?? NSRect(
                x: -1_000_000,
                y: -1_000_000,
                width: 2_000_000,
                height: 2_000_000
            )
        )

        controller.receiveContentMetrics(metrics)

        let grownFrame = panel.frame
        XCTAssertGreaterThan(grownFrame.height, initialFrame.height)
        XCTAssertEqual(grownFrame.maxY, expectedFrame.maxY, accuracy: 0.5)
        XCTAssertEqual(grownFrame.origin.x, expectedFrame.origin.x)
        XCTAssertEqual(grownFrame.width, expectedFrame.width)
    }

    @MainActor
    func testReceiveContentMetricsIsIdempotentForARepeatedMeasurement() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let initialContentHeight = panel.contentRect(forFrameRect: panel.frame).size.height
        let metrics = contentMetrics(ideal: initialContentHeight + 120, minimum: initialContentHeight)

        controller.receiveContentMetrics(metrics)
        let firstAppliedFrame = panel.frame

        controller.receiveContentMetrics(metrics)

        XCTAssertEqual(panel.frame, firstAppliedFrame)
    }

    @MainActor
    func testReceiveStashContentMetricsGrowsFromCompactAndShrinksAfterDismissal() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let visibleFrame = panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let displayScale = panel.screen?.backingScaleFactor ?? 1
        let policy = CapturePanelContentHeightPolicy(displayScale: displayScale)
        let compactMetrics = policy.metrics(editorHeight: 42, auxiliaryHeight: nil, footerHeight: 40)
        let stashMetrics = policy.metrics(
            editorHeight: 42,
            auxiliary: CanceledDraftStashPickerHeightPolicy(
                entryCount: 1,
                displayScale: displayScale
            ).auxiliaryHeight,
            footerHeight: 40
        )
        let sizer = CapturePanelWindowSizer(displayScale: displayScale)
        let expectedStashContentHeight = sizer.contentHeight(
            for: stashMetrics,
            availableScreenHeight: visibleFrame.height
        )
        let initialContentHeight = panel.contentRect(forFrameRect: panel.frame).height
        let chromeHeight = panel.frame.height - initialContentHeight
        let topY = min(
            visibleFrame.maxY - 20,
            visibleFrame.minY + expectedStashContentHeight + chromeHeight + 80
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

        controller.receiveContentMetrics(stashMetrics)
        let stashFrame = panel.frame

        XCTAssertGreaterThan(stashFrame.height, compactFrame.height)
        XCTAssertEqual(
            panel.contentRect(forFrameRect: stashFrame).height,
            expectedStashContentHeight,
            accuracy: 0.5
        )
        XCTAssertEqual(stashFrame.maxY, compactFrame.maxY, accuracy: 0.5)

        controller.receiveContentMetrics(stashMetrics)
        XCTAssertEqual(panel.frame, stashFrame)

        controller.receiveContentMetrics(compactMetrics)

        XCTAssertEqual(
            panel.contentRect(forFrameRect: panel.frame).height,
            compactContentHeight,
            accuracy: 0.5
        )
        XCTAssertLessThan(panel.frame.height, stashFrame.height)
    }

    @MainActor
    func testShowReplayRestoresCachedMetricsAfterFallbackSizedFrame() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let metrics = contentMetrics(ideal: 320, minimum: 180)

        controller.receiveContentMetrics(metrics)
        let measuredContentHeight = panel.contentRect(forFrameRect: panel.frame).height

        panel.contentMinSize = CapturePanelLayout.panelMinimumContentSize
        panel.contentMaxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        panel.setContentSize(
            NSSize(
                width: panel.contentRect(forFrameRect: panel.frame).width,
                height: CapturePanelLayout.panelFallbackContentHeight
            )
        )
        XCTAssertNotEqual(panel.contentRect(forFrameRect: panel.frame).height, measuredContentHeight)

        controller.replayLatestContentMetricsForPresentation()

        XCTAssertEqual(
            panel.contentRect(forFrameRect: panel.frame).height,
            measuredContentHeight,
            accuracy: 0.5
        )
    }

    @MainActor
    func testMetricsReceivedBeforePanelCreationAreCachedForReplay() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let metrics = contentMetrics(ideal: 280, minimum: 180)

        controller.receiveContentMetrics(metrics)
        let panel = controller.makePanelIfNeeded()
        let expectedContentHeight = panel.contentMaxSize.height
        controller.replayLatestContentMetricsForPresentation()

        XCTAssertEqual(
            panel.contentRect(forFrameRect: panel.frame).height,
            expectedContentHeight,
            accuracy: 0.5
        )
    }

    @MainActor
    func testReceiveContentMetricsIgnoresDegenerateMeasurements() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let initialFrame = panel.frame

        controller.receiveContentMetrics(contentMetrics(ideal: 0, minimum: 0))
        controller.receiveContentMetrics(contentMetrics(ideal: -40, minimum: 20))
        controller.receiveContentMetrics(contentMetrics(ideal: .nan, minimum: 20))
        controller.receiveContentMetrics(contentMetrics(ideal: .infinity, minimum: 20))

        XCTAssertEqual(panel.frame, initialFrame)
    }

    @MainActor
    func testWindowWillResizePinsHeightAndPassesWidthThrough() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        controller.receiveContentMetrics(contentMetrics(ideal: 300, minimum: 180))

        let tallerProposal = NSSize(width: panel.frame.width, height: panel.frame.height + 200)
        let resolvedForTaller = controller.windowWillResize(panel, to: tallerProposal)
        XCTAssertEqual(resolvedForTaller.height, panel.frame.height, accuracy: 0.5)

        let widerProposal = NSSize(width: panel.frame.width + 150, height: panel.frame.height)
        let resolvedForWider = controller.windowWillResize(panel, to: widerProposal)
        XCTAssertEqual(resolvedForWider.width, widerProposal.width)
        XCTAssertEqual(resolvedForWider.height, panel.frame.height, accuracy: 0.5)
    }

    func testKeyRouterMatchesCaptureShortcuts() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36)), .submit)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36, modifiers: .control)), .submitAndOpen)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36, modifiers: .command)), .submitAndOpen)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 76, modifiers: .control)), .submitAndOpen)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: [.control, .command])),
            .submitAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: [.control, .capsLock])),
            .submitAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 76, modifiers: [.control, .numericPad])),
            .submitAndOpen
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36, modifiers: .shift)), .insertNewline)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36, modifiers: .option)), .insertNewline)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 38, modifiers: .control)), .insertBulletNewline)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 32, modifiers: .control)),
            .deleteToBeginningOfLineOrPreviousLine
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: .command)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: [.control, .shift])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: [.control, .option])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: [.control, .command])))
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53)), .escape)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 33, modifiers: .control)), .escape)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 33, modifiers: .control), completionVisible: true),
            .escape
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 33)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 33, modifiers: .shift)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 33, modifiers: .command)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 33, modifiers: .option)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 33, modifiers: [.control, .shift])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 33, modifiers: [.control, .command])))
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 49, modifiers: .control),
                context: CaptureKeyRoutingContext(sasePayloadCaret: true)),
            .openSaseCompletion
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 49, modifiers: .control),
                context: CaptureKeyRoutingContext(
                    completionVisible: true, saseCompletionVisible: true, sasePayloadCaret: true)),
            .openSaseCompletion
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 49, modifiers: .control),
                context: CaptureKeyRoutingContext(completionVisible: true, sasePayloadCaret: true))
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 49, modifiers: .control),
                context: CaptureKeyRoutingContext())
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 8, modifiers: .control)), .stashDraftAndClose)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 8, modifiers: .control), completionVisible: true),
            .stashDraftAndClose
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 8)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 8, modifiers: .command)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 8, modifiers: [.control, .shift])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 8, modifiers: [.control, .command])))
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 1, modifiers: .control)), .toggleStashPicker)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 17, modifiers: .control)), .toggleTemplateShelf)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 1, modifiers: .command)), .saveTemplate)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 1)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 1, modifiers: [.control, .shift])))
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 42, modifiers: .command)),
            .openTodayPomodoro
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 42, modifiers: .command), completionVisible: true),
            .openTodayPomodoro
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 42, modifiers: .command),
                context: CaptureKeyRoutingContext(pickerChipVisible: true)
            ),
            .openTodayPomodoro
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 42)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 42, modifiers: .control)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 42, modifiers: [.command, .shift])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 42, modifiers: [.command, .option])))
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36), completionVisible: true), .acceptCompletion)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .control), completionVisible: true),
            .acceptCompletionThenSubmitAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .command), completionVisible: true),
            .acceptCompletionThenSubmitAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: [.control, .shift])),
            .submitAndCopy
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: [.control, .shift]), completionVisible: true),
            .acceptCompletionThenSubmitAndCopy
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .shift), completionVisible: true),
            .insertNewline
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .option), completionVisible: true),
            .insertNewline
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 38, modifiers: .control), completionVisible: true),
            .insertBulletNewline
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 31, modifiers: [.control, .shift]), completionVisible: true),
            .insertLineAbove
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 32, modifiers: .control), completionVisible: true),
            .deleteToBeginningOfLineOrPreviousLine
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 34, modifiers: .control)))
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48), completionVisible: true), .acceptCompletion)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 125), completionVisible: true), .nextCompletion)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 126), completionVisible: true), .previousCompletion)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 45, modifiers: .control), completionVisible: true),
            .nextCompletion
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 35, modifiers: .control), completionVisible: true),
            .previousCompletion
        )
    }

    func testReturnSubmitsPastAFinishedRecipeRow() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(
            completionVisible: true, saseCompletionVisible: true, saseSelectionIsFinished: true)
        for (modifiers, expected): (NSEvent.ModifierFlags, CaptureKeyCommand) in [
            ([], .submit),
            ([.control], .submitAndOpen),
            ([.command], .submitAndOpen),
            ([.control, .shift], .submitAndCopy),
        ] {
            let event = keyEvent(keyCode: 36, modifiers: modifiers)
            XCTAssertEqual(router.command(for: event, context: context), expected)
        }
        // Every other key still works on the row.
        let tab = keyEvent(keyCode: 48)
        XCTAssertEqual(router.command(for: tab, context: context), .acceptCompletion)
        let down = keyEvent(keyCode: 125)
        XCTAssertEqual(router.command(for: down, context: context), .nextCompletion)
    }

    func testControlShiftReturnRoutesCopyByCaptureSurface() {
        let router = CaptureKeyCommandRouter()
        let controlShiftReturn = keyEvent(keyCode: 36, modifiers: [.control, .shift])
        let controlShiftEnter = keyEvent(keyCode: 76, modifiers: [.control, .shift])
        let controlShiftCapsReturn = keyEvent(
            keyCode: 36, modifiers: [.control, .shift, .capsLock])

        XCTAssertEqual(router.command(for: controlShiftReturn), .submitAndCopy)
        XCTAssertEqual(router.command(for: controlShiftEnter), .submitAndCopy)
        XCTAssertEqual(router.command(for: controlShiftCapsReturn), .submitAndCopy)
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(completionVisible: true)
            ),
            .acceptCompletionThenSubmitAndCopy
        )
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(
                    completionVisible: true, completionHasSelection: false)
            ),
            .submitAndCopy
        )
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(pickerVisible: true)
            ),
            .acceptPickerRowAndSubmitAndCopy
        )
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(pickerHasSelection: false, pickerVisible: true)
            ),
            .submitAndCopy
        )
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(
                    pickerVisible: true, pickerSourceIsNoteGoto: true)
            ),
            .consumeKey
        )
        for context in [
            CaptureKeyRoutingContext(recordCardActive: true),
            CaptureKeyRoutingContext(taskIDPromptVisible: true),
            CaptureKeyRoutingContext(pomodoroNamePromptVisible: true),
        ] {
            XCTAssertEqual(router.command(for: controlShiftReturn, context: context), .consumeKey)
        }
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(
                    typeExpansionArmed: true, typeExpansionLeadApplied: true)
            ),
            .typeExpansionTab
        )
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(
                    typeExpansionArmed: true, typeExpansionReturnGraceActive: true)
            ),
            .typeExpansionTab
        )
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(moveChoiceVisible: true)
            ),
            .confirmMoveChoiceAndCopy
        )
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(pullInChoiceVisible: true)
            ),
            .confirmPullInChoiceAndCopy
        )
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(inboxRouteChoiceVisible: true)
            ),
            .confirmInboxRouteChoiceAndCopy
        )
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(refParentPickerVisible: true)
            ),
            .confirmRefParentPickerAndCopy
        )
        XCTAssertEqual(
            router.command(
                for: controlShiftReturn,
                context: CaptureKeyRoutingContext(mailCloseVisible: true)
            ),
            .confirmMailCloseAndCopy
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .command)),
            .submitAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .control)),
            .submitAndOpen
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: .control),
                context: CaptureKeyRoutingContext(
                    pickerHasSelection: true, pickerVisible: true)
            ),
            .acceptPickerRowAndSubmitAndOpen
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: .control),
                context: CaptureKeyRoutingContext(taskIDPromptVisible: true)
            ),
            .submitTaskIDPrompt
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: .control),
                context: CaptureKeyRoutingContext(pomodoroNamePromptVisible: true)
            ),
            .submitPomodoroNamePrompt
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .shift)),
            .insertNewline
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .option)),
            .insertNewline
        )
    }

    func testRetiredCommandShiftReturnRouting() {
        let router = CaptureKeyCommandRouter()
        let retired = keyEvent(keyCode: 36, modifiers: [.command, .shift])

        XCTAssertEqual(router.command(for: retired), .consumeKey)
        XCTAssertEqual(
            router.command(
                for: retired,
                context: CaptureKeyRoutingContext(completionVisible: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: retired,
                context: CaptureKeyRoutingContext(pickerVisible: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: retired,
                context: CaptureKeyRoutingContext(pickerHasSelection: false, pickerVisible: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: retired,
                context: CaptureKeyRoutingContext(
                    pickerVisible: true, pickerSourceIsNoteGoto: true)
            ),
            .consumeKey
        )
        for context in [
            CaptureKeyRoutingContext(recordCardActive: true),
            CaptureKeyRoutingContext(taskIDPromptVisible: true),
            CaptureKeyRoutingContext(pomodoroNamePromptVisible: true),
            CaptureKeyRoutingContext(
                typeExpansionArmed: true, typeExpansionLeadApplied: true),
            CaptureKeyRoutingContext(
                typeExpansionArmed: true, typeExpansionReturnGraceActive: true),
            CaptureKeyRoutingContext(moveChoiceVisible: true),
            CaptureKeyRoutingContext(pullInChoiceVisible: true),
            CaptureKeyRoutingContext(inboxRouteChoiceVisible: true),
            CaptureKeyRoutingContext(refParentPickerVisible: true),
            CaptureKeyRoutingContext(mailCloseVisible: true),
        ] {
            XCTAssertEqual(router.command(for: retired, context: context), .consumeKey)
        }
    }

    func testKeyRouterJoinsCalendarEventFromBlankDraft() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 38, modifiers: .command),
                context: CaptureKeyRoutingContext(draftIsBlank: true)
            ),
            .joinCalendarEvent
        )
        // A typed draft leaves Command-J to AppKit.
        XCTAssertNil(router.command(for: keyEvent(keyCode: 38, modifiers: .command)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 38)))
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 38, modifiers: .control)),
            .insertBulletNewline
        )
    }

    func testKeyRouterUnselectedCompletionSubmitsAndTabTakesTheFirstRow() {
        let router = CaptureKeyCommandRouter()
        let unselected = CaptureKeyRoutingContext(
            completionVisible: true,
            completionHasSelection: false
        )

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36), context: unselected), .submit)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .command), context: unselected),
            .submitAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .control), context: unselected),
            .submitAndOpen
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48), context: unselected), .acceptCompletion)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 125), context: unselected), .nextCompletion)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 45, modifiers: .control), context: unselected),
            .nextCompletion
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 126), context: unselected), .previousCompletion)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53), context: unselected), .escape)
    }

    func testKeyRouterUnselectedPickerSubmitsAndTabTakesTheFirstRow() {
        let router = CaptureKeyCommandRouter()
        let unselected = CaptureKeyRoutingContext(
            pickerHasSelection: false,
            pickerVisible: true
        )

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36), context: unselected), .submit)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .command), context: unselected),
            .submitAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .control), context: unselected),
            .submitAndOpen
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48), context: unselected), .acceptPickerRow)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 125), context: unselected), .nextPickerRow)
    }

    func testKeyRouterIsolatesTaskIDPromptCommands() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(
            completionVisible: true,
            stashPickerVisible: false,
            stashEntryCount: 0,
            taskIDPromptVisible: true
        )

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36), context: context), .submitTaskIDPrompt)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .control), context: context),
            .submitTaskIDPrompt
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 76), context: context), .submitTaskIDPrompt)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36, modifiers: .command), context: context), .consumeKey)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53), context: context), .cancelTaskIDPrompt)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 33, modifiers: .control), context: context),
            .cancelTaskIDPrompt
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48), context: context), .consumeKey)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 125), context: context), .consumeKey)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 126), context: context), .consumeKey)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 8, modifiers: .control), context: context), .stashDraftAndClose)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, characters: "a"), context: context))
    }

    func testKeyRouterUsesControlDForSelectedRecentThemeAndSwallowsWhileWriting() {
        let router = CaptureKeyCommandRouter()
        let selectedRecent = CaptureKeyRoutingContext(
            completionVisible: true,
            completionHasSelectedHistoryTheme: true
        )
        let writing = CaptureKeyRoutingContext(
            completionVisible: true,
            completionHasSelectedHistoryTheme: true,
            completionThemeVisibilityWriteInFlight: true
        )

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, modifiers: .control), context: selectedRecent),
            .toggleCompletionThemeVisibility
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, modifiers: .control), context: writing),
            .consumeKey
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 2, modifiers: .control),
                context: CaptureKeyRoutingContext(completionVisible: true)
            )
        )
    }

    func testKeyRouterMatchesCapturePickerTable() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(pickerVisible: true)

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36), context: context), .acceptPickerRow)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 76), context: context), .acceptPickerRow)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .control), context: context),
            .acceptPickerRowAndSubmitAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 76, modifiers: .control), context: context),
            .acceptPickerRowAndSubmitAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .command), context: context),
            .acceptPickerRowAndSubmit
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: .control),
                context: CaptureKeyRoutingContext(pickerVisible: true, pickerSourceIsTaskGoto: true)
            ),
            .acceptPickerRow
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: [.control, .shift]),
                context: CaptureKeyRoutingContext(pickerVisible: true, pickerSourceIsTaskGoto: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: [.control, .shift]), context: context),
            .acceptPickerRowAndSubmitAndCopy
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: [.command, .shift]), context: context),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .shift), context: context),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .option), context: context),
            .consumeKey
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48), context: context), .acceptPickerRow)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 48, modifiers: .shift), context: context),
            .consumeKey
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 125), context: context), .nextPickerRow)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 45, modifiers: .control), context: context),
            .nextPickerRow
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 38, modifiers: .control), context: context),
            .nextPickerRow
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 126), context: context), .previousPickerRow)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 35, modifiers: .control), context: context),
            .previousPickerRow
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 40, modifiers: .control), context: context),
            .previousPickerRow
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 121), context: context), .pagePickerRowsDown)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 116), context: context), .pagePickerRowsUp)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 126, modifiers: .command), context: context),
            .firstPickerRow
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 115), context: context), .firstPickerRow)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 125, modifiers: .command), context: context),
            .lastPickerRow
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 119), context: context), .lastPickerRow)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53), context: context), .escapePicker)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 33, modifiers: .control), context: context),
            .escapePicker
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 51), context: context), .removePickerTrigger)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 1, modifiers: .control), context: context),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 8, modifiers: .control), context: context),
            .stashDraftAndClose
        )
    }

    func testKeyRouterUsesControlReturnToConfirmPullInAndOpenWithoutRepeat() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(pullInChoiceVisible: true)

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .control), context: context),
            .confirmPullInChoiceAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 76, modifiers: .control), context: context),
            .confirmPullInChoiceAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: [.control, .capsLock]), context: context),
            .confirmPullInChoiceAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: [.control, .shift]), context: context),
            .confirmPullInChoiceAndCopy
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: .control),
                context: CaptureKeyRoutingContext(pullInChoiceVisible: true, keyIsRepeat: true)
            ),
            .consumeKey
        )
    }

    func testKeyRouterLeavesPickerFilterEditingToNativeField() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(pickerVisible: true)

        // Printable keys, clipboard/undo shortcuts, line-edge commands, and
        // horizontal arrows all stay with the AppKit filter field.
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, characters: "a"), context: context))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 9, modifiers: .command, characters: "v"), context: context))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, modifiers: .control), context: context))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 14, modifiers: .control), context: context))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 123), context: context))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 124), context: context))
        // A non-empty filter keeps Backspace native so it deletes filter text.
        let typing = CaptureKeyRoutingContext(
            pickerVisible: true,
            pickerFilterIsEmpty: false
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 51), context: typing))
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 51, modifiers: .shift), context: context)
        )
    }

    func testKeyRouterRoutesChipReopen() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(pickerChipVisible: true)

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48), context: context), .openPickerFromChip)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 125), context: context), .openPickerFromChip)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 45, modifiers: .control), context: context),
            .openPickerFromChip
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 126), context: context))
        // Without the chip, the same keys keep their editor behavior.
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 48), context: CaptureKeyRoutingContext()),
            .tabEditorAssist
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 125), context: CaptureKeyRoutingContext())
        )
    }

    func testKeyRouterRoutesBlockIDChipAndPickerKeys() {
        // The router keys on picker/chip visibility, never on the source, so
        // a block-ID chip reopens with the same keys as the `^` chip, and
        // printable keys (including the New ID type-through Space) and Cmd-V
        // still pass through to the filter field natively.
        let router = CaptureKeyCommandRouter()
        let chip = CaptureKeyRoutingContext(pickerChipVisible: true)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48), context: chip), .openPickerFromChip)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 125), context: chip), .openPickerFromChip)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 45, modifiers: .control), context: chip),
            .openPickerFromChip
        )

        let picker = CaptureKeyRoutingContext(pickerVisible: true)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 49, characters: " "), context: picker))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, characters: "a"), context: picker))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 9, modifiers: .command, characters: "v"), context: picker))
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36), context: picker), .acceptPickerRow)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53), context: picker), .escapePicker)
    }

    func testKeyRouterPrefersModalsOverCapturePicker() {
        let router = CaptureKeyCommandRouter()
        let stash = CaptureKeyRoutingContext(
            stashPickerVisible: true,
            stashEntryCount: 2,
            pickerVisible: true
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53), context: stash), .dismissStashPicker)

        let taskID = CaptureKeyRoutingContext(
            taskIDPromptVisible: true,
            pickerVisible: true
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53), context: taskID), .cancelTaskIDPrompt)

        let name = CaptureKeyRoutingContext(
            pomodoroNamePromptVisible: true,
            pickerVisible: true
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53), context: name), .cancelPomodoroNamePrompt)
    }

    func testKeyRouterIsolatesPomodoroNamePromptCommands() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(
            completionVisible: true,
            stashPickerVisible: false,
            stashEntryCount: 0,
            taskIDPromptVisible: false,
            pomodoroNamePromptVisible: true
        )

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36), context: context), .submitPomodoroNamePrompt)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .control), context: context),
            .submitPomodoroNamePrompt
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 76), context: context), .submitPomodoroNamePrompt)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36, modifiers: .command), context: context), .consumeKey)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53), context: context), .cancelPomodoroNamePrompt)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 33, modifiers: .control), context: context),
            .cancelPomodoroNamePrompt
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48), context: context), .consumeKey)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 125), context: context), .consumeKey)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 126), context: context), .consumeKey)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 8, modifiers: .control), context: context), .stashDraftAndClose)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, characters: "a"), context: context))
    }

    func testKeyRouterMatchesStashPickerModalCommands() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(
            completionVisible: true,
            stashPickerVisible: true,
            stashEntryCount: 36
        )

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36), context: context), .restoreSelectedStashEntry)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .control), context: context),
            .consumeKey
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 36, modifiers: .command), context: context))
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53), context: context), .dismissStashPicker)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 33, modifiers: .control), context: context),
            .dismissStashPicker
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 1, modifiers: .control), context: context),
            .toggleStashPicker
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 17, modifiers: .control, characters: "t"), context: context),
            .toggleTemplateShelf
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 125), context: context), .nextStashEntry)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 126), context: context), .previousStashEntry)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 45, modifiers: .control), context: context),
            .nextStashEntry
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 35, modifiers: .control), context: context),
            .previousStashEntry
        )

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 18, characters: "1"), context: context),
            .restoreStashEntry(0)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 29, characters: "0"), context: context),
            .restoreStashEntry(9)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 0, characters: "a"), context: context),
            .restoreStashEntry(10)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 27, characters: "-"), context: context),
            .restoreStashEntry(13)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, characters: "d"), context: context),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, characters: "D"), context: context),
            .clearCanceledDraftStash
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, modifiers: .shift, characters: "D"), context: context),
            .clearCanceledDraftStash
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, modifiers: .capsLock, characters: "D"), context: context),
            .clearCanceledDraftStash
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 14, characters: "e"), context: context),
            .restoreStashEntry(14)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 6, characters: "z"), context: context),
            .restoreStashEntry(35)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 45, characters: "n"), context: context),
            .restoreStashEntry(23)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 35, characters: "p"), context: context),
            .restoreStashEntry(25)
        )
    }

    func testKeyRouterMatchesTemplateShelfModalCommands() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(
            completionVisible: true,
            templateShelfVisible: true,
            templateShelfKeys: CaptureTemplateShelfKeys.keys(named: [], recentCount: 36)
        )

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 36), context: context), .useSelectedTemplate)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .control), context: context),
            .consumeKey
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 53), context: context), .dismissTemplateShelf)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 33, modifiers: .control), context: context),
            .dismissTemplateShelf
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 17, modifiers: .control), context: context),
            .toggleTemplateShelf
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 1, modifiers: .control), context: context),
            .switchTemplateShelfToStash
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 2, modifiers: .control, characters: "\u{4}"),
                context: context
            ),
            .armOrConfirmTemplateDelete
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(
                    keyCode: 2, modifiers: [.control, .capsLock], characters: "\u{4}"
                ),
                context: context
            ),
            .armOrConfirmTemplateDelete
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(
                    keyCode: 2, modifiers: .control, characters: "\u{4}", isARepeat: true
                ),
                context: context
            ),
            .consumeKey
        )
        var repeatContext = context
        repeatContext.keyIsRepeat = true
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 2, modifiers: .control, characters: "\u{4}"),
                context: repeatContext
            ),
            .consumeKey
        )
        for modifiers: NSEvent.ModifierFlags in [
            [], .shift, .option, .command, .control, [.control, .shift],
        ] {
            XCTAssertEqual(
                router.command(
                    for: keyEvent(keyCode: 51, modifiers: modifiers), context: context
                ),
                .consumeKey
            )
        }
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 19, modifiers: .shift, characters: "@"),
                context: context
            ),
            .consumeKey
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 125), context: context), .nextTemplateEntry)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 126), context: context), .previousTemplateEntry)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 45, modifiers: .control), context: context),
            .nextTemplateEntry
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 35, modifiers: .control), context: context),
            .previousTemplateEntry
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 18, characters: "1"), context: context),
            .useTemplate(0)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 17, characters: "t"), context: context),
            .useTemplate(29)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, characters: "d"), context: context),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, modifiers: .shift, characters: "D"), context: context),
            .consumeKey
        )

        let namedDContext = CaptureKeyRoutingContext(
            templateShelfVisible: true,
            templateShelfKeys: CaptureTemplateShelfKeys.keys(named: ["D"], recentCount: 3)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, characters: "d"), context: namedDContext),
            .useTemplate(0)
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 2, modifiers: .control, characters: "\u{4}"),
                context: namedDContext
            ),
            .armOrConfirmTemplateDelete
        )

        let controlD = keyEvent(keyCode: 2, modifiers: .control, characters: "\u{4}")
        XCTAssertNil(router.command(for: controlD, context: CaptureKeyRoutingContext()))
        XCTAssertEqual(
            router.command(
                for: controlD,
                context: CaptureKeyRoutingContext(completionHasSelectedHistoryTheme: true)
            ),
            .toggleCompletionThemeVisibility
        )
        XCTAssertEqual(
            router.command(
                for: controlD,
                context: CaptureKeyRoutingContext(canDeclineQuestion: true)
            ),
            .declineQuestionRecord
        )
    }

    func testKeyRouterControlTNeverReachesStashTAccelerator() {
        let router = CaptureKeyCommandRouter()
        let stash = CaptureKeyRoutingContext(stashPickerVisible: true, stashEntryCount: 36)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 17, modifiers: .control, characters: "t"), context: stash),
            .toggleTemplateShelf
        )
        XCTAssertNotEqual(
            router.command(for: keyEvent(keyCode: 17, modifiers: .control, characters: "t"), context: stash),
            .restoreStashEntry(29)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 17, characters: "t"), context: stash),
            .restoreStashEntry(29)
        )
    }

    func testKeyRouterConsumesControlTInPickersPromptsAndSuccessorChoice() {
        let router = CaptureKeyCommandRouter()
        let controlT = keyEvent(keyCode: 17, modifiers: .control, characters: "t")
        XCTAssertEqual(
            router.command(for: controlT, context: CaptureKeyRoutingContext(pickerVisible: true)),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: controlT, context: CaptureKeyRoutingContext(taskIDPromptVisible: true)),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: controlT, context: CaptureKeyRoutingContext(pomodoroNamePromptVisible: true)),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: controlT, context: CaptureKeyRoutingContext(pullInChoiceVisible: true)),
            .consumeKey
        )
    }

    func testKeyRouterMapsCommandBackslashToOpenTodayPomodoroAndConsumesOnModals() {
        let router = CaptureKeyCommandRouter()
        let commandBackslash = keyEvent(keyCode: 42, modifiers: .command)
        XCTAssertEqual(
            router.command(for: commandBackslash),
            .openTodayPomodoro
        )
        XCTAssertEqual(
            router.command(for: commandBackslash, completionVisible: true),
            .openTodayPomodoro
        )
        XCTAssertEqual(
            router.command(
                for: commandBackslash,
                context: CaptureKeyRoutingContext(pickerChipVisible: true)
            ),
            .openTodayPomodoro
        )
        XCTAssertEqual(
            router.command(
                for: commandBackslash,
                context: CaptureKeyRoutingContext(stashPickerVisible: true, stashEntryCount: 1)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: commandBackslash,
                context: CaptureKeyRoutingContext(
                    templateShelfVisible: true,
                    templateShelfKeys: ["1"]
                )
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: commandBackslash,
                context: CaptureKeyRoutingContext(taskIDPromptVisible: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: commandBackslash,
                context: CaptureKeyRoutingContext(pomodoroNamePromptVisible: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: commandBackslash,
                context: CaptureKeyRoutingContext(pullInChoiceVisible: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: commandBackslash,
                context: CaptureKeyRoutingContext(pickerVisible: true)
            ),
            .consumeKey
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 42)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 42, modifiers: .control)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 42, modifiers: [.command, .shift])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 42, modifiers: [.command, .option])))
    }

    func testKeyRouterConsumesPrintableKeysWhileStashPickerIsModalButLeavesCommandShortcuts() {
        let router = CaptureKeyCommandRouter()
        let shortContext = CaptureKeyRoutingContext(stashPickerVisible: true, stashEntryCount: 2)

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, modifiers: .shift, characters: "D"), context: shortContext),
            .clearCanceledDraftStash
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, modifiers: .control, characters: "d"), context: shortContext),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, modifiers: .option, characters: "d"), context: shortContext),
            .consumeKey
        )
        // Command-D is Duplicate, which does nothing over this card.
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 2, modifiers: .command, characters: "d"), context: shortContext),
            .consumeKey
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 2, modifiers: [.command, .shift], characters: "D"),
                context: shortContext
            )
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 6, characters: "z"), context: shortContext), .consumeKey)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 6, modifiers: .shift, characters: "Z"), context: shortContext),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 6, modifiers: .option, characters: "Ω"), context: shortContext),
            .consumeKey
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 6, modifiers: .command, characters: "z"), context: shortContext)
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 18, modifiers: .command, characters: "1"), context: shortContext)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 18, modifiers: .shift, characters: "!"), context: shortContext),
            .consumeKey
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 49, characters: " "), context: shortContext), .consumeKey)
    }

    func testKeyRouterMatchesControlJAsBulletNewlineOnlyWithControlModifier() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 38, modifiers: .control)), .insertBulletNewline)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 38, modifiers: .control), completionVisible: true),
            .insertBulletNewline
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 38)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 38, modifiers: .shift)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 38, modifiers: [.control, .command])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 38, modifiers: [.control, .option])))
        XCTAssertNotEqual(
            router.command(for: keyEvent(keyCode: 38, modifiers: [.control, .shift])),
            .insertBulletNewline
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 34, modifiers: .control)))
    }

    func testKeyRouterMatchesControlShiftOAsLineAboveOnlyInEditor() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 31, modifiers: [.control, .shift])), .insertLineAbove)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 31, modifiers: [.control, .shift]), completionVisible: true),
            .insertLineAbove
        )

        XCTAssertNil(router.command(for: keyEvent(keyCode: 31, modifiers: .control, characters: "\u{0F}")))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 31)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 31, modifiers: .shift, characters: "O")))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 31, modifiers: .command, characters: "o")))
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 31, modifiers: [.control, .option], characters: "\u{0F}"))
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 31, modifiers: [.control, .command], characters: "\u{0F}"))
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 31, modifiers: [.control, .shift, .option], characters: "\u{0F}"))
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 31, modifiers: [.control, .shift, .command], characters: "\u{0F}"))
        )

        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 31, modifiers: [.control, .shift], characters: "\u{0F}"),
                context: CaptureKeyRoutingContext(taskIDPromptVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 31, modifiers: [.control, .shift], characters: "\u{0F}"),
                context: CaptureKeyRoutingContext(pomodoroNamePromptVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 31, modifiers: [.control, .shift], characters: "\u{0F}"),
                context: CaptureKeyRoutingContext(stashPickerVisible: true, stashEntryCount: 2)
            )
        )
    }

    func testKeyRouterArmsEditorLeaderOnControlG() {
        let router = CaptureKeyCommandRouter()
        let controlG = keyEvent(keyCode: 5, modifiers: .control, characters: "\u{7}")

        XCTAssertEqual(router.command(for: controlG), .armEditorLeader)
        XCTAssertEqual(
            router.command(for: controlG, completionVisible: true),
            .armEditorLeader
        )
        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(editorHasMarkedText: true)
            )
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 5, characters: "g")))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 5, modifiers: [.control, .shift])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 5, modifiers: [.control, .option])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 5, modifiers: [.control, .command])))

        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(pickerVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(stashPickerVisible: true, stashEntryCount: 2)
            )
        )
        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(
                    templateShelfVisible: true, templateShelfKeys: ["1"])
            )
        )
        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(taskIDPromptVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(pomodoroNamePromptVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(relationLabelPromptVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(pullInChoiceVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(inboxRouteChoiceVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(refParentPickerVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(similarRowFocused: true)
            )
        )
    }

    func testKeyRouterEditorLeaderFollowUps() {
        let router = CaptureKeyCommandRouter()
        let pending = CaptureKeyRoutingContext(editorLeaderPending: true)
        let controlG = keyEvent(keyCode: 5, modifiers: .control, characters: "\u{7}")

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 32, characters: "u"), context: pending),
            .toggleLineCase
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 32, modifiers: .shift, characters: "U"),
                context: pending
            ),
            .toggleLineCase
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 53), context: pending),
            .cancelEditorLeader
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 33, modifiers: .control, characters: "\u{1B}"),
                context: pending
            ),
            .cancelEditorLeader
        )
        XCTAssertEqual(router.command(for: controlG, context: pending), .cancelEditorLeader)
        XCTAssertEqual(
            router.command(
                for: controlG,
                context: CaptureKeyRoutingContext(keyIsRepeat: true, editorLeaderPending: true)
            ),
            .armEditorLeader
        )

        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 32, modifiers: .control, characters: "\u{15}"),
                context: pending
            ),
            .rejectEditorLeaderKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 7, characters: "x"), context: pending),
            .rejectEditorLeaderKey
        )
        for keyCode: UInt16 in [36, 76] {
            for (modifiers, expected): (NSEvent.ModifierFlags, CaptureKeyCommand) in [
                ([], .captureItemAtCaret), (.control, .captureItemAtCaret),
                (.command, .rejectEditorLeaderKey), (.option, .rejectEditorLeaderKey),
                (.shift, .rejectEditorLeaderKey),
                ([.control, .shift], .rejectEditorLeaderKey),
            ] {
                XCTAssertEqual(
                    router.command(
                        for: keyEvent(keyCode: keyCode, modifiers: modifiers, characters: "\r"),
                        context: pending),
                    expected)
            }
        }
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, characters: "\r"),
                context: CaptureKeyRoutingContext(keyIsRepeat: true, editorLeaderPending: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 48, modifiers: .control),
                context: CaptureKeyRoutingContext(editorLeaderPending: true)
            ),
            .switchPanel
        )
    }

    func testKeyRouterMapsControlShiftVerticalCaretMovement() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 38, modifiers: [.control, .shift])),
            .moveToNextLineKeepingColumn
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 40, modifiers: [.control, .shift])),
            .moveToPreviousLineKeepingColumn
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 38, modifiers: [.control, .shift]), completionVisible: true),
            .moveToNextLineKeepingColumn
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 40, modifiers: [.control, .shift]), completionVisible: true),
            .moveToPreviousLineKeepingColumn
        )

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 38, modifiers: .control)), .insertBulletNewline)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 40, modifiers: .control)))

        for keyCode: UInt16 in [38, 40] {
            XCTAssertNil(router.command(for: keyEvent(keyCode: keyCode)))
            XCTAssertNil(router.command(for: keyEvent(keyCode: keyCode, modifiers: .shift)))
            XCTAssertNil(router.command(for: keyEvent(keyCode: keyCode, modifiers: .command)))
            XCTAssertNil(router.command(for: keyEvent(keyCode: keyCode, modifiers: .option)))
            XCTAssertNil(router.command(for: keyEvent(keyCode: keyCode, modifiers: [.control, .option])))
            XCTAssertNil(router.command(for: keyEvent(keyCode: keyCode, modifiers: [.control, .command])))
            XCTAssertNil(router.command(for: keyEvent(keyCode: keyCode, modifiers: [.control, .shift, .option])))
            XCTAssertNil(router.command(for: keyEvent(keyCode: keyCode, modifiers: [.control, .shift, .command])))
        }

        let taskIDContext = CaptureKeyRoutingContext(taskIDPromptVisible: true)
        let pomodoroContext = CaptureKeyRoutingContext(pomodoroNamePromptVisible: true)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 38, modifiers: .control), context: taskIDContext))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 38, modifiers: .control), context: pomodoroContext))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 34, modifiers: .control), context: taskIDContext))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 34, modifiers: .control), context: pomodoroContext))
        for keyCode: UInt16 in [38, 40] {
            XCTAssertNil(
                router.command(
                    for: keyEvent(keyCode: keyCode, modifiers: [.control, .shift]),
                    context: taskIDContext
                )
            )
            XCTAssertNil(
                router.command(
                    for: keyEvent(keyCode: keyCode, modifiers: [.control, .shift]),
                    context: pomodoroContext
                )
            )
        }

        let stashContext = CaptureKeyRoutingContext(stashPickerVisible: true, stashEntryCount: 2)
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 34, modifiers: .control, characters: "\u{09}"),
                context: stashContext
            )
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 38, modifiers: .control, characters: "\u{0A}"),
                context: stashContext
            )
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 38, modifiers: [.control, .shift], characters: "\u{0A}"),
                context: stashContext
            )
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 40, modifiers: .control, characters: "\u{0B}"),
                context: stashContext
            )
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 40, modifiers: [.control, .shift], characters: "\u{0B}"),
                context: stashContext
            )
        )
    }

    func testKeyRouterMatchesTabEditorAssistAndPreservesCompletionAcceptance() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48)), .tabEditorAssist)
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 48),
                context: CaptureKeyRoutingContext(typeExpansionArmed: true)
            ),
            .typeExpansionTab
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36),
                context: CaptureKeyRoutingContext(
                    typeExpansionArmed: true, typeExpansionReturnGraceActive: true)
            ),
            .typeExpansionTab
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36),
                context: CaptureKeyRoutingContext(typeExpansionArmed: true)
            ),
            .submit
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: .command),
                context: CaptureKeyRoutingContext(
                    typeExpansionArmed: true, typeExpansionReturnGraceActive: true)
            ),
            .typeExpansionTab
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: .control),
                context: CaptureKeyRoutingContext(
                    typeExpansionArmed: true, typeExpansionReturnGraceActive: true)
            ),
            .typeExpansionTab
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: [.control, .shift]),
                context: CaptureKeyRoutingContext(
                    typeExpansionArmed: true, typeExpansionReturnGraceActive: true)
            ),
            .typeExpansionTab
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: [.control, .shift]),
                context: CaptureKeyRoutingContext(
                    typeExpansionArmed: true, typeExpansionLeadApplied: true)
            ),
            .typeExpansionTab
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: [.command, .shift]),
                context: CaptureKeyRoutingContext(
                    typeExpansionArmed: true, typeExpansionReturnGraceActive: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48), completionVisible: true), .acceptCompletion)
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48, modifiers: .shift)), .decreaseBulletIndentation)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 48, modifiers: .shift), completionVisible: true),
            .decreaseBulletIndentation
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 48, modifiers: .command)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 48, modifiers: .option)))
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48, modifiers: .control)), .switchPanel)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 48, modifiers: [.command, .shift])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 48, modifiers: [.option, .shift])))
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 48, modifiers: [.control, .shift])),
            .switchPanel
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 48, modifiers: [.command, .option])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 48, modifiers: .command), completionVisible: true))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 48, modifiers: .option), completionVisible: true))
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 48, modifiers: .control), completionVisible: true),
            .switchPanel
        )
    }

    func testKeyRouterExpansionGraceOutranksTheRecordCardItsContinuationOpens() {
        // `@1z` expands to `@sase_blog_zettel/` and Bob's continuation opens
        // the record menu: a Return inside the grace is still Tab, never a
        // record-row accept or a record submit.
        let router = CaptureKeyCommandRouter()
        let recordMenu = CaptureKeyRoutingContext(
            completionVisible: true,
            recordCardActive: true,
            recordAssistAvailable: true,
            recordCompletionListVisible: true
        )
        var graced = recordMenu
        graced.typeExpansionArmed = true
        graced.typeExpansionReturnGraceActive = true
        for modifiers in [NSEvent.ModifierFlags(), .command, .control, [.control, .shift]] {
            XCTAssertEqual(
                router.command(
                    for: keyEvent(keyCode: 36, modifiers: modifiers), context: graced),
                .typeExpansionTab,
                "\(modifiers)"
            )
        }
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: .shift), context: graced),
            .insertNewline
        )
        // After the grace the record card owns Return again.
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36), context: recordMenu),
            .acceptCompletion
        )
        var noList = recordMenu
        noList.recordCompletionListVisible = false
        noList.completionVisible = false
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36), context: noList),
            .recordReturn(openAfterCapture: false)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, modifiers: [.control, .shift]), context: noList),
            .consumeKey
        )
    }

    func testKeyRouterSwitchesPanelsFromEditorAndModalSurfaces() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 48, modifiers: .control)),
            .switchPanel
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 48, modifiers: [.control, .shift])),
            .switchPanel
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 48, modifiers: [.control, .capsLock])
            ),
            .switchPanel
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 48, modifiers: .control),
                context: CaptureKeyRoutingContext(completionVisible: true)
            ),
            .switchPanel
        )
        for context in [
            CaptureKeyRoutingContext(templateShelfVisible: true),
            CaptureKeyRoutingContext(stashPickerVisible: true),
            CaptureKeyRoutingContext(taskIDPromptVisible: true),
            CaptureKeyRoutingContext(pomodoroNamePromptVisible: true),
            CaptureKeyRoutingContext(relationLabelPromptVisible: true),
            CaptureKeyRoutingContext(pullInChoiceVisible: true),
            CaptureKeyRoutingContext(pickerVisible: true),
        ] as [CaptureKeyRoutingContext] {
            XCTAssertEqual(
                router.command(
                    for: keyEvent(keyCode: 48, modifiers: .control),
                    context: context
                ),
                .switchPanel,
                "modal surface keeps Ctrl+Tab as a switch"
            )
        }
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 48, modifiers: [.control, .command])
            )
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 48, modifiers: [.control, .option])
            )
        )
    }

    @MainActor
    func testPerformSwitchPanelDefersSwitcherToNextMainQueueTurn() async {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        var fires = 0
        controller.panelSwitcher = { fires += 1 }

        XCTAssertTrue(controller.perform(.switchPanel))
        XCTAssertEqual(fires, 0)

        let deadline = Date().addingTimeInterval(2)
        while fires == 0, Date() < deadline {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(fires, 1)
    }

    func testKeyRouterPanelSwitchConsumesRepeatAndDispatchWithoutSwitching() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 48, modifiers: .control),
                context: CaptureKeyRoutingContext(keyIsRepeat: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 48, modifiers: .control),
                context: CaptureKeyRoutingContext(pickerDispatchInFlight: true)
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 48, modifiers: .control),
                context: CaptureKeyRoutingContext(pickerVisible: true, pickerDispatchInFlight: true)
            ),
            .consumeKey
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 48, modifiers: .control),
                context: CaptureKeyRoutingContext(editorHasMarkedText: true)
            )
        )
        XCTAssertEqual(router.command(for: keyEvent(keyCode: 48)), .tabEditorAssist)
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 48, modifiers: .shift)),
            .decreaseBulletIndentation
        )
    }

    func testKeyRouterMatchesControlUAsLinePrefixDeletionOnlyWithControlModifier() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 32, modifiers: .control)),
            .deleteToBeginningOfLineOrPreviousLine
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 32, modifiers: .control), completionVisible: true),
            .deleteToBeginningOfLineOrPreviousLine
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: .shift)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: .command)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: .option)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: [.control, .shift])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: [.control, .command])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: [.control, .option])))

        let taskIDContext = CaptureKeyRoutingContext(taskIDPromptVisible: true)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: .control), context: taskIDContext))

        let pomodoroContext = CaptureKeyRoutingContext(pomodoroNamePromptVisible: true)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 32, modifiers: .control), context: pomodoroContext))

        let stashContext = CaptureKeyRoutingContext(stashPickerVisible: true, stashEntryCount: 2)
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 32, modifiers: .control, characters: "\u{15}"),
                context: stashContext
            )
        )
    }

    func testKeyRouterMapsControlLineEdgeMovement() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 0, modifiers: .control)),
            .moveToBeginningOfLineOrPreviousLine
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 14, modifiers: .control)),
            .moveToEndOfLineOrNextLine
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 0, modifiers: .control), completionVisible: true),
            .moveToBeginningOfLineOrPreviousLine
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 14, modifiers: .control), completionVisible: true),
            .moveToEndOfLineOrNextLine
        )

        XCTAssertNil(router.command(for: keyEvent(keyCode: 0)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 14)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, modifiers: .command)))
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 14, modifiers: .command)),
            .openGcalNote(nil)
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 14, modifiers: .command),
                completionVisible: true
            ),
            .openGcalNote(nil)
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, modifiers: [.control, .shift])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 14, modifiers: [.control, .shift])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, modifiers: [.control, .option])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 14, modifiers: [.control, .option])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, modifiers: [.control, .command])))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 14, modifiers: [.control, .command])))

        let taskIDContext = CaptureKeyRoutingContext(taskIDPromptVisible: true)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, modifiers: .control), context: taskIDContext))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 14, modifiers: .control), context: taskIDContext))

        let pomodoroContext = CaptureKeyRoutingContext(pomodoroNamePromptVisible: true)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 0, modifiers: .control), context: pomodoroContext))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 14, modifiers: .control), context: pomodoroContext))

        let stashContext = CaptureKeyRoutingContext(stashPickerVisible: true, stashEntryCount: 2)
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 0, modifiers: .control, characters: "\u{01}"),
                context: stashContext
            )
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 14, modifiers: .control, characters: "\u{05}"),
                context: stashContext
            )
        )
    }

    func testKeyRouterMapsControlHLWordMotions() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 37, modifiers: .control, characters: "\u{c}")),
            .moveByWord(.forward, .bigWord)
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 4, modifiers: .control, characters: "\u{8}")),
            .moveByWord(.backward, .bigWord)
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(
                    keyCode: 37,
                    modifiers: [.control, .shift],
                    characters: "\u{c}"
                )
            ),
            .moveByWord(.forward, .word)
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(
                    keyCode: 4,
                    modifiers: [.control, .shift],
                    characters: "\u{8}"
                )
            ),
            .moveByWord(.backward, .word)
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 37, modifiers: .control, characters: "\u{c}"),
                completionVisible: true
            ),
            .moveByWord(.forward, .bigWord)
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(
                    keyCode: 37,
                    modifiers: [.control, .shift, .capsLock],
                    characters: "\u{c}"
                ),
                completionVisible: true
            ),
            .moveByWord(.forward, .word)
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 4, modifiers: .control, characters: "\u{8}"),
                context: CaptureKeyRoutingContext(similarRowFocused: true)
            ),
            .moveByWord(.backward, .bigWord)
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(
                    keyCode: 37,
                    modifiers: [.control, .shift],
                    characters: "\u{c}"
                ),
                context: CaptureKeyRoutingContext(similarRowFocused: true)
            ),
            .moveByWord(.forward, .word)
        )

        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 37, modifiers: .control, characters: "\u{c}"),
                context: CaptureKeyRoutingContext(editorHasMarkedText: true)
            )
        )
        XCTAssertNil(router.command(for: keyEvent(keyCode: 37)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 4)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 37, modifiers: .shift)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 4, modifiers: .shift)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 37, modifiers: .command)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 4, modifiers: .command)))
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 37, modifiers: [.control, .option]))
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 4, modifiers: [.control, .option]))
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 37, modifiers: [.control, .command]))
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 4, modifiers: [.control, .command]))
        )

        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 4, modifiers: .control, characters: "\u{8}"),
                context: CaptureKeyRoutingContext(relationLabelPromptVisible: true)
            ),
            .toggleRelationLabelHiddenSection
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 37, modifiers: .control, characters: "\u{c}"),
                context: CaptureKeyRoutingContext(pomodoroNamePromptVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 4, modifiers: .control, characters: "\u{8}"),
                context: CaptureKeyRoutingContext(pickerVisible: true)
            )
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 37, modifiers: .control, characters: "\u{c}"),
                context: CaptureKeyRoutingContext(pickerVisible: true)
            )
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 37, modifiers: .control, characters: "\u{c}"),
                context: CaptureKeyRoutingContext(editorLeaderPending: true)
            ),
            .rejectEditorLeaderKey
        )
    }

    func testKeyRouterMatchesPlainBackspaceButNotModifiedVariants() {
        let router = CaptureKeyCommandRouter()

        XCTAssertEqual(router.command(for: keyEvent(keyCode: 51)), .deleteBackward)
        XCTAssertNil(router.command(for: keyEvent(keyCode: 51, modifiers: .shift)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 51, modifiers: .option)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 51, modifiers: .command)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 51, modifiers: .control)))
        XCTAssertNil(router.command(for: keyEvent(keyCode: 51, modifiers: [.control, .shift])))
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 51), completionVisible: true),
            .deleteBackward
        )
    }

    @MainActor
    func testEmptyBulletRowDeletionRangeRemovesMiddleRowAndPrecedingNewline() {
        let textView = NSTextView(frame: .zero)
        textView.string = "Parent\n- \nChild"
        // Caret right after the placeholder's trailing space, before its own newline --
        // exactly where the caret sits right after Ctrl-J inserted the row.
        textView.setSelectedRange(NSRange(location: 9, length: 0))

        let range = CapturePanelController.emptyBulletRowDeletionRange(in: textView)

        XCTAssertEqual(range, NSRange(location: 6, length: 3))
    }

    @MainActor
    func testEmptyBulletRowDeletionRangeRemovesOnlyRowContentOnFirstLine() {
        let textView = NSTextView(frame: .zero)
        textView.string = "- \nChild"
        textView.setSelectedRange(NSRange(location: 2, length: 0))

        let range = CapturePanelController.emptyBulletRowDeletionRange(in: textView)

        XCTAssertEqual(range, NSRange(location: 0, length: 2))
    }

    @MainActor
    func testEmptyBulletRowDeletionRangeIgnoresNonCollapsedSelection() {
        let textView = NSTextView(frame: .zero)
        textView.string = "Parent\n- \nChild"
        textView.setSelectedRange(NSRange(location: 7, length: 1))

        XCTAssertNil(CapturePanelController.emptyBulletRowDeletionRange(in: textView))
    }

    @MainActor
    func testEmptyBulletRowDeletionRangeIgnoresNonPlaceholderRows() {
        let textView = NSTextView(frame: .zero)
        textView.string = "Parent\n- attach checklist\nChild"
        textView.setSelectedRange(NSRange(location: 9, length: 0))

        XCTAssertNil(CapturePanelController.emptyBulletRowDeletionRange(in: textView))
    }

    @MainActor
    func testEmptyBulletRowDeletionRangeIgnoresOrdinaryLines() {
        let textView = NSTextView(frame: .zero)
        textView.string = "Parent text\nChild"
        textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertNil(CapturePanelController.emptyBulletRowDeletionRange(in: textView))
    }

    @MainActor
    func testEmptyBulletRowDeletionRangeRemovesIndentedPlaceholderAndPrecedingNewline() {
        let textView = NSTextView(frame: .zero)
        textView.string = "Parent\n    - \nChild"
        // Caret right after the placeholder's trailing space, before its own newline.
        textView.setSelectedRange(NSRange(location: 13, length: 0))

        let range = CapturePanelController.emptyBulletRowDeletionRange(in: textView)

        XCTAssertEqual(range, NSRange(location: 6, length: 7))
    }

    @MainActor
    func testEmptyBulletRowDeletionRangeIgnoresOddSpacePlaceholder() {
        let textView = NSTextView(frame: .zero)
        textView.string = "Parent\n - \nChild"
        textView.setSelectedRange(NSRange(location: 10, length: 0))

        XCTAssertNil(CapturePanelController.emptyBulletRowDeletionRange(in: textView))
    }

    @MainActor
    func testMoveLineEdgeCyclesCaretInEditableTextView() {
        let textView = NSTextView(frame: .zero)
        textView.string = "one\ntwo\nthree"
        textView.setSelectedRange(NSRange(location: 6, length: 0))

        XCTAssertTrue(CapturePanelController.moveLineEdge(.beginning, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 0))
        XCTAssertTrue(CapturePanelController.moveLineEdge(.beginning, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 0))
        XCTAssertTrue(CapturePanelController.moveLineEdge(.beginning, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 8, length: 0))

        textView.setSelectedRange(NSRange(location: 5, length: 0))
        XCTAssertTrue(CapturePanelController.moveLineEdge(.end, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 7, length: 0))
        XCTAssertTrue(CapturePanelController.moveLineEdge(.end, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 13, length: 0))
        XCTAssertTrue(CapturePanelController.moveLineEdge(.end, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 3, length: 0))

        let oneLine = NSTextView(frame: .zero)
        oneLine.string = "one"
        oneLine.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertFalse(CapturePanelController.moveLineEdge(.beginning, firstResponder: oneLine))
        XCTAssertEqual(oneLine.selectedRange(), NSRange(location: 0, length: 0))
        oneLine.setSelectedRange(NSRange(location: 3, length: 0))
        XCTAssertFalse(CapturePanelController.moveLineEdge(.end, firstResponder: oneLine))
        XCTAssertEqual(oneLine.selectedRange(), NSRange(location: 3, length: 0))

        XCTAssertFalse(CapturePanelController.moveLineEdge(.beginning, firstResponder: nil))
    }

    @MainActor
    func testMoveVerticallyKeepsColumnInEditableTextView() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let textView = NSTextView(frame: .zero)
        textView.string = "alpha\nhi\nbravo"
        textView.setSelectedRange(NSRange(location: 4, length: 0))

        XCTAssertTrue(controller.moveVertically(.next, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 8, length: 0))

        // This is the regression test for the whole feature -- without the sticky
        // column it would land at NSRange(11, 0), column 2 of "bravo".
        XCTAssertTrue(controller.moveVertically(.next, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 13, length: 0))

        // Consumed, not declined, at the last line (decision 4).
        XCTAssertTrue(controller.moveVertically(.next, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 13, length: 0))

        XCTAssertTrue(controller.moveVertically(.previous, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 8, length: 0))
        XCTAssertTrue(controller.moveVertically(.previous, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 0))

        // Consumed, not declined, at the first line (decision 4).
        XCTAssertTrue(controller.moveVertically(.previous, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 0))

        // Goal invalidation (decision 2): a manual selection change between presses --
        // simulating a click or keystroke outside `moveVertically` -- must drop the
        // carried column.
        XCTAssertTrue(controller.moveVertically(.next, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 8, length: 0))
        textView.setSelectedRange(NSRange(location: 7, length: 0))
        XCTAssertTrue(controller.moveVertically(.next, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 10, length: 0))

        // Two independent controllers must not share a goal.
        let otherModel = CapturePanelModel()
        let otherController = CapturePanelController(model: otherModel)
        textView.setSelectedRange(NSRange(location: 8, length: 0))
        XCTAssertTrue(otherController.moveVertically(.next, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 11, length: 0))

        XCTAssertFalse(controller.moveVertically(.next, firstResponder: nil))

        let noneditable = NSTextView()
        noneditable.isEditable = false
        XCTAssertFalse(controller.moveVertically(.next, firstResponder: noneditable))
    }

    @MainActor
    func testEscapeClosesOnceAndRetainsNonemptyDraft() {
        let model = CapturePanelModel()
        model.plainDraft = "Call bank @Cash"
        let controller = CapturePanelController(model: model)
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        XCTAssertTrue(controller.perform(.escape))

        XCTAssertEqual(dismissCount, 1)
        XCTAssertEqual(model.plainDraft, "Call bank @Cash")
        XCTAssertEqual(model.statusText, "Draft retained")
    }

    @MainActor
    func testEscapeDismissesCompletionBeforeClosingPanel() {
        let model = CapturePanelModel()
        model.plainDraft = "idea @ma"
        model.completionResponse = sampleCompletionResponse()
        let controller = CapturePanelController(model: model)
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        XCTAssertTrue(controller.perform(.escape))

        XCTAssertEqual(dismissCount, 0)
        XCTAssertNil(model.completionResponse)

        XCTAssertTrue(controller.perform(.escape))

        XCTAssertEqual(dismissCount, 1)
        XCTAssertEqual(model.plainDraft, "idea @ma")
        XCTAssertEqual(model.statusText, "Draft retained")
    }

    @MainActor
    func testDiscardAndCloseClearsDraftCompletionAndDismisses() {
        let model = CapturePanelModel()
        model.plainDraft = "idea @ma"
        model.completionResponse = sampleCompletionResponse()
        let controller = CapturePanelController(model: model)
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        XCTAssertTrue(controller.perform(.discardAndClose))

        XCTAssertEqual(dismissCount, 1)
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testStashDraftAndCloseCommandStoresDraftAndDismisses() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        model.plainDraft = "idea @ma"
        let controller = CapturePanelController(model: model)
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        XCTAssertTrue(controller.perform(.stashDraftAndClose))

        XCTAssertEqual(dismissCount, 1)
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(stash.entries.map(\.text), ["idea @ma"])
    }

    @MainActor
    func testClearCanceledDraftStashCommandConsumesClearsAndKeepsPanelOpen() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        stash.push("older private draft")
        stash.push("newer private draft")
        model.presentStashPicker()
        model.selectedStashIndex = 1
        let controller = CapturePanelController(model: model)
        var dismissCount = 0
        model.panelDismisser = { dismissCount += 1 }

        XCTAssertTrue(controller.perform(.clearCanceledDraftStash))

        XCTAssertTrue(stash.entries.isEmpty)
        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertEqual(model.selectedStashIndex, 0)
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(model.statusText, "Canceled draft stash cleared")
        XCTAssertEqual(dismissCount, 0)
        XCTAssertEqual(model.focusRequest.target, .editor)
    }

    @MainActor
    func testCancelTaskIDPromptCommandRestoresSelectionAndEditorFocus() {
        let model = CapturePanelModel()
        model.plainDraft = "note @Cash+goog"
        model.completionResponse = sampleMissingTaskCompletionResponse()
        model.selectedCompletionIndex = 1
        let controller = CapturePanelController(model: model)

        XCTAssertTrue(controller.perform(.acceptCompletion))
        let promptFocusSequence = model.focusRequest.sequence
        XCTAssertTrue(controller.perform(.cancelTaskIDPrompt))

        XCTAssertNil(model.taskIDPrompt)
        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.selectedCompletionIndex, 1)
        XCTAssertEqual(model.focusRequest.target, .editor)
        XCTAssertGreaterThan(model.focusRequest.sequence, promptFocusSequence)
    }

    @MainActor
    func testCancelPomodoroNamePromptCommandRestoresSelectionAndEditorFocus() {
        let model = CapturePanelModel()
        model.plainDraft = "Fix startup @sase:some-id#"
        model.completionResponse = samplePomodoroNameCompletionResponse()
        model.selectedCompletionIndex = 1
        let controller = CapturePanelController(model: model)

        XCTAssertTrue(controller.perform(.acceptCompletion))
        let promptFocusSequence = model.focusRequest.sequence
        XCTAssertTrue(controller.perform(.cancelPomodoroNamePrompt))

        XCTAssertNil(model.pomodoroNamePrompt)
        XCTAssertTrue(model.completionVisible)
        XCTAssertEqual(model.selectedCompletionIndex, 1)
        XCTAssertEqual(model.focusRequest.target, .editor)
        XCTAssertGreaterThan(model.focusRequest.sequence, promptFocusSequence)
    }

    func testEditorHeightPolicyUsesOneLineMinimumAndInjectedCap() {
        let policy = CaptureEditorHeightPolicy(
            lineHeight: 20,
            verticalPadding: 20,
            maximumHeight: 140,
            displayScale: 2
        )

        let oneLineHeight = policy.resolvedHeight(forMeasuredTextHeight: 0)
        let threeLineHeight = policy.resolvedHeight(forMeasuredTextHeight: 60)
        let cappedHeight = policy.resolvedHeight(forMeasuredTextHeight: 120)
        let overflowingHeight = policy.resolvedHeight(forMeasuredTextHeight: 180)
        let pixelRoundedHeight = policy.resolvedHeight(forMeasuredTextHeight: 21.25)

        XCTAssertEqual(oneLineHeight, 40)
        XCTAssertEqual(policy.resolvedHeight(forMeasuredTextHeight: 12), oneLineHeight)
        XCTAssertGreaterThan(threeLineHeight, oneLineHeight)
        XCTAssertEqual(threeLineHeight, 80)
        XCTAssertEqual(cappedHeight, 140)
        XCTAssertEqual(overflowingHeight, cappedHeight)
        XCTAssertEqual(pixelRoundedHeight, 41.5)
        XCTAssertEqual(policy.minimumHeight, 40)

        let tighterThanMinimum = CaptureEditorHeightPolicy(
            lineHeight: 20,
            verticalPadding: 20,
            maximumHeight: 10,
            displayScale: 2
        )
        XCTAssertEqual(
            tighterThanMinimum.resolvedHeight(forMeasuredTextHeight: 100),
            tighterThanMinimum.minimumHeight
        )
    }

    func testEditorTextWrapWidthSubtractsInsetAndLineFragmentPadding() {
        XCTAssertEqual(CapturePanelLayout.editorTextWrapWidth(editorWidth: 724), 677)
        XCTAssertEqual(CapturePanelLayout.editorTextWrapWidth(editorWidth: 584), 537)
        XCTAssertEqual(CapturePanelLayout.editorTextWrapWidth(editorWidth: 10), 1)
        // Mirrors AppKit's default line-fragment padding.
        XCTAssertEqual(CapturePanelLayout.editorLineFragmentPadding, 5)
        // Mirrors the NSTextView shortfall measured in CI at both panel widths.
        XCTAssertEqual(CapturePanelLayout.editorTextViewGutterWidth, 17)
    }

    func testEditorHeightBudgetGrowsOnTallScreensAndReservesAuxiliary() {
        let footerHeight: CGFloat = 40
        let tallScreen: CGFloat = 1600
        let contentPolicy = CapturePanelContentHeightPolicy()
        let none = CaptureEditorHeightBudget(
            availableScreenHeight: tallScreen,
            footerHeight: footerHeight,
            auxiliary: nil,
            contentPolicy: contentPolicy
        )
        let overflowingAuxiliary = CaptureEditorHeightBudget(
            availableScreenHeight: tallScreen,
            footerHeight: footerHeight,
            auxiliary: .overflow(idealHeight: 200),
            contentPolicy: contentPolicy
        )
        let shortAuxiliary = CaptureEditorHeightBudget(
            availableScreenHeight: tallScreen,
            footerHeight: footerHeight,
            auxiliary: .overflow(idealHeight: 50),
            contentPolicy: contentPolicy
        )

        XCTAssertGreaterThan(none.maximumHeight, 152)
        XCTAssertEqual(
            none.maximumHeight - overflowingAuxiliary.maximumHeight,
            CapturePanelLayout.sectionSpacing + CapturePanelLayout.auxiliaryReservedHeight
        )
        XCTAssertEqual(
            none.maximumHeight - shortAuxiliary.maximumHeight,
            CapturePanelLayout.sectionSpacing + 50
        )

        let stash = CanceledDraftStashPickerHeightPolicy(entryCount: 1).auxiliaryHeight
        let withStash = CaptureEditorHeightBudget(
            availableScreenHeight: tallScreen,
            footerHeight: footerHeight,
            auxiliary: stash,
            contentPolicy: contentPolicy
        )
        XCTAssertGreaterThanOrEqual(
            none.maximumHeight - withStash.maximumHeight,
            CapturePanelLayout.sectionSpacing + stash.minimumVisibleHeight
        )
    }

    func testEditorHeightBudgetNeverDropsBelowOneLineMinimum() {
        let short = CaptureEditorHeightBudget(
            availableScreenHeight: 400,
            footerHeight: 40,
            auxiliary: nil
        )
        let tiny = CaptureEditorHeightBudget(
            availableScreenHeight: 80,
            footerHeight: 40,
            auxiliary: .overflow(idealHeight: 200)
        )

        XCTAssertGreaterThanOrEqual(short.maximumHeight, short.minimumEditorHeight)
        XCTAssertEqual(tiny.maximumHeight, tiny.minimumEditorHeight)
        XCTAssertGreaterThan(tiny.maximumHeight, 0)
    }

    func testEditorHeightBudgetFallsBackToPanelMaximumWhenScreenIsUnknown() {
        let footerHeight: CGFloat = 40
        let unknown = CaptureEditorHeightBudget(
            availableScreenHeight: nil,
            footerHeight: footerHeight,
            auxiliary: nil
        )
        let equivalentScreen = CaptureEditorHeightBudget(
            availableScreenHeight: CapturePanelLayout.panelMaximumContentHeight
                + 2 * CapturePanelLayout.panelScreenMargin,
            footerHeight: footerHeight,
            auxiliary: nil
        )

        XCTAssertEqual(unknown.maximumHeight, equivalentScreen.maximumHeight)
        XCTAssertEqual(
            unknown.maximumHeight,
            CapturePanelLayout.panelMaximumContentHeight
                - CapturePanelContentHeightPolicy().nonEditorChromeHeight(
                    footerHeight: footerHeight,
                    hasAuxiliary: false
                )
        )
    }

    func testLongDraftOnTallScreenResolvesToExactScreenLimit() {
        let availableScreenHeight: CGFloat = 900
        let footerHeight: CGFloat = 40
        let displayScale: CGFloat = 1
        let contentPolicy = CapturePanelContentHeightPolicy(displayScale: displayScale)
        let screenLimit = availableScreenHeight - 2 * CapturePanelLayout.panelScreenMargin

        let compactBudget = CaptureEditorHeightBudget(
            availableScreenHeight: availableScreenHeight,
            footerHeight: footerHeight,
            auxiliary: nil,
            contentPolicy: contentPolicy
        )
        let compactEditor = CaptureEditorHeightPolicy(
            maximumHeight: compactBudget.maximumHeight,
            displayScale: displayScale
        ).resolvedHeight(forMeasuredTextHeight: 10_000)
        let compactMetrics = contentPolicy.metrics(
            editorHeight: compactEditor,
            auxiliaryHeight: nil,
            footerHeight: footerHeight
        )
        let sizer = CapturePanelWindowSizer(
            maximumContentHeight: nil,
            displayScale: displayScale
        )

        XCTAssertEqual(compactEditor, compactBudget.maximumHeight)
        XCTAssertEqual(compactMetrics.idealContentHeight, screenLimit)
        XCTAssertEqual(
            sizer.contentHeight(for: compactMetrics, availableScreenHeight: availableScreenHeight),
            screenLimit
        )

        let auxiliary = CapturePanelAuxiliaryHeight.overflow(
            idealHeight: CapturePanelLayout.auxiliaryReservedHeight
        )
        let auxiliaryBudget = CaptureEditorHeightBudget(
            availableScreenHeight: availableScreenHeight,
            footerHeight: footerHeight,
            auxiliary: auxiliary,
            contentPolicy: contentPolicy
        )
        let auxiliaryEditor = CaptureEditorHeightPolicy(
            maximumHeight: auxiliaryBudget.maximumHeight,
            displayScale: displayScale
        ).resolvedHeight(forMeasuredTextHeight: 10_000)
        let auxiliaryMetrics = contentPolicy.metrics(
            editorHeight: auxiliaryEditor,
            auxiliary: auxiliary,
            footerHeight: footerHeight
        )

        XCTAssertEqual(auxiliaryEditor, auxiliaryBudget.maximumHeight)
        XCTAssertEqual(auxiliaryMetrics.idealContentHeight, screenLimit)
        XCTAssertEqual(
            sizer.contentHeight(for: auxiliaryMetrics, availableScreenHeight: availableScreenHeight),
            screenLimit
        )
    }

    @MainActor
    func testCompletionAcceptanceUsesServerByteReplacementRange() {
        let model = CapturePanelModel()
        model.plainDraft = "idea @ma"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "route",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "mac_inbox",
                    route: "mac_inbox",
                    label: "mac_inbox.md",
                    kind: "inbox"
                )
            ]
        )

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, "idea @mac_inbox")
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testCompletionAcceptanceUsesServerCursorAfter() {
        let model = CapturePanelModel()
        model.plainDraft = "open [[AI"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 9,
            replacement: CaptureRange(start: 7, end: 9),
            context: "wikilink_note",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "Artificial Intelligence|AI]]",
                    cursorAfter: "open [[Artificial Intelligence|AI]]".utf8.count
                )
            ]
        )

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, "open [[Artificial Intelligence|AI]]")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), "open [[Artificial Intelligence|AI]]".utf8.count)
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testCompletionAcceptanceRejectsStaleCursorAfterWithoutChangingDraft() {
        let model = CapturePanelModel()
        model.plainDraft = "open [[AI"
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 9,
            replacement: CaptureRange(start: 7, end: 9),
            context: "wikilink_note",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "Artificial Intelligence|AI]]",
                    cursorAfter: 1_000
                )
            ]
        )

        model.acceptSelectedCompletion()

        XCTAssertEqual(model.plainDraft, "open [[AI")
        XCTAssertEqual(model.statusText, "Completion cursor is stale")
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testInsertNewlineUsesEditableTextViewResponder() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "ab"
        textView.setSelectedRange(NSRange(location: 1, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertNewlineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "a\nb")
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testInsertNewlineDeclinesUnrelatedResponder() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        XCTAssertFalse(
            CapturePanelController.insertNewlineInEditableTextView(
                firstResponder: NSButton(title: "Preview", target: nil, action: nil),
                model: model
            )
        )
        XCTAssertNotNil(model.completionResponse)
    }

    @MainActor
    func testInsertBulletNewlineReplacesSelectionAndLeavesCaretAfterTheSpace() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Prepare the launch review"
        textView.setSelectedRange(NSRange(location: 25, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "Prepare the launch review\n- ")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 28, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testInsertBulletNewlineSplitsTheDraftInTheMiddleAndConsumesTheSelection() {
        let model = CapturePanelModel()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\n- confirm owner"
        // Select "confirm" so the new row replaces it rather than appending after it.
        textView.setSelectedRange(NSRange(location: 9, length: 7))

        XCTAssertTrue(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "Parent\n- \n-  owner")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 12, length: 0))
    }

    func testBulletNewlineResolverCopiesSupportedAuthoredIndentation() throws {
        let topLevel = try applyBulletEdit(
            text: "Parent\n- child",
            selectedRange: NSRange(location: "Parent\n- child".utf16.count, length: 0)
        )
        XCTAssertEqual(topLevel.text, "Parent\n- child\n- ")
        XCTAssertEqual(topLevel.selection, NSRange(location: "Parent\n- child\n- ".utf16.count, length: 0))

        let nested = try applyBulletEdit(
            text: "Parent\n  - child",
            selectedRange: NSRange(location: "Parent\n  - child".utf16.count, length: 0)
        )
        XCTAssertEqual(nested.text, "Parent\n  - child\n  - ")
        XCTAssertEqual(nested.selection, NSRange(location: "Parent\n  - child\n  - ".utf16.count, length: 0))

        let deeper = try applyBulletEdit(
            text: "Parent\n    - child",
            selectedRange: NSRange(location: "Parent\n    - child".utf16.count, length: 0)
        )
        XCTAssertEqual(deeper.text, "Parent\n    - child\n    - ")
        XCTAssertEqual(
            deeper.selection,
            NSRange(location: "Parent\n    - child\n    - ".utf16.count, length: 0)
        )

        let parentRow = try applyBulletEdit(
            text: "Parent",
            selectedRange: NSRange(location: "Parent".utf16.count, length: 0)
        )
        XCTAssertEqual(parentRow.text, "Parent\n- ")
    }

    func testBulletNewlineResolverRemovesPopulatedDashPrefixAtOrBeforeBodyStart() throws {
        for indent in ["", "  ", "\t", "\t  ", "    "] {
            let text = "Parent\n\(indent)- child"
            let expectedText = "Parent\n\nchild"
            let expectedSelection = NSRange(location: "Parent\n\n".utf16.count, length: 0)
            let lineStart = "Parent\n".utf16.count
            let hyphenOffset = indent.utf16.count

            for caretOffset in 0...(hyphenOffset + 2) {
                let resolved = try applyBulletEdit(
                    text: text,
                    selectedRange: NSRange(location: lineStart + caretOffset, length: 0)
                )

                XCTAssertEqual(
                    resolved.text,
                    expectedText,
                    "indent=\(indent.debugDescription), offset=\(caretOffset)"
                )
                XCTAssertEqual(
                    resolved.selection,
                    expectedSelection,
                    "indent=\(indent.debugDescription), offset=\(caretOffset)"
                )
            }
        }
    }

    func testBulletNewlineResolverRemovesPopulatedDashPrefixFromEveryCaretThroughExtraBodyWhitespace() throws {
        let cases: [(text: String, expectedText: String, lastRemovalOffset: Int, firstInsertionOffset: Int)] = [
            ("Parent\n-   child", "Parent\n\n  child", 4, 5),
            ("Parent\n- \tchild", "Parent\n\n\tchild", 3, 4),
        ]
        let lineStart = "Parent\n".utf16.count
        let expectedSelection = NSRange(location: "Parent\n\n".utf16.count, length: 0)

        for testCase in cases {
            for caretOffset in 0...testCase.lastRemovalOffset {
                let resolved = try applyBulletEdit(
                    text: testCase.text,
                    selectedRange: NSRange(location: lineStart + caretOffset, length: 0)
                )

                XCTAssertEqual(
                    resolved.text,
                    testCase.expectedText,
                    "text=\(testCase.text.debugDescription), offset=\(caretOffset)"
                )
                XCTAssertEqual(
                    resolved.selection,
                    expectedSelection,
                    "text=\(testCase.text.debugDescription), offset=\(caretOffset)"
                )
            }

            let inserted = try applyBulletEdit(
                text: testCase.text,
                selectedRange: NSRange(location: lineStart + testCase.firstInsertionOffset, length: 0)
            )
            XCTAssertTrue(
                inserted.text.hasPrefix("Parent\n"),
                "text=\(testCase.text.debugDescription)"
            )
            XCTAssertTrue(
                inserted.text.contains("\n- "),
                "offset past the body start keeps normal insertion: \(inserted.text.debugDescription)"
            )
            XCTAssertNotEqual(inserted.text, testCase.expectedText)
        }
    }

    func testBulletNewlineResolverRemovesPopulatedDashPrefixForReportedDraftWithCaretAfterPrefix() throws {
        let resolved = try applyBulletEdit(
            text: "+2\n- foo bar baz",
            selectedRange: NSRange(location: "+2\n- ".utf16.count, length: 0)
        )

        XCTAssertEqual(resolved.text, "+2\n\nfoo bar baz")
        XCTAssertEqual(resolved.selection, NSRange(location: "+2\n\n".utf16.count, length: 0))
    }

    func testBulletNewlineResolverRemovesPopulatedDashPrefixAcrossDocumentShapes() throws {
        let cases: [(text: String, selectedLocation: Int, expectedText: String, expectedSelection: Int)] = [
            (
                "- child",
                0,
                "\nchild",
                "\n".utf16.count
            ),
            (
                "Parent\n  - child\nNext",
                "Parent\n  ".utf16.count,
                "Parent\n\nchild\nNext",
                "Parent\n\n".utf16.count
            ),
            (
                "Parent\n\n  - child",
                "Parent\n\n ".utf16.count,
                "Parent\n\n\nchild",
                "Parent\n\n\n".utf16.count
            ),
            (
                "Parent\n-   child",
                "Parent\n".utf16.count,
                "Parent\n\n  child",
                "Parent\n\n".utf16.count
            ),
            (
                "Prelude 😄\n\t- café",
                "Prelude 😄\n".utf16.count,
                "Prelude 😄\n\ncafé",
                "Prelude 😄\n\n".utf16.count
            ),
            (
                "- child",
                "- ".utf16.count,
                "\nchild",
                "\n".utf16.count
            ),
            (
                "Parent\n  - child\nNext",
                "Parent\n  - ".utf16.count,
                "Parent\n\nchild\nNext",
                "Parent\n\n".utf16.count
            ),
            (
                "Parent\n-   child",
                "Parent\n- ".utf16.count,
                "Parent\n\n  child",
                "Parent\n\n".utf16.count
            ),
            (
                "Parent\n- \tchild",
                "Parent\n- ".utf16.count,
                "Parent\n\n\tchild",
                "Parent\n\n".utf16.count
            ),
            (
                "Prelude 😄\n\t- café",
                "Prelude 😄\n\t- ".utf16.count,
                "Prelude 😄\n\ncafé",
                "Prelude 😄\n\n".utf16.count
            ),
        ]

        for testCase in cases {
            let resolved = try applyBulletEdit(
                text: testCase.text,
                selectedRange: NSRange(location: testCase.selectedLocation, length: 0)
            )

            XCTAssertEqual(resolved.text, testCase.expectedText)
            XCTAssertEqual(resolved.selection, NSRange(location: testCase.expectedSelection, length: 0))
        }
    }

    func testBulletNewlineResolverRemovesPopulatedDashPrefixWithExistingLineTerminators() throws {
        let crlfText = "Parent\r\n  - child\r\nNext"
        let crlfResolved = try applyBulletEdit(
            text: crlfText,
            selectedRange: NSRange(location: "Parent\r\n  ".utf16.count, length: 0)
        )
        XCTAssertEqual(crlfResolved.text, "Parent\r\n\r\nchild\r\nNext")
        XCTAssertEqual(crlfResolved.selection, NSRange(location: "Parent\r\n\r\n".utf16.count, length: 0))

        let crText = "Parent\r\t- child"
        let crResolved = try applyBulletEdit(
            text: crText,
            selectedRange: NSRange(location: "Parent\r".utf16.count, length: 0)
        )
        XCTAssertEqual(crResolved.text, "Parent\r\rchild")
        XCTAssertEqual(crResolved.selection, NSRange(location: "Parent\r\r".utf16.count, length: 0))

        let crlfAfterPrefix = try applyBulletEdit(
            text: crlfText,
            selectedRange: NSRange(location: "Parent\r\n  - ".utf16.count, length: 0)
        )
        XCTAssertEqual(crlfAfterPrefix.text, "Parent\r\n\r\nchild\r\nNext")
        XCTAssertEqual(crlfAfterPrefix.selection, NSRange(location: "Parent\r\n\r\n".utf16.count, length: 0))

        let crAfterPrefix = try applyBulletEdit(
            text: "Parent\r- child",
            selectedRange: NSRange(location: "Parent\r- ".utf16.count, length: 0)
        )
        XCTAssertEqual(crAfterPrefix.text, "Parent\r\rchild")
        XCTAssertEqual(crAfterPrefix.selection, NSRange(location: "Parent\r\r".utf16.count, length: 0))
    }

    func testBulletNewlineResolverKeepsInsertionInsidePopulatedDashBody() throws {
        let afterFirstBodyCharacter = try applyBulletEdit(
            text: "Parent\n- child",
            selectedRange: NSRange(location: "Parent\n- c".utf16.count, length: 0)
        )
        XCTAssertEqual(afterFirstBodyCharacter.text, "Parent\n- c\n- hild")
        XCTAssertEqual(
            afterFirstBodyCharacter.selection,
            NSRange(location: "Parent\n- c\n- ".utf16.count, length: 0)
        )

        let nestedAfterFirstBodyCharacter = try applyBulletEdit(
            text: "Parent\n  - child",
            selectedRange: NSRange(location: "Parent\n  - c".utf16.count, length: 0)
        )
        XCTAssertEqual(nestedAfterFirstBodyCharacter.text, "Parent\n  - c\n  - hild")
        XCTAssertEqual(
            nestedAfterFirstBodyCharacter.selection,
            NSRange(location: "Parent\n  - c\n  - ".utf16.count, length: 0)
        )

        let middleOfBody = try applyBulletEdit(
            text: "Parent\n- child",
            selectedRange: NSRange(location: "Parent\n- ch".utf16.count, length: 0)
        )
        XCTAssertEqual(middleOfBody.text, "Parent\n- ch\n- ild")
        XCTAssertEqual(middleOfBody.selection, NSRange(location: "Parent\n- ch\n- ".utf16.count, length: 0))

        let endOfBody = try applyBulletEdit(
            text: "Parent\n- child",
            selectedRange: NSRange(location: "Parent\n- child".utf16.count, length: 0)
        )
        XCTAssertEqual(endOfBody.text, "Parent\n- child\n- ")
        XCTAssertEqual(endOfBody.selection, NSRange(location: "Parent\n- child\n- ".utf16.count, length: 0))
    }

    func testBulletNewlineResolverLeavesNonDashPrefixesOnNormalInsertionPath() throws {
        let star = try applyBulletEdit(
            text: "Parent\n* child",
            selectedRange: NSRange(location: "Parent\n".utf16.count, length: 0)
        )
        XCTAssertEqual(star.text, "Parent\n\n- * child")
        XCTAssertEqual(star.selection, NSRange(location: "Parent\n\n- ".utf16.count, length: 0))

        let plus = try applyBulletEdit(
            text: "Parent\n+ child",
            selectedRange: NSRange(location: "Parent\n".utf16.count, length: 0)
        )
        XCTAssertEqual(plus.text, "Parent\n\n- + child")
        XCTAssertEqual(plus.selection, NSRange(location: "Parent\n\n- ".utf16.count, length: 0))

        let noSpaceAfterDash = try applyBulletEdit(
            text: "Parent\n-child",
            selectedRange: NSRange(location: "Parent\n".utf16.count, length: 0)
        )
        XCTAssertEqual(noSpaceAfterDash.text, "Parent\n\n- -child")
        XCTAssertEqual(noSpaceAfterDash.selection, NSRange(location: "Parent\n\n- ".utf16.count, length: 0))

        let inlineHyphen = try applyBulletEdit(
            text: "Parent\nword - child",
            selectedRange: NSRange(location: "Parent\nword ".utf16.count, length: 0)
        )
        XCTAssertEqual(inlineHyphen.text, "Parent\nword \n- - child")
        XCTAssertEqual(inlineHyphen.selection, NSRange(location: "Parent\nword \n- ".utf16.count, length: 0))

        let starAfterPrefix = try applyBulletEdit(
            text: "Parent\n* child",
            selectedRange: NSRange(location: "Parent\n* ".utf16.count, length: 0)
        )
        XCTAssertEqual(starAfterPrefix.text, "Parent\n* \n- child")
        XCTAssertEqual(starAfterPrefix.selection, NSRange(location: "Parent\n* \n- ".utf16.count, length: 0))

        let plusAfterPrefix = try applyBulletEdit(
            text: "Parent\n+ child",
            selectedRange: NSRange(location: "Parent\n+ ".utf16.count, length: 0)
        )
        XCTAssertEqual(plusAfterPrefix.text, "Parent\n+ \n- child")
        XCTAssertEqual(plusAfterPrefix.selection, NSRange(location: "Parent\n+ \n- ".utf16.count, length: 0))

        let noSpaceAfterHyphen = try applyBulletEdit(
            text: "Parent\n-child",
            selectedRange: NSRange(location: "Parent\n-".utf16.count, length: 0)
        )
        XCTAssertEqual(noSpaceAfterHyphen.text, "Parent\n-\n- child")
        XCTAssertEqual(noSpaceAfterHyphen.selection, NSRange(location: "Parent\n-\n- ".utf16.count, length: 0))

        let inlineHyphenAfterPrefix = try applyBulletEdit(
            text: "Parent\nword - child",
            selectedRange: NSRange(location: "Parent\nword - ".utf16.count, length: 0)
        )
        XCTAssertEqual(inlineHyphenAfterPrefix.text, "Parent\nword - \n- child")
        XCTAssertEqual(
            inlineHyphenAfterPrefix.selection,
            NSRange(location: "Parent\nword - \n- ".utf16.count, length: 0)
        )
    }

    func testBulletNewlineResolverTurnsPlaceholderIntoOneSeparatorAtEOF() throws {
        let resolved = try applyBulletEdit(
            text: "Parent\n- ",
            selectedRange: NSRange(location: "Parent\n- ".utf16.count, length: 0)
        )

        XCTAssertEqual(resolved.text, "Parent\n\n")
        XCTAssertEqual(resolved.selection, NSRange(location: "Parent\n\n".utf16.count, length: 0))
    }

    func testBulletNewlineResolverTurnsWhitespaceWrappedPlaceholderIntoSeparatorBeforeNextLine() throws {
        for marker in ["-", "*", "+"] {
            let text = "Parent\n  \(marker)   \nChild"
            let selectedRange = NSRange(location: "Parent\n  \(marker)".utf16.count, length: 0)

            let resolved = try applyBulletEdit(text: text, selectedRange: selectedRange)

            XCTAssertEqual(resolved.text, "Parent\n\nChild")
            XCTAssertEqual(resolved.selection, NSRange(location: "Parent\n\n".utf16.count, length: 0))
        }
    }

    func testBulletNewlineResolverTurnsPlaceholderIntoSeparatorFromEveryCaretOffset() throws {
        for text in ["Parent\n- ", "Parent\n  -   "] {
            let lineStart = "Parent\n".utf16.count
            let lineLength = (text as NSString).length - lineStart

            for caretOffset in 0...lineLength {
                let resolved = try applyBulletEdit(
                    text: text,
                    selectedRange: NSRange(location: lineStart + caretOffset, length: 0)
                )

                XCTAssertEqual(
                    resolved.text,
                    "Parent\n\n",
                    "text=\(text.debugDescription), offset=\(caretOffset)"
                )
                XCTAssertEqual(
                    resolved.selection,
                    NSRange(location: "Parent\n\n".utf16.count, length: 0),
                    "text=\(text.debugDescription), offset=\(caretOffset)"
                )
            }
        }
    }

    func testBulletNewlineResolverReusesCRLFTerminatorForPlaceholder() throws {
        let text = "Parent\r\n+ \r\nChild"

        let resolved = try applyBulletEdit(
            text: text,
            selectedRange: NSRange(location: "Parent\r\n+".utf16.count, length: 0)
        )

        XCTAssertEqual(resolved.text, "Parent\r\n\r\nChild")
        XCTAssertEqual(resolved.selection, NSRange(location: "Parent\r\n\r\n".utf16.count, length: 0))
    }

    func testBulletNewlineResolverReusesCROnlyTerminator() throws {
        let text = "Parent\r+ \rChild"

        let resolved = try applyBulletEdit(
            text: text,
            selectedRange: NSRange(location: "Parent\r+".utf16.count, length: 0)
        )

        XCTAssertEqual(resolved.text, "Parent\r\rChild")
        XCTAssertEqual(resolved.selection, NSRange(location: "Parent\r\r".utf16.count, length: 0))
    }

    func testBulletNewlineResolverKeepsSelectionReplacementBehaviorOnPlaceholderSelection() throws {
        let text = "Parent\n- \nChild"

        let resolved = try applyBulletEdit(
            text: text,
            selectedRange: NSRange(location: "Parent\n".utf16.count, length: "- \n".utf16.count)
        )

        XCTAssertEqual(resolved.text, "Parent\n\n- Child")
        XCTAssertEqual(resolved.selection, NSRange(location: "Parent\n\n- ".utf16.count, length: 0))
    }

    func testBulletNewlineResolverKeepsSelectionReplacementBehaviorOnPopulatedDashPrefixSelections() throws {
        let prefixSelection = try applyBulletEdit(
            text: "Parent\n  - child",
            selectedRange: NSRange(location: "Parent\n ".utf16.count, length: " -".utf16.count)
        )
        XCTAssertEqual(prefixSelection.text, "Parent\n \n  -  child")
        XCTAssertEqual(prefixSelection.selection, NSRange(location: "Parent\n \n  - ".utf16.count, length: 0))

        let multilineSelection = try applyBulletEdit(
            text: "Parent\n  - child\nNext",
            selectedRange: NSRange(location: "Parent\n ".utf16.count, length: " - child\n".utf16.count)
        )
        XCTAssertEqual(multilineSelection.text, "Parent\n \n  - Next")
        XCTAssertEqual(multilineSelection.selection, NSRange(location: "Parent\n \n  - ".utf16.count, length: 0))
    }

    func testBulletNewlineResolverInsertsPlainNewlineOnBlankLineBetweenCaptures() throws {
        let resolved = try applyBulletEdit(
            text: "First\n- child\n\n\nSecond @bob:tasks",
            selectedRange: NSRange(location: "First\n- child\n".utf16.count, length: 0)
        )

        XCTAssertEqual(resolved.text, "First\n- child\n\n\n\nSecond @bob:tasks")
        XCTAssertEqual(
            resolved.selection,
            NSRange(location: "First\n- child\n\n".utf16.count, length: 0)
        )
    }

    func testBulletNewlineResolverInsertsPlainNewlineInEmptyDraftAndOnEmptyLastLine() throws {
        let emptyDraft = try applyBulletEdit(
            text: "",
            selectedRange: NSRange(location: 0, length: 0)
        )
        XCTAssertEqual(emptyDraft.text, "\n")
        XCTAssertEqual(emptyDraft.selection, NSRange(location: 1, length: 0))

        let text = "Parent\n- child\n"
        let emptyLastLine = try applyBulletEdit(
            text: text,
            selectedRange: NSRange(location: text.utf16.count, length: 0)
        )
        XCTAssertEqual(emptyLastLine.text, "Parent\n- child\n\n")
        XCTAssertEqual(
            emptyLastLine.selection,
            NSRange(location: "Parent\n- child\n\n".utf16.count, length: 0)
        )
    }

    func testBulletNewlineResolverInsertsPlainNewlineAtEveryCaretOnWhitespaceOnlyLine() throws {
        for blank in ["    ", " \t "] {
            let lineStart = "Parent\n".utf16.count
            let blankLength = blank.utf16.count

            for caretOffset in 0...blankLength {
                let before = String(blank.prefix(caretOffset))
                let after = String(blank.dropFirst(caretOffset))
                let context = "blank=\(blank.debugDescription), offset=\(caretOffset)"

                let resolved = try applyBulletEdit(
                    text: "Parent\n\(blank)\nChild",
                    selectedRange: NSRange(location: lineStart + caretOffset, length: 0)
                )

                XCTAssertEqual(resolved.text, "Parent\n\(before)\n\(after)\nChild", context)
                XCTAssertEqual(
                    resolved.selection,
                    NSRange(location: lineStart + caretOffset + 1, length: 0),
                    context
                )
            }
        }
    }

    func testBulletNewlineResolverKeepsLineTerminatorOnBlankLine() throws {
        for terminator in ["\r\n", "\r"] {
            let head = "Parent\(terminator)- child\(terminator)"

            let resolved = try applyBulletEdit(
                text: "\(head)\(terminator)Next",
                selectedRange: NSRange(location: head.utf16.count, length: 0)
            )

            XCTAssertEqual(
                resolved.text,
                "\(head)\(terminator)\(terminator)Next",
                "terminator=\(terminator.debugDescription)"
            )
            XCTAssertEqual(
                resolved.selection,
                NSRange(location: "\(head)\(terminator)".utf16.count, length: 0),
                "terminator=\(terminator.debugDescription)"
            )
        }
    }

    func testBulletNewlineResolverTwiceFromPlaceholderLeavesOnlyBlankLines() throws {
        let separator = try applyBulletEdit(
            text: "Parent\n- ",
            selectedRange: NSRange(location: "Parent\n- ".utf16.count, length: 0)
        )
        let second = try applyBulletEdit(
            text: separator.text,
            selectedRange: separator.selection
        )

        XCTAssertEqual(second.text, "Parent\n\n\n")
        XCTAssertEqual(second.selection, NSRange(location: "Parent\n\n\n".utf16.count, length: 0))
    }

    func testBulletNewlineResolverKeepsBulletForSelectionStartingOnBlankLine() throws {
        let resolved = try applyBulletEdit(
            text: "Parent\n\nChild",
            selectedRange: NSRange(location: "Parent\n".utf16.count, length: "\nChild".utf16.count)
        )

        XCTAssertEqual(resolved.text, "Parent\n\n- ")
        XCTAssertEqual(resolved.selection, NSRange(location: "Parent\n\n- ".utf16.count, length: 0))
    }

    func testTemplatePlainNewlineInsertsOnlyNewline() throws {
        func applyPlain(
            text: String,
            selectedRange: NSRange
        ) throws -> (text: String, selection: NSRange) {
            guard let edit = CaptureBulletNewlineEditResolver.resolvePlainNewline(
                in: text,
                selectedRange: selectedRange
            ) else {
                throw BulletEditTestError.unresolved
            }
            let result = NSMutableString(string: text)
            result.replaceCharacters(in: edit.replacementRange, with: edit.replacementText)
            return (String(result), edit.selectedRange)
        }

        let header = try applyPlain(
            text: "Task {0} %t",
            selectedRange: NSRange(location: "Task {0} %t".utf16.count, length: 0)
        )
        XCTAssertEqual(header.text, "Task {0} %t\n")
        XCTAssertEqual(header.selection, NSRange(location: "Task {0} %t\n".utf16.count, length: 0))

        let templateLine = try applyPlain(
            text: "Task {0} %t\nApply to {0}",
            selectedRange: NSRange(location: "Task {0} %t\nApply to {0}".utf16.count, length: 0)
        )
        XCTAssertEqual(templateLine.text, "Task {0} %t\nApply to {0}\n")

        let childBullet = try applyPlain(
            text: "Task {0} %t\nTask {1}\n- child",
            selectedRange: NSRange(location: "Task {0} %t\nTask {1}\n- child".utf16.count, length: 0)
        )
        XCTAssertEqual(childBullet.text, "Task {0} %t\nTask {1}\n- child\n")

        let placeholderRow = try applyPlain(
            text: "Task {0} %t\n\n- ",
            selectedRange: NSRange(location: "Task {0} %t\n\n- ".utf16.count, length: 0)
        )
        XCTAssertEqual(placeholderRow.text, "Task {0} %t\n\n- \n")

        let selection = try applyPlain(
            text: "Task {0} %t",
            selectedRange: NSRange(location: 5, length: 1)
        )
        XCTAssertEqual(selection.text, "Task \n0} %t")
        XCTAssertEqual(selection.selection, NSRange(location: 6, length: 0))
    }

    @MainActor
    func testInsertBulletNewlineUsesPlainNewlineInTemplateMode() {
        let model = CapturePanelModel()
        model.parsedTemplate = CaptureParseTemplate()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Task {0} %t"
        textView.setSelectedRange(NSRange(location: "Task {0} %t".utf16.count, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "Task {0} %t\n")
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testInsertBulletNewlineRemovesPopulatedDashPrefixAndDismissesCompletion() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\n  - child"
        textView.setSelectedRange(NSRange(location: "Parent\n ".utf16.count, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "Parent\n\nchild")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: "Parent\n\n".utf16.count, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testInsertBulletNewlineRemovesReportedDashPrefixWithCaretAfterPrefixAndDismissesCompletion() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "+2\n- foo bar baz"
        textView.setSelectedRange(NSRange(location: "+2\n- ".utf16.count, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "+2\n\nfoo bar baz")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: "+2\n\n".utf16.count, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testInsertBulletNewlineOnBlankLineInsertsPlainNewlineAndDismissesCompletion() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "First\n- child\n\n\nSecond"
        textView.setSelectedRange(NSRange(location: "First\n- child\n".utf16.count, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "First\n- child\n\n\n\nSecond")
        XCTAssertEqual(
            textView.selectedRange(),
            NSRange(location: "First\n- child\n\n".utf16.count, length: 0)
        )
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testInsertBulletNewlineDeclinesNoneditableAndUnrelatedResponders() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let noneditable = NSTextView()
        noneditable.isEditable = false
        noneditable.string = "Prepare the launch review"

        XCTAssertFalse(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: noneditable,
                model: model
            )
        )
        XCTAssertFalse(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: NSButton(title: "Preview", target: nil, action: nil),
                model: model
            )
        )
        XCTAssertFalse(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: nil,
                model: model
            )
        )
        XCTAssertEqual(noneditable.string, "Prepare the launch review")
        XCTAssertNotNil(model.completionResponse)
    }

    func testLineAboveResolverInsertsBeforePhysicalLine() throws {
        let middle = try applyLineAboveEdit(
            text: "one\ntwo\nthree",
            selectedRange: NSRange(location: 5, length: 0)
        )
        XCTAssertEqual(middle.edit.replacementRange, NSRange(location: 4, length: 0))
        XCTAssertEqual(middle.edit.replacementText, "\n")
        XCTAssertEqual(middle.text, "one\n\ntwo\nthree")
        XCTAssertEqual(middle.selection, NSRange(location: 4, length: 0))

        let first = try applyLineAboveEdit(
            text: "one\ntwo",
            selectedRange: NSRange(location: 2, length: 0)
        )
        XCTAssertEqual(first.edit.replacementRange, NSRange(location: 0, length: 0))
        XCTAssertEqual(first.text, "\none\ntwo")
        XCTAssertEqual(first.selection, NSRange(location: 0, length: 0))

        let lastLineEnd = try applyLineAboveEdit(
            text: "one\ntwo",
            selectedRange: NSRange(location: 7, length: 0)
        )
        XCTAssertEqual(lastLineEnd.edit.replacementRange, NSRange(location: 4, length: 0))
        XCTAssertEqual(lastLineEnd.text, "one\n\ntwo")
        XCTAssertEqual(lastLineEnd.selection, NSRange(location: 4, length: 0))
    }

    func testLineAboveResolverTreatsEmptyPhysicalLinesAsTargets() throws {
        let emptyDraft = try applyLineAboveEdit(
            text: "",
            selectedRange: NSRange(location: 0, length: 0)
        )
        XCTAssertEqual(emptyDraft.edit.replacementRange, NSRange(location: 0, length: 0))
        XCTAssertEqual(emptyDraft.edit.replacementText, "\n")
        XCTAssertEqual(emptyDraft.text, "\n")
        XCTAssertEqual(emptyDraft.selection, NSRange(location: 0, length: 0))

        let trailingEmptyLine = try applyLineAboveEdit(
            text: "a\n",
            selectedRange: NSRange(location: 2, length: 0)
        )
        XCTAssertEqual(trailingEmptyLine.edit.replacementRange, NSRange(location: 2, length: 0))
        XCTAssertEqual(trailingEmptyLine.text, "a\n\n")
        XCTAssertEqual(trailingEmptyLine.selection, NSRange(location: 2, length: 0))

        let blankMiddleLine = try applyLineAboveEdit(
            text: "a\n\nb",
            selectedRange: NSRange(location: 2, length: 0)
        )
        XCTAssertEqual(blankMiddleLine.edit.replacementRange, NSRange(location: 2, length: 0))
        XCTAssertEqual(blankMiddleLine.text, "a\n\n\nb")
        XCTAssertEqual(blankMiddleLine.selection, NSRange(location: 2, length: 0))
    }

    func testLineAboveResolverPreservesLineTerminatorsAndUTF16Offsets() throws {
        let crlf = try applyLineAboveEdit(
            text: "one\r\ntwo",
            selectedRange: NSRange(location: 7, length: 0)
        )
        XCTAssertEqual(crlf.edit.replacementRange, NSRange(location: 5, length: 0))
        XCTAssertEqual(crlf.edit.replacementText, "\r\n")
        XCTAssertEqual(crlf.text, "one\r\n\r\ntwo")
        XCTAssertEqual(crlf.selection, NSRange(location: 5, length: 0))

        let crOnly = try applyLineAboveEdit(
            text: "one\rtwo",
            selectedRange: NSRange(location: 6, length: 0)
        )
        XCTAssertEqual(crOnly.edit.replacementRange, NSRange(location: 4, length: 0))
        XCTAssertEqual(crOnly.edit.replacementText, "\r")
        XCTAssertEqual(crOnly.text, "one\r\rtwo")
        XCTAssertEqual(crOnly.selection, NSRange(location: 4, length: 0))

        let afterEmoji = try applyLineAboveEdit(
            text: "😀\nsecond",
            selectedRange: NSRange(location: 5, length: 0)
        )
        XCTAssertEqual(afterEmoji.edit.replacementRange, NSRange(location: 3, length: 0))
        XCTAssertEqual(afterEmoji.text, "😀\n\nsecond")
        XCTAssertEqual(afterEmoji.selection, NSRange(location: 3, length: 0))
    }

    func testLineAboveResolverDeclinesInvalidAndNonCollapsedSelections() {
        XCTAssertNil(
            CaptureLineAboveEditResolver.resolve(
                in: "one\ntwo",
                selectedRange: NSRange(location: 1, length: 2)
            )
        )
        XCTAssertNil(
            CaptureLineAboveEditResolver.resolve(
                in: "one\ntwo",
                selectedRange: NSRange(location: -1, length: 0)
            )
        )
        XCTAssertNil(
            CaptureLineAboveEditResolver.resolve(
                in: "one\ntwo",
                selectedRange: NSRange(location: 8, length: 0)
            )
        )
    }

    @MainActor
    func testInsertLineAboveInEditableTextViewInsertsBlankLineAndDismissesCompletion() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "one\ntwo\nthree"
        textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertLineAboveInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "one\n\ntwo\nthree")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testInsertLineAboveInEditableTextViewCanRepeatAtSameCaret() {
        let model = CapturePanelModel()
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "one\ntwo"
        textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertLineAboveInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "one\n\ntwo")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertLineAboveInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "one\n\n\ntwo")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 0))
    }

    @MainActor
    func testInsertLineAboveInEditableTextViewWorksAtFirstLineAndEmptyDraft() {
        let model = CapturePanelModel()
        let firstLine = NSTextView()
        firstLine.isEditable = true
        firstLine.string = "one\ntwo"
        firstLine.setSelectedRange(NSRange(location: 2, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertLineAboveInEditableTextView(
                firstResponder: firstLine,
                model: model
            )
        )
        XCTAssertEqual(firstLine.string, "\none\ntwo")
        XCTAssertEqual(firstLine.selectedRange(), NSRange(location: 0, length: 0))

        let empty = NSTextView()
        empty.isEditable = true
        empty.string = ""
        empty.setSelectedRange(NSRange(location: 0, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertLineAboveInEditableTextView(
                firstResponder: empty,
                model: model
            )
        )
        XCTAssertEqual(empty.string, "\n")
        XCTAssertEqual(empty.selectedRange(), NSRange(location: 0, length: 0))
    }

    @MainActor
    func testInsertLineAboveInEditableTextViewDeclinesWithoutSideEffects() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let noneditable = NSTextView()
        noneditable.isEditable = false
        noneditable.string = "one\ntwo"
        noneditable.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertFalse(
            CapturePanelController.insertLineAboveInEditableTextView(
                firstResponder: noneditable,
                model: model
            )
        )
        XCTAssertFalse(
            CapturePanelController.insertLineAboveInEditableTextView(
                firstResponder: NSButton(title: "Preview", target: nil, action: nil),
                model: model
            )
        )
        XCTAssertFalse(
            CapturePanelController.insertLineAboveInEditableTextView(
                firstResponder: nil,
                model: model
            )
        )
        XCTAssertEqual(noneditable.string, "one\ntwo")
        XCTAssertEqual(noneditable.selectedRange(), NSRange(location: 5, length: 0))
        XCTAssertNotNil(model.completionResponse)

        let selected = NSTextView()
        selected.isEditable = true
        selected.string = "one\ntwo"
        selected.setSelectedRange(NSRange(location: 1, length: 3))

        XCTAssertFalse(
            CapturePanelController.insertLineAboveInEditableTextView(
                firstResponder: selected,
                model: model
            )
        )
        XCTAssertEqual(selected.string, "one\ntwo")
        XCTAssertEqual(selected.selectedRange(), NSRange(location: 1, length: 3))
        XCTAssertNotNil(model.completionResponse)
    }

    @MainActor
    func testPerformInsertLineAboveClearsVerticalMovementGoal() {
        let model = CapturePanelModel()
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "abcd\n\nnext"
        panel.contentView = textView
        XCTAssertTrue(panel.makeFirstResponder(textView))
        textView.setSelectedRange(NSRange(location: 3, length: 0))

        XCTAssertTrue(controller.moveVertically(.next, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 5, length: 0))

        XCTAssertTrue(controller.perform(.insertLineAbove))
        XCTAssertEqual(textView.string, "abcd\n\n\nnext")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 5, length: 0))

        XCTAssertTrue(controller.moveVertically(.previous, firstResponder: textView))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 0))
    }

    func testLineEdgeCyclingLocationStepsAcrossPhysicalLines() {
        let text = "one\ntwo\nthree" as NSString
        let cases: [(caret: Int, edge: CaptureLineEdge, expected: Int?)] = [
            (6, .beginning, 4),
            (4, .beginning, 0),
            (8, .beginning, 4),
            (0, .beginning, 8),
            (5, .end, 7),
            (7, .end, 13),
            (3, .end, 7),
            (13, .end, 3),
        ]

        for testCase in cases {
            XCTAssertEqual(
                CapturePanelController.lineEdgeCyclingLocation(
                    testCase.edge,
                    in: text,
                    selectedRange: NSRange(location: testCase.caret, length: 0)
                ),
                testCase.expected,
                "caret \(testCase.caret) edge \(testCase.edge)"
            )
        }
    }

    func testLineEdgeCyclingLocationHandlesEdgeCaseDrafts() {
        let empty = "" as NSString
        XCTAssertNil(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: empty,
                selectedRange: NSRange(location: 0, length: 0)
            )
        )
        XCTAssertNil(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: empty,
                selectedRange: NSRange(location: 0, length: 0)
            )
        )

        let trailingNewline = "a\n" as NSString
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: trailingNewline,
                selectedRange: NSRange(location: 1, length: 0)
            ),
            2
        )
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: trailingNewline,
                selectedRange: NSRange(location: 2, length: 0)
            ),
            1
        )
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: trailingNewline,
                selectedRange: NSRange(location: 2, length: 0)
            ),
            0
        )
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: trailingNewline,
                selectedRange: NSRange(location: 0, length: 0)
            ),
            2
        )

        let blankMiddle = "a\n\nb" as NSString
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: blankMiddle,
                selectedRange: NSRange(location: 2, length: 0)
            ),
            0
        )
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: blankMiddle,
                selectedRange: NSRange(location: 2, length: 0)
            ),
            4
        )
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: blankMiddle,
                selectedRange: NSRange(location: 1, length: 0)
            ),
            2
        )

        let crlf = "a\r\nb" as NSString
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: crlf,
                selectedRange: NSRange(location: 1, length: 0)
            ),
            4
        )
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: crlf,
                selectedRange: NSRange(location: 3, length: 0)
            ),
            0
        )
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: crlf,
                selectedRange: NSRange(location: 0, length: 0)
            ),
            3
        )
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: crlf,
                selectedRange: NSRange(location: 4, length: 0)
            ),
            1
        )

        let blankFirst = "\nb" as NSString
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: blankFirst,
                selectedRange: NSRange(location: 2, length: 0)
            ),
            0
        )

        let oneLine = "abc" as NSString
        XCTAssertNil(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: oneLine,
                selectedRange: NSRange(location: 0, length: 0)
            )
        )
        XCTAssertNil(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: oneLine,
                selectedRange: NSRange(location: 3, length: 0)
            )
        )

        let indentedBullet = "- a\n  - b" as NSString
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: indentedBullet,
                selectedRange: NSRange(location: 6, length: 0)
            ),
            4
        )
        XCTAssertEqual(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: indentedBullet,
                selectedRange: NSRange(location: 4, length: 0)
            ),
            0
        )

        let nonCollapsed = NSRange(location: 4, length: 3)
        XCTAssertNil(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: indentedBullet,
                selectedRange: nonCollapsed
            )
        )
        XCTAssertNil(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: indentedBullet,
                selectedRange: nonCollapsed
            )
        )

        let outOfBounds = NSRange(location: 99, length: 0)
        XCTAssertNil(
            CapturePanelController.lineEdgeCyclingLocation(
                .beginning,
                in: indentedBullet,
                selectedRange: outOfBounds
            )
        )
        XCTAssertNil(
            CapturePanelController.lineEdgeCyclingLocation(
                .end,
                in: indentedBullet,
                selectedRange: outOfBounds
            )
        )
    }

    func testVerticalMovementTargetKeepsColumnAcrossPhysicalLines() {
        let ragged = "alpha\nhi\nbravo" as NSString
        let raggedCases: [(
            selection: NSRange, direction: CaptureVerticalDirection, goalColumn: Int?,
            expected: CaptureVerticalMove?
        )] = [
            (NSRange(location: 4, length: 0), .next, nil, CaptureVerticalMove(location: 8, goalColumn: 4)),
            (NSRange(location: 8, length: 0), .next, 4, CaptureVerticalMove(location: 13, goalColumn: 4)),
            (NSRange(location: 13, length: 0), .next, 4, nil),
            (NSRange(location: 13, length: 0), .previous, 4, CaptureVerticalMove(location: 8, goalColumn: 4)),
            (NSRange(location: 8, length: 0), .previous, 4, CaptureVerticalMove(location: 4, goalColumn: 4)),
            (NSRange(location: 4, length: 0), .previous, 4, nil),
            (NSRange(location: 8, length: 0), .next, nil, CaptureVerticalMove(location: 11, goalColumn: 2)),
        ]

        for testCase in raggedCases {
            XCTAssertEqual(
                CapturePanelController.verticalMovementTarget(
                    testCase.direction,
                    in: ragged,
                    selectedRange: testCase.selection,
                    goalColumn: testCase.goalColumn
                ),
                testCase.expected,
                "selection \(testCase.selection) direction \(testCase.direction) goalColumn \(String(describing: testCase.goalColumn))"
            )
        }

        let evenLines = "one\ntwo\nthree" as NSString
        let evenLineCases: [(
            selection: NSRange, direction: CaptureVerticalDirection, goalColumn: Int?,
            expected: CaptureVerticalMove?
        )] = [
            (NSRange(location: 1, length: 0), .next, nil, CaptureVerticalMove(location: 5, goalColumn: 1)),
            (NSRange(location: 9, length: 0), .previous, nil, CaptureVerticalMove(location: 5, goalColumn: 1)),
            (NSRange(location: 4, length: 3), .next, nil, CaptureVerticalMove(location: 11, goalColumn: 3)),
            (NSRange(location: 4, length: 3), .previous, nil, CaptureVerticalMove(location: 0, goalColumn: 0)),
            (NSRange(location: 99, length: 0), .next, nil, nil),
            (NSRange(location: 99, length: 0), .previous, nil, nil),
        ]

        for testCase in evenLineCases {
            XCTAssertEqual(
                CapturePanelController.verticalMovementTarget(
                    testCase.direction,
                    in: evenLines,
                    selectedRange: testCase.selection,
                    goalColumn: testCase.goalColumn
                ),
                testCase.expected,
                "selection \(testCase.selection) direction \(testCase.direction) goalColumn \(String(describing: testCase.goalColumn))"
            )
        }
    }

    func testVerticalMovementTargetHandlesEdgeCaseDrafts() {
        let cases: [(
            draft: String, selection: NSRange, direction: CaptureVerticalDirection, goalColumn: Int?,
            expected: CaptureVerticalMove?
        )] = [
            ("", NSRange(location: 0, length: 0), .next, nil, nil),
            ("", NSRange(location: 0, length: 0), .previous, nil, nil),
            ("a\n", NSRange(location: 1, length: 0), .next, nil, CaptureVerticalMove(location: 2, goalColumn: 1)),
            ("a\n", NSRange(location: 2, length: 0), .next, 1, nil),
            ("a\n", NSRange(location: 2, length: 0), .previous, 1, CaptureVerticalMove(location: 1, goalColumn: 1)),
            ("a\n\nb", NSRange(location: 1, length: 0), .next, nil, CaptureVerticalMove(location: 2, goalColumn: 1)),
            ("a\n\nb", NSRange(location: 2, length: 0), .next, 1, CaptureVerticalMove(location: 4, goalColumn: 1)),
            (
                "a\n\nb", NSRange(location: 4, length: 0), .previous, 1,
                CaptureVerticalMove(location: 2, goalColumn: 1)
            ),
            ("a\r\nb", NSRange(location: 1, length: 0), .next, nil, CaptureVerticalMove(location: 4, goalColumn: 1)),
            (
                "a\r\nb", NSRange(location: 4, length: 0), .previous, nil,
                CaptureVerticalMove(location: 1, goalColumn: 1)
            ),
            (
                "ab\n\u{1F600}x", NSRange(location: 1, length: 0), .next, nil,
                CaptureVerticalMove(location: 3, goalColumn: 1)
            ),
            (
                "ab\n\u{1F600}x", NSRange(location: 2, length: 0), .next, nil,
                CaptureVerticalMove(location: 5, goalColumn: 2)
            ),
            (
                "- alpha\n  - b", NSRange(location: 6, length: 0), .next, nil,
                CaptureVerticalMove(location: 13, goalColumn: 6)
            ),
            (
                "- alpha\n  - b", NSRange(location: 13, length: 0), .previous, nil,
                CaptureVerticalMove(location: 5, goalColumn: 5)
            ),
        ]

        for testCase in cases {
            XCTAssertEqual(
                CapturePanelController.verticalMovementTarget(
                    testCase.direction,
                    in: testCase.draft as NSString,
                    selectedRange: testCase.selection,
                    goalColumn: testCase.goalColumn
                ),
                testCase.expected,
                "draft \(testCase.draft.debugDescription) selection \(testCase.selection) "
                    + "direction \(testCase.direction) goalColumn \(String(describing: testCase.goalColumn))"
            )
        }
    }

    func testPreviousLineDeletionRangeTargetsTheLineAboveAColumnZeroCaret() {
        let text = "one\ntwo\nthree" as NSString
        let cases: [(range: NSRange, expected: NSRange?)] = [
            (NSRange(location: 6, length: 0), nil),
            (NSRange(location: 4, length: 0), NSRange(location: 0, length: 4)),
            (NSRange(location: 8, length: 0), NSRange(location: 4, length: 4)),
            (NSRange(location: 0, length: 0), nil),
            (NSRange(location: 13, length: 0), nil),
            (NSRange(location: 4, length: 3), nil),
            (NSRange(location: 0, length: 5), nil),
            (NSRange(location: 99, length: 0), nil),
        ]

        for testCase in cases {
            XCTAssertEqual(
                CapturePanelController.previousLineDeletionRange(
                    in: text,
                    selectedRange: testCase.range
                ),
                testCase.expected,
                "range \(testCase.range)"
            )
        }
    }

    func testPreviousLineDeletionRangeHandlesEdgeCaseDrafts() {
        let empty = "" as NSString
        XCTAssertNil(
            CapturePanelController.previousLineDeletionRange(
                in: empty,
                selectedRange: NSRange(location: 0, length: 0)
            )
        )

        let trailingNewline = "one\n" as NSString
        XCTAssertEqual(
            CapturePanelController.previousLineDeletionRange(
                in: trailingNewline,
                selectedRange: NSRange(location: 4, length: 0)
            ),
            NSRange(location: 0, length: 4)
        )

        let blankMiddle = "a\n\nb" as NSString
        XCTAssertEqual(
            CapturePanelController.previousLineDeletionRange(
                in: blankMiddle,
                selectedRange: NSRange(location: 2, length: 0)
            ),
            NSRange(location: 0, length: 2)
        )
        XCTAssertEqual(
            CapturePanelController.previousLineDeletionRange(
                in: blankMiddle,
                selectedRange: NSRange(location: 3, length: 0)
            ),
            NSRange(location: 2, length: 1)
        )

        let crlf = "a\r\nb" as NSString
        XCTAssertEqual(
            CapturePanelController.previousLineDeletionRange(
                in: crlf,
                selectedRange: NSRange(location: 3, length: 0)
            ),
            NSRange(location: 0, length: 3)
        )
        XCTAssertNil(
            CapturePanelController.previousLineDeletionRange(
                in: crlf,
                selectedRange: NSRange(location: 1, length: 0)
            )
        )

        let indentedBullet = "- a\n  - b" as NSString
        XCTAssertEqual(
            CapturePanelController.previousLineDeletionRange(
                in: indentedBullet,
                selectedRange: NSRange(location: 4, length: 0)
            ),
            NSRange(location: 0, length: 4)
        )
        XCTAssertNil(
            CapturePanelController.previousLineDeletionRange(
                in: indentedBullet,
                selectedRange: NSRange(location: 6, length: 0)
            )
        )

        let astral = "🧪\nb" as NSString
        XCTAssertEqual(
            CapturePanelController.previousLineDeletionRange(
                in: astral,
                selectedRange: NSRange(location: 3, length: 0)
            ),
            NSRange(location: 0, length: 3)
        )
        XCTAssertNil(
            CapturePanelController.previousLineDeletionRange(
                in: astral,
                selectedRange: NSRange(location: 2, length: 0)
            )
        )

        let consecutiveBlanks = "\n\n" as NSString
        XCTAssertEqual(
            CapturePanelController.previousLineDeletionRange(
                in: consecutiveBlanks,
                selectedRange: NSRange(location: 2, length: 0)
            ),
            NSRange(location: 1, length: 1)
        )

        let blankFirst = "\nb" as NSString
        XCTAssertEqual(
            CapturePanelController.previousLineDeletionRange(
                in: blankFirst,
                selectedRange: NSRange(location: 1, length: 0)
            ),
            NSRange(location: 0, length: 1)
        )
    }

    func testBulletIndentationEditIncreasesColumnZeroMarkersToTwoSpaces() {
        for marker in ["-", "*", "+"] {
            let text = "Parent\n\(marker) confirm owner" as NSString

            let edit = CapturePanelController.bulletIndentationEdit(
                direction: .increase,
                in: text,
                selectedRange: NSRange(location: 7, length: 0)
            )

            XCTAssertEqual(
                edit,
                CaptureBulletIndentationEdit(
                    replacementRange: NSRange(location: 7, length: 0),
                    replacementText: "  ",
                    resultingSelection: NSRange(location: 9, length: 0)
                ),
                "marker \(marker)"
            )
        }
    }

    func testBulletIndentationEditDecreasesTwoSpaceMarkersToColumnZero() {
        for marker in ["-", "*", "+"] {
            let text = "Parent\n  \(marker) confirm owner" as NSString

            let edit = CapturePanelController.bulletIndentationEdit(
                direction: .decrease,
                in: text,
                selectedRange: NSRange(location: 9, length: 0)
            )

            XCTAssertEqual(
                edit,
                CaptureBulletIndentationEdit(
                    replacementRange: NSRange(location: 7, length: 2),
                    replacementText: "",
                    resultingSelection: NSRange(location: 7, length: 0)
                ),
                "marker \(marker)"
            )
        }
    }

    func testBulletIndentationEditHandlesEmptyPlaceholderRowsInBothDirections() {
        let bareTopLevel = "Parent\n-" as NSString
        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .increase,
                in: bareTopLevel,
                selectedRange: NSRange(location: 8, length: 0)
            ),
            CaptureBulletIndentationEdit(
                replacementRange: NSRange(location: 7, length: 0),
                replacementText: "  ",
                resultingSelection: NSRange(location: 10, length: 0)
            )
        )

        let spacedTopLevel = "Parent\n- " as NSString
        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .increase,
                in: spacedTopLevel,
                selectedRange: NSRange(location: 9, length: 0)
            )?.replacementRange,
            NSRange(location: 7, length: 0)
        )

        let bareNested = "Parent\n  -" as NSString
        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .decrease,
                in: bareNested,
                selectedRange: NSRange(location: 10, length: 0)
            ),
            CaptureBulletIndentationEdit(
                replacementRange: NSRange(location: 7, length: 2),
                replacementText: "",
                resultingSelection: NSRange(location: 8, length: 0)
            )
        )
    }

    func testBulletIndentationEditTransformsCaretThroughThePrefixOnIncrease() {
        // Indices: Parent(0-5) \n(6) -(7) space(8) c(9) a(10) f(11) é(12) space(13) r-e-v-i-e-w(14-19).
        let text = "Parent\n- caf\u{00e9} review" as NSString

        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .increase,
                in: text,
                selectedRange: NSRange(location: 7, length: 0)
            )?.resultingSelection,
            NSRange(location: 9, length: 0),
            "caret before the marker"
        )
        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .increase,
                in: text,
                selectedRange: NSRange(location: 8, length: 0)
            )?.resultingSelection,
            NSRange(location: 10, length: 0),
            "caret after the marker"
        )
        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .increase,
                in: text,
                selectedRange: NSRange(location: 13, length: 0)
            )?.resultingSelection,
            NSRange(location: 15, length: 0),
            "caret after Unicode body text"
        )
    }

    func testBulletIndentationEditTransformsCaretThroughThePrefixOnDecrease() {
        // Indices: Parent(0-5) \n(6) space(7) space(8) -(9) space(10) c-a-f-é(11-14) space(15) r...(16).
        let text = "Parent\n  - caf\u{00e9} review" as NSString

        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .decrease,
                in: text,
                selectedRange: NSRange(location: 7, length: 0)
            )?.resultingSelection,
            NSRange(location: 7, length: 0),
            "caret at the line start, before the prefix"
        )
        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .decrease,
                in: text,
                selectedRange: NSRange(location: 8, length: 0)
            )?.resultingSelection,
            NSRange(location: 7, length: 0),
            "caret inside the removed prefix clamps to the new line start"
        )
        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .decrease,
                in: text,
                selectedRange: NSRange(location: 9, length: 0)
            )?.resultingSelection,
            NSRange(location: 7, length: 0),
            "caret on the marker"
        )
        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .decrease,
                in: text,
                selectedRange: NSRange(location: 10, length: 0)
            )?.resultingSelection,
            NSRange(location: 8, length: 0),
            "caret after the marker"
        )
        XCTAssertEqual(
            CapturePanelController.bulletIndentationEdit(
                direction: .decrease,
                in: text,
                selectedRange: NSRange(location: 15, length: 0)
            )?.resultingSelection,
            NSRange(location: 13, length: 0),
            "caret after Unicode body text"
        )
    }

    func testBulletIndentationEditPreservesSameLineSelectionOnIncrease() {
        let text = "Parent\n- confirm owner" as NSString

        let edit = CapturePanelController.bulletIndentationEdit(
            direction: .increase,
            in: text,
            selectedRange: NSRange(location: 9, length: 7)
        )

        XCTAssertEqual(edit?.resultingSelection, NSRange(location: 11, length: 7))
    }

    func testBulletIndentationEditClampsOutdentSelectionThatIntersectsTheRemovedPrefix() {
        let text = "Parent\n  - confirm owner" as NSString
        // Covers the second prefix space through the marker and its trailing space.
        let selection = NSRange(location: 8, length: 3)

        let edit = CapturePanelController.bulletIndentationEdit(
            direction: .decrease,
            in: text,
            selectedRange: selection
        )

        XCTAssertEqual(edit?.resultingSelection, NSRange(location: 7, length: 2))
    }

    func testBulletIndentationEditChangesOnlyTheSelectedRowInACRLFDraft() {
        let text = "Parent\r\n- first\r\n- second" as NSString
        // Row 3 ("- second") starts at index 17; the caret sits inside "second".
        let selection = NSRange(location: 22, length: 0)

        let edit = CapturePanelController.bulletIndentationEdit(
            direction: .increase,
            in: text,
            selectedRange: selection
        )

        XCTAssertEqual(edit?.replacementRange, NSRange(location: 17, length: 0))
        XCTAssertEqual(edit?.replacementText, "  ")
        XCTAssertEqual(edit?.resultingSelection, NSRange(location: 24, length: 0))
    }

    func testBulletIndentationEditDeclinesPhysicalLineOneEvenWhenItLooksLikeABullet() {
        let text = "- looks like a bullet" as NSString
        let selection = NSRange(location: 2, length: 0)

        XCTAssertNil(
            CapturePanelController.bulletIndentationEdit(direction: .increase, in: text, selectedRange: selection)
        )
        XCTAssertNil(
            CapturePanelController.bulletIndentationEdit(direction: .decrease, in: text, selectedRange: selection)
        )
    }

    func testBulletIndentationEditDeclinesProseBlankAndMalformedRows() {
        let cases: [(name: String, draft: String, location: Int)] = [
            ("prose", "Parent\nJust prose", 8),
            ("blank row", "Parent\n", 7),
            ("marker glued to body", "Parent\n-body", 9),
            ("one leading space", "Parent\n - one space", 9),
            ("leading tab", "Parent\n\t- tab indented", 9),
            ("three leading spaces", "Parent\n   - three spaces", 11),
        ]

        for testCase in cases {
            let text = testCase.draft as NSString
            let selection = NSRange(location: testCase.location, length: 0)

            XCTAssertNil(
                CapturePanelController.bulletIndentationEdit(direction: .increase, in: text, selectedRange: selection),
                "increase should decline for \(testCase.name)"
            )
            XCTAssertNil(
                CapturePanelController.bulletIndentationEdit(direction: .decrease, in: text, selectedRange: selection),
                "decrease should decline for \(testCase.name)"
            )
        }
    }

    func testBulletIndentationEditDeclinesWhenAlreadyAtTheTargetDepth() {
        let alreadyNested = "Parent\n  - nested already" as NSString
        XCTAssertNil(
            CapturePanelController.bulletIndentationEdit(
                direction: .increase,
                in: alreadyNested,
                selectedRange: NSRange(location: 10, length: 0)
            )
        )

        let alreadyTopLevel = "Parent\n- top level already" as NSString
        XCTAssertNil(
            CapturePanelController.bulletIndentationEdit(
                direction: .decrease,
                in: alreadyTopLevel,
                selectedRange: NSRange(location: 8, length: 0)
            )
        )
    }

    func testBulletIndentationEditIncreasesTwoSpaceMarkersWhenPreviousRowAllows() {
        // Indices: Parent(0-5) \n(6) two spaces + "- first"(7-15) \n(16) two spaces(17-18).
        let text = "Parent\n  - first\n  - second" as NSString
        let selection = NSRange(location: 20, length: 0)

        let edit = CapturePanelController.bulletIndentationEdit(
            direction: .increase,
            in: text,
            selectedRange: selection
        )

        XCTAssertEqual(
            edit,
            CaptureBulletIndentationEdit(
                replacementRange: NSRange(location: 17, length: 0),
                replacementText: "  ",
                resultingSelection: NSRange(location: 22, length: 0)
            )
        )
    }

    func testBulletIndentationEditDecreasesFourSpaceMarkersByTwoSpaces() {
        let text = "Parent\n    - four spaces" as NSString
        let selection = NSRange(location: 11, length: 0)

        let edit = CapturePanelController.bulletIndentationEdit(
            direction: .decrease,
            in: text,
            selectedRange: selection
        )

        XCTAssertEqual(
            edit,
            CaptureBulletIndentationEdit(
                replacementRange: NSRange(location: 7, length: 2),
                replacementText: "",
                resultingSelection: NSRange(location: 9, length: 0)
            )
        )
    }

    func testBulletIndentationEditDeclinesIncreaseBeyondPreviousRowPlusTwo() {
        let text = "Parent\n  - nested\n    - deeper" as NSString
        // "    - deeper" starts at 18; caret sits on the marker.
        let selection = NSRange(location: 22, length: 0)

        XCTAssertNil(
            CapturePanelController.bulletIndentationEdit(
                direction: .increase,
                in: text,
                selectedRange: selection
            )
        )
    }

    func testBulletIndentationEditIncreasesFourSpaceMarkersWhenPreviousRowAllows() {
        let text = "Parent\n    - first\n    - second" as NSString
        // "    - second" starts at 19; caret sits on the marker at 23.
        let selection = NSRange(location: 23, length: 0)

        let edit = CapturePanelController.bulletIndentationEdit(
            direction: .increase,
            in: text,
            selectedRange: selection
        )

        XCTAssertEqual(
            edit,
            CaptureBulletIndentationEdit(
                replacementRange: NSRange(location: 19, length: 0),
                replacementText: "  ",
                resultingSelection: NSRange(location: 25, length: 0)
            )
        )
    }

    func testBulletIndentationEditDeclinesMultilineSelections() {
        let text = "Parent\n- first\n- second" as NSString
        // Starts inside "first" and extends past its line delimiter into "second".
        let selection = NSRange(location: 10, length: 10)

        XCTAssertNil(
            CapturePanelController.bulletIndentationEdit(direction: .increase, in: text, selectedRange: selection)
        )
        XCTAssertNil(
            CapturePanelController.bulletIndentationEdit(direction: .decrease, in: text, selectedRange: selection)
        )
    }

    @MainActor
    func testApplyBulletIndentationEditsTheBackingTextViewAndDismissesCompletion() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\n- confirm owner"
        textView.setSelectedRange(NSRange(location: 9, length: 0))

        XCTAssertTrue(
            CapturePanelController.applyBulletIndentation(.increase, firstResponder: textView, model: model)
        )
        XCTAssertEqual(textView.string, "Parent\n  - confirm owner")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 11, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testApplyBulletIndentationOutdentsAndDismissesCompletion() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\n  - confirm owner"
        textView.setSelectedRange(NSRange(location: 11, length: 0))

        XCTAssertTrue(
            CapturePanelController.applyBulletIndentation(.decrease, firstResponder: textView, model: model)
        )
        XCTAssertEqual(textView.string, "Parent\n- confirm owner")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 9, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testApplyBulletIndentationNestsAContinuationUnderThePreviousRow() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\n  - first\n  - second"
        textView.setSelectedRange(NSRange(location: 20, length: 0))

        XCTAssertTrue(
            CapturePanelController.applyBulletIndentation(.increase, firstResponder: textView, model: model)
        )
        XCTAssertEqual(textView.string, "Parent\n  - first\n    - second")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 22, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testApplyBulletIndentationDeclinesAndPreservesCompletionWhenLineIsInapplicable() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\nJust prose"
        textView.setSelectedRange(NSRange(location: 10, length: 0))

        XCTAssertFalse(
            CapturePanelController.applyBulletIndentation(.increase, firstResponder: textView, model: model)
        )
        XCTAssertEqual(textView.string, "Parent\nJust prose")
        XCTAssertNotNil(model.completionResponse)
    }

    @MainActor
    func testApplyBulletIndentationDeclinesNoneditableUnrelatedAndNilResponders() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let noneditable = NSTextView()
        noneditable.isEditable = false
        noneditable.string = "Parent\n- confirm owner"

        XCTAssertFalse(
            CapturePanelController.applyBulletIndentation(.increase, firstResponder: noneditable, model: model)
        )
        XCTAssertFalse(
            CapturePanelController.applyBulletIndentation(
                .decrease,
                firstResponder: NSButton(title: "Preview", target: nil, action: nil),
                model: model
            )
        )
        XCTAssertFalse(
            CapturePanelController.applyBulletIndentation(.increase, firstResponder: nil, model: model)
        )
        XCTAssertEqual(noneditable.string, "Parent\n- confirm owner")
        XCTAssertNotNil(model.completionResponse)
    }

    func testCaptureSnippetResolverExpandsEmDashTriggerInVariousContexts() {
        let fallback = SnipstopCatalogSnapshot.fallback.entries[0]
        func emDashEdit(range: NSRange) -> CaptureSnippetEdit {
            CaptureSnippetEdit(
                replacementRange: range,
                replacementText: "\u{2014}",
                resultingSelection: NSRange(location: range.location + 1, length: 0),
                entry: fallback,
                stopsUTF16: [],
                exitUTF16: 1
            )
        }

        XCTAssertNil(
            CaptureSnippetResolver.resolve(
                in: "--" as NSString, selectedRange: NSRange(location: 2, length: 0)),
            "bare -- is protected as pomodoro_shift"
        )

        let afterOrdinaryPrefix = "wait--" as NSString
        XCTAssertEqual(
            CaptureSnippetResolver.resolve(
                in: afterOrdinaryPrefix, selectedRange: NSRange(location: 6, length: 0)),
            emDashEdit(range: NSRange(location: 4, length: 2)),
            "trigger after ordinary prefix text"
        )

        let afterUnicodePrefix = "caf\u{00e9}--" as NSString
        XCTAssertEqual(
            CaptureSnippetResolver.resolve(
                in: afterUnicodePrefix, selectedRange: NSRange(location: 6, length: 0)),
            emDashEdit(range: NSRange(location: 4, length: 2)),
            "trigger after non-ASCII prefix text"
        )

        let followUp = "Parent\nfollow up--" as NSString
        XCTAssertEqual(
            CaptureSnippetResolver.resolve(
                in: followUp, selectedRange: NSRange(location: 18, length: 0)),
            emDashEdit(range: NSRange(location: 16, length: 2)),
            "trigger after follow up on a nested line"
        )

        let later = "Parent\n--later" as NSString
        XCTAssertEqual(
            CaptureSnippetResolver.resolve(
                in: later, selectedRange: NSRange(location: 9, length: 0)),
            emDashEdit(range: NSRange(location: 7, length: 2)),
            "trigger before suffix text on a nested line"
        )
    }

    func testCaptureSnippetResolverDeclinesNonCollapsedInsufficientOrMismatchedText() {
        let text = "wait--" as NSString

        XCTAssertNil(
            CaptureSnippetResolver.resolve(in: text, selectedRange: NSRange(location: 5, length: 1)),
            "non-collapsed selection"
        )
        XCTAssertNil(
            CaptureSnippetResolver.resolve(in: "-" as NSString, selectedRange: NSRange(location: 1, length: 0)),
            "insufficient preceding text"
        )
        XCTAssertNil(
            CaptureSnippetResolver.resolve(in: "a-" as NSString, selectedRange: NSRange(location: 2, length: 0)),
            "mismatched preceding text"
        )
        XCTAssertNil(
            CaptureSnippetResolver.resolve(in: text, selectedRange: NSRange(location: -1, length: 0)),
            "invalid (negative) selection bounds"
        )
        XCTAssertNil(
            CaptureSnippetResolver.resolve(in: text, selectedRange: NSRange(location: text.length + 1, length: 0)),
            "invalid (past-end) selection bounds"
        )
        XCTAssertNil(
            CaptureSnippetResolver.resolve(in: text, selectedRange: NSRange(location: 4, length: 0)),
            "caret not immediately after the trigger"
        )
    }

    @MainActor
    func testApplySnippetExpansionReplacesTriggerAndDismissesCompletion() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\nfollow up--"
        textView.setSelectedRange(NSRange(location: 18, length: 0))

        XCTAssertTrue(CapturePanelController.applySnippetExpansion(firstResponder: textView, model: model))
        XCTAssertEqual(textView.string, "Parent\nfollow up\u{2014}")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 17, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testApplySnippetExpansionPreservesSuffixAfterTheCaret() {
        let model = CapturePanelModel()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\n--later"
        textView.setSelectedRange(NSRange(location: 9, length: 0))

        XCTAssertTrue(CapturePanelController.applySnippetExpansion(firstResponder: textView, model: model))
        XCTAssertEqual(textView.string, "Parent\n\u{2014}later")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 8, length: 0))
    }

    @MainActor
    func testApplySnippetExpansionDeclinesAndPreservesCompletionWhenNoTriggerMatches() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\nJust prose"
        textView.setSelectedRange(NSRange(location: 17, length: 0))

        XCTAssertFalse(CapturePanelController.applySnippetExpansion(firstResponder: textView, model: model))
        XCTAssertEqual(textView.string, "Parent\nJust prose")
        XCTAssertNotNil(model.completionResponse)
    }

    @MainActor
    func testApplyTabEditorAssistExpandsSnippetBeforeAttemptingIndentation() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\n- confirm owner--"
        textView.setSelectedRange(NSRange(location: 24, length: 0))

        XCTAssertTrue(CapturePanelController.applyTabEditorAssist(firstResponder: textView, model: model))
        XCTAssertEqual(textView.string, "Parent\n- confirm owner\u{2014}")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 23, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testApplyTabEditorAssistFallsBackToBulletIndentationWhenNoSnippetMatches() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\n- confirm owner"
        textView.setSelectedRange(NSRange(location: 9, length: 0))

        XCTAssertTrue(CapturePanelController.applyTabEditorAssist(firstResponder: textView, model: model))
        XCTAssertEqual(textView.string, "Parent\n  - confirm owner")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 11, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testApplyTabEditorAssistDeclinesAndPreservesCompletionWhenNeitherAssistApplies() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\nJust prose"
        textView.setSelectedRange(NSRange(location: 10, length: 0))

        XCTAssertFalse(CapturePanelController.applyTabEditorAssist(firstResponder: textView, model: model))
        XCTAssertEqual(textView.string, "Parent\nJust prose")
        XCTAssertNotNil(model.completionResponse)
    }

    @MainActor
    func testDeleteToBeginningOfLineRemovesOnlyCurrentPhysicalLinePrefix() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Prior line\nprefix 🧪 suffix"
        let caret = (textView.string as NSString).range(of: "🧪 suffix").location
        textView.setSelectedRange(NSRange(location: caret, length: 0))

        XCTAssertTrue(
            CapturePanelController.deleteToBeginningOfLineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "Prior line\n🧪 suffix")
        XCTAssertEqual(
            textView.selectedRange(),
            NSRange(location: ("Prior line\n" as NSString).length, length: 0)
        )
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testDeleteToBeginningOfLineRemovesPreviousLineFromColumnZero() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "one\ntwo\n"
        textView.setSelectedRange(NSRange(location: 8, length: 0))

        XCTAssertTrue(
            CapturePanelController.deleteToBeginningOfLineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "one\n")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 0))
        XCTAssertNil(model.completionResponse)

        XCTAssertTrue(
            CapturePanelController.deleteToBeginningOfLineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 0))

        XCTAssertTrue(
            CapturePanelController.deleteToBeginningOfLineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 0))
    }

    @MainActor
    func testDeleteToBeginningOfLineKeepsNativeBehaviorForMidLineCarets() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "one\ntwo"
        textView.setSelectedRange(NSRange(location: 6, length: 0))

        XCTAssertTrue(
            CapturePanelController.deleteToBeginningOfLineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "one\no")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 4, length: 0))
        XCTAssertNil(model.completionResponse)

        XCTAssertTrue(
            CapturePanelController.deleteToBeginningOfLineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "o")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 0))
    }

    @MainActor
    func testDeleteToBeginningOfLineDeclinesNoneditableUnrelatedAndMissingResponders() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let noneditable = NSTextView()
        noneditable.isEditable = false
        noneditable.string = "Prior line\nprefix suffix"
        noneditable.setSelectedRange(NSRange(location: 17, length: 0))

        XCTAssertFalse(
            CapturePanelController.deleteToBeginningOfLineInEditableTextView(
                firstResponder: noneditable,
                model: model
            )
        )
        XCTAssertFalse(
            CapturePanelController.deleteToBeginningOfLineInEditableTextView(
                firstResponder: NSButton(title: "Preview", target: nil, action: nil),
                model: model
            )
        )
        XCTAssertFalse(
            CapturePanelController.deleteToBeginningOfLineInEditableTextView(
                firstResponder: nil,
                model: model
            )
        )
        XCTAssertEqual(noneditable.string, "Prior line\nprefix suffix")
        XCTAssertNotNil(model.completionResponse)
    }

    @MainActor
    func testDeleteEmptyBulletRowRemovesFinalPlaceholderRowAndItsNewline() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\n- "
        textView.setSelectedRange(NSRange(location: 9, length: 0))

        XCTAssertTrue(
            CapturePanelController.deleteEmptyBulletRowInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "Parent")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 6, length: 0))
        XCTAssertNil(model.completionResponse)
    }

    @MainActor
    func testDeleteEmptyBulletRowRemovesMiddlePlaceholderRowOnly() {
        let model = CapturePanelModel()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "Parent\n- \n- confirm owner"
        textView.setSelectedRange(NSRange(location: 9, length: 0))

        XCTAssertTrue(
            CapturePanelController.deleteEmptyBulletRowInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "Parent\n- confirm owner")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 6, length: 0))
    }

    @MainActor
    func testDeleteEmptyBulletRowRemovesFirstLinePlaceholderWithoutTouchingTheNewline() {
        let model = CapturePanelModel()

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "- \nChild"
        textView.setSelectedRange(NSRange(location: 2, length: 0))

        XCTAssertTrue(
            CapturePanelController.deleteEmptyBulletRowInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "\nChild")
    }

    @MainActor
    func testDeleteEmptyBulletRowPassesThroughOrdinaryBackspaceCases() {
        let model = CapturePanelModel()
        model.completionResponse = sampleCompletionResponse()

        let nonemptyBullet = NSTextView()
        nonemptyBullet.isEditable = true
        nonemptyBullet.string = "Parent\n- confirm owner"
        nonemptyBullet.setSelectedRange(NSRange(location: 22, length: 0))

        let selection = NSTextView()
        selection.isEditable = true
        selection.string = "Parent\n- "
        selection.setSelectedRange(NSRange(location: 7, length: 2))

        let noneditable = NSTextView()
        noneditable.isEditable = false
        noneditable.string = "Parent\n- "
        noneditable.setSelectedRange(NSRange(location: 9, length: 0))

        for textView in [nonemptyBullet, selection, noneditable] {
            let original = textView.string
            XCTAssertFalse(
                CapturePanelController.deleteEmptyBulletRowInEditableTextView(
                    firstResponder: textView,
                    model: model
                )
            )
            XCTAssertEqual(textView.string, original)
        }

        XCTAssertFalse(
            CapturePanelController.deleteEmptyBulletRowInEditableTextView(
                firstResponder: NSButton(title: "Preview", target: nil, action: nil),
                model: model
            )
        )
        XCTAssertNotNil(model.completionResponse)
    }

    func testHotKeyRegistrationConflictIsReported() {
        let conflictStatus = OSStatus(eventHotKeyExistsErr)
        let registrar = FakeHotKeyRegistrar(status: conflictStatus)
        let manager = HotKeyRegistry(registrar: registrar) { _ in }

        XCTAssertThrowsError(try manager.register(.capture, configuration: .development)) { error in
            XCTAssertEqual(
                error as? HotKeyRegistrationError,
                .registrationFailed(conflictStatus)
            )
        }
    }

    @MainActor
    func testProductionHotkeyIsTheDefaultAndDevelopmentChoicePersists() {
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        XCTAssertEqual(AppSettings(defaults: defaults).hotKeyConfiguration, .production)

        defaults.set(false, forKey: "useProductionHotkey")
        XCTAssertEqual(AppSettings(defaults: defaults).hotKeyConfiguration, .development)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @MainActor
    func testCaptureAliasHotkeyEnabledDefaultsToTrueAndPersists() {
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        XCTAssertTrue(AppSettings(defaults: defaults).captureAliasHotkeyEnabled)

        let settings = AppSettings(defaults: defaults)
        settings.captureAliasHotkeyEnabled = false
        XCTAssertFalse(defaults.bool(forKey: "captureAliasHotkeyEnabled"))
        XCTAssertFalse(AppSettings(defaults: defaults).captureAliasHotkeyEnabled)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @MainActor
    func testCanceledDraftStashCapacityDefaultsPersistsAndClamps() {
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.canceledDraftStashCapacity, 10)

        settings.canceledDraftStashCapacity = 24
        XCTAssertEqual(defaults.integer(forKey: "canceledDraftStashCapacity"), 24)
        XCTAssertEqual(AppSettings(defaults: defaults).canceledDraftStashCapacity, 24)

        settings.canceledDraftStashCapacity = 999
        XCTAssertEqual(settings.canceledDraftStashCapacity, 36)
        XCTAssertEqual(defaults.integer(forKey: "canceledDraftStashCapacity"), 36)

        settings.canceledDraftStashCapacity = -5
        XCTAssertEqual(settings.canceledDraftStashCapacity, 0)
        XCTAssertEqual(defaults.integer(forKey: "canceledDraftStashCapacity"), 0)

        defaults.set("not an integer", forKey: "canceledDraftStashCapacity")
        XCTAssertEqual(AppSettings(defaults: defaults).canceledDraftStashCapacity, 10)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @MainActor
    func testRefsInspectorNotesPageSizeDefaultsPersistsAndClamps() {
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.refsInspectorNotesPageSize, 5)

        settings.refsInspectorNotesPageSize = 5
        XCTAssertEqual(defaults.integer(forKey: "refsInspectorNotesPageSize"), 5)
        XCTAssertEqual(AppSettings(defaults: defaults).refsInspectorNotesPageSize, 5)

        settings.refsInspectorNotesPageSize = 99
        XCTAssertEqual(settings.refsInspectorNotesPageSize, 20)
        XCTAssertEqual(defaults.integer(forKey: "refsInspectorNotesPageSize"), 20)

        settings.refsInspectorNotesPageSize = 0
        XCTAssertEqual(settings.refsInspectorNotesPageSize, 1)
        XCTAssertEqual(defaults.integer(forKey: "refsInspectorNotesPageSize"), 1)

        defaults.set("not an integer", forKey: "refsInspectorNotesPageSize")
        XCTAssertEqual(AppSettings(defaults: defaults).refsInspectorNotesPageSize, 5)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @MainActor
    func testSpellingSettingDefaultsOnAndPersistsChanges() {
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.spellingEnabled)
        settings.spellingEnabled = false
        XCTAssertFalse(AppSettings(defaults: defaults).spellingEnabled)
    }

    @MainActor
    func testSimilarTasksSettingDefaultsOnAndPersistsChanges() {
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.similarTasksEnabled)

        settings.similarTasksEnabled = false
        XCTAssertFalse(defaults.bool(forKey: "similarTasksEnabled"))
        XCTAssertFalse(AppSettings(defaults: defaults).similarTasksEnabled)

        settings.similarTasksEnabled = true
        XCTAssertTrue(defaults.bool(forKey: "similarTasksEnabled"))
        XCTAssertTrue(AppSettings(defaults: defaults).similarTasksEnabled)
    }

    @MainActor
    func testOpenPDFUpdateNotificationsDefaultOnAndPersist() {
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.refsNotifyOpenPDFUpdates)

        settings.refsNotifyOpenPDFUpdates = false
        XCTAssertFalse(defaults.bool(forKey: "refsNotifyOpenPDFUpdates"))
        XCTAssertFalse(AppSettings(defaults: defaults).refsNotifyOpenPDFUpdates)

        settings.refsNotifyOpenPDFUpdates = true
        XCTAssertTrue(defaults.bool(forKey: "refsNotifyOpenPDFUpdates"))
        XCTAssertTrue(AppSettings(defaults: defaults).refsNotifyOpenPDFUpdates)
    }

    @MainActor
    func testHighlightsSaveScanDefaultsOnAndPersistsChanges() {
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.refsScanOnHighlightsSave)

        settings.refsScanOnHighlightsSave = false
        XCTAssertFalse(defaults.bool(forKey: "refsScanOnHighlightsSave"))
        XCTAssertFalse(AppSettings(defaults: defaults).refsScanOnHighlightsSave)

        settings.refsScanOnHighlightsSave = true
        XCTAssertTrue(defaults.bool(forKey: "refsScanOnHighlightsSave"))
        XCTAssertTrue(AppSettings(defaults: defaults).refsScanOnHighlightsSave)
    }

    @MainActor
    func testStashCapacityPropagationTrimsImmediatelyAndPayloadsStayOutOfDefaultsAndDiagnostics() {
        let suiteName = "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settings = AppSettings(defaults: defaults)
        let stash = CanceledDraftStash(capacity: settings.canceledDraftStashCapacity)
        let cancellable = settings.$canceledDraftStashCapacity.sink { capacity in
            stash.updateCapacity(capacity)
        }
        let secret = "private canceled draft"

        stash.push("old")
        stash.push(secret)
        settings.canceledDraftStashCapacity = 1

        XCTAssertEqual(stash.entries.map(\.text), [secret])
        XCTAssertEqual(defaults.integer(forKey: "canceledDraftStashCapacity"), 1)
        XCTAssertFalse(defaults.dictionaryRepresentation().description.contains(secret))

        settings.diagnosticStatus = "Canceled draft stashed"
        XCTAssertFalse(settings.diagnosticHistory.description.contains(secret))
        cancellable.cancel()
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testInfoPlistDeclaresUiElementAndBundleIdentity() throws {
        let plistURL = packageRoot().appendingPathComponent("Resources/Info.plist")
        let data = try Data(contentsOf: plistURL)
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        )

        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, "org.bobs.bob-mac-capture")
        XCTAssertEqual(plist["CFBundleDisplayName"] as? String, "Bob Mac Capture")
        XCTAssertEqual(plist["LSUIElement"] as? String, "1")
        XCTAssertEqual(plist["LSMinimumSystemVersion"] as? String, "26.0")
    }

    @MainActor
    func testMainMenuExposesStandardEditSelectorsAndQuit() throws {
        // Regression guard for the AppKit entry-point migration: without an explicit
        // main menu, the capture editor silently loses Cmd-X/C/V/A/Z and the app loses
        // Cmd-Q, since neither the SwiftUI app lifecycle nor a nib supplies one anymore.
        // Paste intentionally deviates from stock `paste:` so rich browser pasteboards
        // enter the capture grammar as plain text without a synchronous HTML import.
        let mainMenu = AppDelegate.makeMainMenu()

        XCTAssertEqual(mainMenu.items.count, 2)

        let editMenu = try XCTUnwrap(mainMenu.items[1].submenu)
        let editSelectors = editMenu.items.map { $0.action.map(NSStringFromSelector) }
        XCTAssertEqual(
            editSelectors,
            [
                "undo:", "redo:", nil, "cut:", "copy:", "pastePlainText:", "selectAll:", nil,
                "captureThisItem:", "duplicateTask:", "insertSnippet:", "newSnippet:",
            ]
        )
        XCTAssertEqual(
            editMenu.items.map(\.keyEquivalent),
            ["z", "z", "", "x", "c", "v", "a", "", "", "d", "", ""]
        )
        XCTAssertEqual(editMenu.items[1].keyEquivalentModifierMask, [.command, .shift])
        XCTAssertEqual(
            editMenu.items.suffix(4).map(\.title),
            ["Capture This Item", "Duplicate Task…", "Insert Snippet…", "New Snippet…"])

        let appMenu = try XCTUnwrap(mainMenu.items[0].submenu)
        let quitItem = try XCTUnwrap(appMenu.items.last)
        XCTAssertEqual(quitItem.title, "Quit Bob Mac Capture")
        XCTAssertEqual(quitItem.action, #selector(NSApplication.terminate(_:)))
        XCTAssertEqual(quitItem.keyEquivalent, "q")
    }

    @MainActor
    func testMenuValidationLeavesUnrelatedSelectorsEnabled() {
        let delegate = AppDelegate()
        let menuItem = NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z")

        XCTAssertTrue(delegate.validateMenuItem(menuItem))
    }

    @MainActor
    func testApplicationWillTerminateStashesLiveDraft() {
        let stash = CanceledDraftStash(capacity: 10)
        let model = CapturePanelModel(canceledDraftStash: stash)
        model.plainDraft = "Call bank @Cash"
        let delegate = AppDelegate()
        delegate.panelModel = model

        delegate.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification)
        )

        XCTAssertEqual(stash.entries.map(\.text), ["Call bank @Cash"])
        XCTAssertEqual(model.plainDraft, "Call bank @Cash")
    }

    @MainActor
    func testApplicationWillTerminateWithNoPanelModelDoesNotCrash() {
        let delegate = AppDelegate()
        delegate.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification)
        )
    }

    @MainActor
    func testStatusMenuOffersRestartBeforeQuit() {
        // Regression guard for the restart flow: Restart must sit directly below the
        // separator and directly above Quit, and every item's action/key-equivalent
        // must match what configureStatusItem() wires up.
        let menu = AppDelegate.makeStatusMenu()

        XCTAssertEqual(
            menu.items.map(\.title),
            [
                "Capture", "Event Note…", "File Meeting Notes…", "Bob Refs…", "Settings", "Recheck Bob", "",
                "Restart Bob Mac Capture", "Quit Bob Mac Capture",
            ]
        )
        XCTAssertTrue(menu.items[6].isSeparatorItem)
        XCTAssertEqual(
            menu.items.map { $0.action.map(NSStringFromSelector) },
            [
                "openCapturePanel", "openEventNotePanel", "openMeetingNotesPanel", "openRefsPanel", "openSettings",
                "recheckBob", nil, "restartApp", "quit",
            ]
        )
        XCTAssertEqual(menu.items.map(\.keyEquivalent), ["", "", "", "o", ",", "", "", "", "q"])
    }

    @MainActor
    func testOpenSettingsMenuActionUsesRegisteredSettingsPresenterOnce() {
        let delegate = AppDelegate()
        var showSettingsCount = 0
        delegate.settingsPresentation = SettingsPresentation {
            showSettingsCount += 1
        }

        delegate.openSettings()

        // Settings shows in an app-owned panel that takes focus on its own;
        // presenting never asks NSApp to activate anymore.
        XCTAssertEqual(showSettingsCount, 1)
    }

    @MainActor
    func testDiagnosticHistoryRecordsChangesAndStaysBounded() {
        let defaults = UserDefaults(suiteName: "org.bobs.bob-mac-capture.tests.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)

        settings.diagnosticStatus = "Starting"
        XCTAssertTrue(settings.diagnosticHistory.isEmpty, "Setting the same value must not record a duplicate")

        for index in 0..<25 {
            settings.diagnosticStatus = "Status \(index)"
        }

        XCTAssertEqual(settings.diagnosticHistory.count, 20)
        XCTAssertFalse(settings.diagnosticHistory.contains { $0.hasSuffix("Status 0") })
        XCTAssertTrue(settings.diagnosticHistory.contains { $0.hasSuffix("Status 24") })
    }

    func testLaunchAtLoginStateMapping() {
        XCTAssertTrue(LaunchAtLoginState(status: .enabled).enabled)
        XCTAssertFalse(LaunchAtLoginState(status: .notRegistered).enabled)
        XCTAssertFalse(LaunchAtLoginState(status: .requiresApproval).enabled)
        XCTAssertFalse(LaunchAtLoginState(status: .notFound).enabled)
    }

    @MainActor
    private func sampleCompletionResponse() -> CaptureCompletionResponse {
        CaptureCompletionResponse(
            ok: true,
            cursor: 8,
            replacement: CaptureRange(start: 6, end: 8),
            context: "route",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "mac_inbox",
                    route: "mac_inbox",
                    label: "mac_inbox.md",
                    kind: "inbox"
                )
            ]
        )
    }

    private func samplePomodoroNameCompletionResponse() -> CaptureCompletionResponse {
        CaptureCompletionResponse(
            ok: true,
            cursor: 26,
            replacement: CaptureRange(start: 26, end: 26),
            context: "pomodoro_name",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "memory",
                    taskRef: "31:1a2b3c4d",
                    childCount: 5,
                    name: "MEMORY",
                    requiresName: false,
                    isCurrent: true,
                    matchCount: 2
                ),
                CaptureCompletionCandidate(
                    replacement: "",
                    taskRef: "38:0b1c2d3e",
                    childCount: 0,
                    name: nil,
                    requiresName: true,
                    placeholder: true,
                    matchCount: 1
                ),
            ]
        )
    }

    private func sampleMissingTaskCompletionResponse() -> CaptureCompletionResponse {
        CaptureCompletionResponse(
            ok: true,
            cursor: 15,
            replacement: CaptureRange(start: 11, end: 15),
            context: "task",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "goog-exit",
                    route: "cash",
                    taskRef: "4:googexit",
                    blockID: "goog-exit",
                    requiresBlockID: false,
                    statusSymbol: "*",
                    statusName: "Next",
                    statusType: "ON_HOLD",
                    text: "Finish Google Exit Packet!",
                    section: "Tasks",
                    depth: 1,
                    childCount: 1
                ),
                CaptureCompletionCandidate(
                    replacement: "",
                    route: "cash",
                    taskRef: "8:missingidea",
                    blockID: nil,
                    requiresBlockID: true,
                    statusSymbol: " ",
                    statusName: "Todo",
                    statusType: "TODO",
                    text: "Plan the handoff",
                    section: "Tasks",
                    depth: 1,
                    childCount: 0
                ),
            ]
        )
    }

    private enum BulletEditTestError: Error {
        case unresolved
    }

    private enum LineAboveEditTestError: Error {
        case unresolved
    }

    private func applyBulletEdit(
        text: String,
        selectedRange: NSRange
    ) throws -> (text: String, selection: NSRange) {
        guard let edit = CaptureBulletNewlineEditResolver.resolve(
            in: text,
            selectedRange: selectedRange
        ) else {
            throw BulletEditTestError.unresolved
        }
        let result = NSMutableString(string: text)
        result.replaceCharacters(in: edit.replacementRange, with: edit.replacementText)
        return (String(result), edit.selectedRange)
    }

    private func applyLineAboveEdit(
        text: String,
        selectedRange: NSRange
    ) throws -> (text: String, selection: NSRange, edit: CaptureLineAboveEdit) {
        guard let edit = CaptureLineAboveEditResolver.resolve(
            in: text,
            selectedRange: selectedRange
        ) else {
            throw LineAboveEditTestError.unresolved
        }
        let result = NSMutableString(string: text)
        result.replaceCharacters(in: edit.replacementRange, with: edit.replacementText)
        return (String(result), edit.resultingSelection, edit)
    }

    private func keyEvent(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        characters: String = "",
        isARepeat: Bool = false
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: isARepeat,
            keyCode: keyCode
        )!
    }

    private func packageRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func contentMetrics(ideal: CGFloat, minimum: CGFloat) -> CapturePanelContentMetrics {
        CapturePanelContentMetrics(
            idealContentHeight: ideal,
            minimumVisibleContentHeight: minimum
        )
    }
}

private final class FakeHotKeyRegistrar: HotKeyRegistering {
    let status: OSStatus

    init(status: OSStatus) {
        self.status = status
    }

    func register(
        configuration: HotKeyConfiguration,
        identifier: EventHotKeyID,
        reference: UnsafeMutablePointer<EventHotKeyRef?>?
    ) -> OSStatus {
        status
    }

    func unregister(reference: EventHotKeyRef) {}
}
