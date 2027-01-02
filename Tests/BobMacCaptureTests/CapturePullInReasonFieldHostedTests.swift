import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Hosted live-panel tests for the Pull-In cancel/drop reason field and filter bar.
/// Drives the real `NSPanel`, `CapturePanelController`, field editor, and `fake-bob`.
@MainActor
final class CapturePullInReasonFieldHostedTests: XCTestCase {
    private static let alphaKey = "deps.md#^alpha"
    private static let betaKey = "deps.md#^beta"
    private static let reqOwner =
        "sase.md#^ship@7509122af6ef7ccfc5ee142ebf96f11ac12ef529379b6b0cc912f32aacdb3668"
    private static let req1 = "\(reqOwner)/req/1~a59403fe"
    private static let req11 = "\(reqOwner)/req/1.1~5b8c8295"
    private static let req2 = "\(reqOwner)/req/2~32b0533b"

    func testTypingCancelReasonKeepsFocusAndStagesOnlyOnReturn() async throws {
        let hosted = try await openPullInCard(
            dryRunName: "capture-offer-close-preview.json",
            draft: "!sase:bar"
        )
        defer { hosted.tearDown() }

        // Start as in the video: Alpha highlighted with Cancel staged, and Beta marked.
        hosted.model.beginPullInCancelForRow(Self.alphaKey)
        hosted.model.confirmPullInReason()
        hosted.model.togglePullInOffer(Self.betaKey)
        XCTAssertFalse(try hosted.press(126, ""))
        try await hosted.flushUI()

        XCTAssertEqual(hosted.model.pullInChoice?.highlightedKey, Self.alphaKey)
        XCTAssertEqual(hosted.model.pullInChoice?.verdicts[Self.alphaKey], .cancel(""))
        XCTAssertEqual(hosted.model.pullInChoice?.markedKeys, [Self.betaKey])
        XCTAssertNil(hosted.model.pullInChoice?.activeReasonKey)

        // First Control-Shift-X clears the staged Cancel on Alpha.
        XCTAssertFalse(try hosted.press(7, "X", [.control, .shift]))
        try await hosted.flushUI()
        XCTAssertNil(hosted.model.pullInChoice?.verdicts[Self.alphaKey])
        XCTAssertNil(hosted.model.pullInChoice?.activeReasonKey)
        XCTAssertEqual(hosted.model.pullInChoice?.highlightedKey, Self.alphaKey)
        XCTAssertEqual(hosted.model.pullInChoice?.markedKeys, [Self.betaKey])

        // Second Control-Shift-X opens "Why cancel? (optional)" on Alpha.
        XCTAssertFalse(try hosted.press(7, "X", [.control, .shift]))
        let (field, _) = try await waitForFocusedField(
            identifier: pullInReasonFieldAccessibilityIdentifier,
            in: hosted
        )
        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonKey, Self.alphaKey)
        XCTAssertEqual(field.placeholderString, "Why cancel? (optional)")

        var expected = ""
        for character in "It moved" {
            let liveField = try XCTUnwrap(
                hosted.field(identifier: pullInReasonFieldAccessibilityIdentifier)
            )
            let editor = try XCTUnwrap(liveField.currentEditor() as? NSTextView)
            editor.insertText(String(character), replacementRange: editor.selectedRange())
            expected.append(character)
            try await hosted.flushUI()

            let verdict = hosted.model.pullInChoice?.verdicts[Self.alphaKey]
            let highlight = hosted.model.pullInChoice?.highlightedKey
            let activeKey = hosted.model.pullInChoice?.activeReasonKey
            let detail =
                "after typing '\(character)' (expected '\(expected)'): "
                + "activeReasonKey=\(String(describing: activeKey)), "
                + "verdict=\(String(describing: verdict)), "
                + "highlight=\(String(describing: highlight))"

            XCTAssertEqual(activeKey, Self.alphaKey, detail)
            XCTAssertTrue(liveField.holdsFirstResponder, detail)
            XCTAssertNil(verdict, detail)
            XCTAssertEqual(highlight, Self.alphaKey, detail)
            XCTAssertEqual(hosted.model.pullInChoice?.markedKeys, [Self.betaKey], detail)
            XCTAssertEqual(hosted.model.pullInChoice?.activeReasonText, expected, detail)
            let currentEditor = liveField.currentEditor() as? NSTextView
            XCTAssertEqual(currentEditor?.string, expected, detail)
            guard activeKey == Self.alphaKey, liveField.holdsFirstResponder else {
                return
            }
        }

        // Return stages the full reason once and advances highlight to Beta.
        XCTAssertFalse(try hosted.pressReturn())
        try await hosted.flushUI()

        XCTAssertNil(hosted.model.pullInChoice?.activeReasonKey)
        XCTAssertEqual(hosted.model.pullInChoice?.verdicts, [Self.alphaKey: .cancel("It moved")])
        XCTAssertEqual(hosted.model.pullInChoice?.stagedCancelReason(Self.alphaKey), "It moved")
        XCTAssertEqual(hosted.model.pullInChoice?.highlightedKey, Self.betaKey)
        XCTAssertEqual(hosted.model.pullInChoice?.markedKeys, [Self.betaKey])
        XCTAssertEqual(hosted.writeCallCount, 0)
    }

    func testTypingDropReasonKeepsFocusAndStagesRequirementDropOnReturn() async throws {
        let hosted = try await openPullInCard(
            dryRunName: "capture-req-close-preview.json",
            draft: "!sase:ship"
        )
        defer { hosted.tearDown() }

        XCTAssertEqual(hosted.model.pullInChoice?.highlightedKey, Self.req1)
        XCTAssertFalse(try hosted.press(7, "X", [.control, .shift]))
        let (field, _) = try await waitForFocusedField(
            identifier: pullInReasonFieldAccessibilityIdentifier,
            in: hosted
        )
        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonKey, Self.req1)
        XCTAssertEqual(field.placeholderString, "Why drop it? (optional)")

        var expected = ""
        for character in "Out of scope" {
            let liveField = try XCTUnwrap(
                hosted.field(identifier: pullInReasonFieldAccessibilityIdentifier)
            )
            let editor = try XCTUnwrap(liveField.currentEditor() as? NSTextView)
            editor.insertText(String(character), replacementRange: editor.selectedRange())
            expected.append(character)
            try await hosted.flushUI()

            let reqChoice = hosted.model.pullInChoice?.requirementChoice(for: Self.req1)
            let activeKey = hosted.model.pullInChoice?.activeReasonKey
            let detail =
                "after typing '\(character)' (expected '\(expected)'): "
                + "activeReasonKey=\(String(describing: activeKey)), "
                + "choice=\(String(describing: reqChoice))"

            XCTAssertEqual(activeKey, Self.req1, detail)
            XCTAssertTrue(liveField.holdsFirstResponder, detail)
            XCTAssertNil(reqChoice, detail)
            XCTAssertEqual(hosted.model.pullInChoice?.highlightedKey, Self.req1, detail)
            XCTAssertEqual(hosted.model.pullInChoice?.activeReasonText, expected, detail)
            let currentEditor = liveField.currentEditor() as? NSTextView
            XCTAssertEqual(currentEditor?.string, expected, detail)
            guard activeKey == Self.req1, liveField.holdsFirstResponder else {
                return
            }
        }

        XCTAssertFalse(try hosted.pressReturn())
        try await hosted.flushUI()

        XCTAssertNil(hosted.model.pullInChoice?.activeReasonKey)
        XCTAssertEqual(
            hosted.model.pullInChoice?.requirementChoice(for: Self.req1),
            .drop(reason: "Out of scope")
        )
        XCTAssertNil(hosted.model.pullInChoice?.requirementChoice(for: Self.req11))
        XCTAssertNil(hosted.model.pullInChoice?.requirementChoice(for: Self.req2))
        XCTAssertEqual(hosted.model.pullInChoice?.highlightedKey, Self.req11)
        XCTAssertEqual(hosted.writeCallCount, 0)
    }

    func testControlNRecallKeepsFieldOpenAndAppendsAtEnd() async throws {
        let hosted = try await openPullInCard(
            dryRunName: "capture-offer-close-preview.json",
            draft: "!sase:bar"
        )
        defer { hosted.tearDown() }

        XCTAssertFalse(try hosted.press(7, "X", [.control, .shift]))
        _ = try await waitForFocusedField(
            identifier: pullInReasonFieldAccessibilityIdentifier,
            in: hosted
        )

        guard try await typeReason("du", expectedKey: Self.alphaKey, in: hosted) else {
            return
        }

        try await waitUntil("recall rows for 'du' appear") {
            hosted.panel.contentView?.layoutSubtreeIfNeeded()
            return hosted.model.pullInRecall.shouldShowBand
                && hosted.model.pullInRecall.visibleRows.first?.phrase.text
                    == "duplicate of planning"
        }

        // Control-N fills the top recall row while keeping the reason field open and focused.
        XCTAssertFalse(try hosted.press(45, "\u{0e}", .control))
        try await waitUntil("recall fill reaches reason field") {
            hosted.panel.contentView?.layoutSubtreeIfNeeded()
            guard let field = hosted.field(identifier: pullInReasonFieldAccessibilityIdentifier)
            else {
                return false
            }
            return hosted.model.pullInChoice?.activeReasonText == "duplicate of planning"
                && field.stringValue == "duplicate of planning"
        }
        try await hosted.flushUI()

        let field = try XCTUnwrap(
            hosted.field(identifier: pullInReasonFieldAccessibilityIdentifier)
        )
        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonKey, Self.alphaKey)
        XCTAssertTrue(field.holdsFirstResponder)
        XCTAssertNil(hosted.model.pullInChoice?.verdicts[Self.alphaKey])

        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText("!", replacementRange: editor.selectedRange())
        try await hosted.flushUI()

        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonKey, Self.alphaKey)
        XCTAssertTrue(field.holdsFirstResponder)
        XCTAssertNil(hosted.model.pullInChoice?.verdicts[Self.alphaKey])
        XCTAssertEqual(
            (field.currentEditor() as? NSTextView)?.string,
            "duplicate of planning!"
        )
        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonText, "duplicate of planning!")
    }

    func testClickingRecallRowKeepsFocusAndLaterBlurStagesOnce() async throws {
        let hosted = try await openPullInCard(
            dryRunName: "capture-offer-close-preview.json",
            draft: "!sase:bar"
        )
        defer { hosted.tearDown() }

        XCTAssertFalse(try hosted.press(7, "X", [.control, .shift]))
        _ = try await waitForFocusedField(
            identifier: pullInReasonFieldAccessibilityIdentifier,
            in: hosted
        )

        guard try await typeReason("no", expectedKey: Self.alphaKey, in: hosted) else {
            return
        }

        try await waitUntil("recall row for 'no longer needed' is ready") {
            hosted.panel.contentView?.layoutSubtreeIfNeeded()
            return hosted.model.pullInRecall.shouldShowBand
                && hosted.model.pullInRecall.visibleRows.contains {
                    $0.phrase.text == "no longer needed"
                }
        }

        let row = try XCTUnwrap(
            hosted.model.pullInRecall.visibleRows.first {
                $0.phrase.text == "no longer needed"
            }
        )
        let targetID = CapturePullInRecallBand.clickTargetID(for: row.phrase.key)
        let clickPoint = try await waitForClickTarget(
            "USED BEFORE row for 'no longer needed'",
            targetID: targetID,
            in: hosted
        )

        let fieldBeforeClick = try XCTUnwrap(
            hosted.field(identifier: pullInReasonFieldAccessibilityIdentifier)
        )
        var endedCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSControl.textDidEndEditingNotification,
            object: fieldBeforeClick,
            queue: nil
        ) { _ in
            endedCount += 1
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        try await hosted.click(windowPoint: clickPoint)
        try await waitUntil(
            "clicked recall row fills reason",
            condition: {
                hosted.panel.contentView?.layoutSubtreeIfNeeded()
                return hosted.model.pullInChoice?.activeReasonText == "no longer needed"
            },
            diagnostics: {
                hosted.reasonDiagnostics(
                    extra: "clickPoint=\(clickPoint), panel=\(hosted.panel.frame), "
                        + "endedCount=\(endedCount)"
                )
            }
        )
        try await hosted.flushUI()

        let field = try XCTUnwrap(
            hosted.field(identifier: pullInReasonFieldAccessibilityIdentifier)
        )
        XCTAssertEqual(endedCount, 0)
        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonKey, Self.alphaKey)
        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonText, "no longer needed")
        XCTAssertTrue(field.holdsFirstResponder)
        XCTAssertEqual(
            (field.currentEditor() as? NSTextView)?.string,
            "no longer needed"
        )
        XCTAssertNil(hosted.model.pullInChoice?.verdicts[Self.alphaKey])
        XCTAssertEqual(hosted.model.pullInChoice?.highlightedKey, Self.alphaKey)

        // Move focus away in AppKit; the full reason must stage exactly once.
        XCTAssertTrue(hosted.panel.makeFirstResponder(nil))
        try await hosted.flushUI()

        XCTAssertEqual(endedCount, 1)
        XCTAssertNil(hosted.model.pullInChoice?.activeReasonKey)
        XCTAssertEqual(
            hosted.model.pullInChoice?.verdicts,
            [Self.alphaKey: .cancel("no longer needed")]
        )
        XCTAssertEqual(
            hosted.model.pullInChoice?.stagedCancelReason(Self.alphaKey),
            "no longer needed"
        )
        XCTAssertEqual(hosted.model.pullInChoice?.highlightedKey, Self.betaKey)
    }

    func testClickingLinkRowInsertsLinkKeepsFocusAndLaterBlurStagesOnce() async throws {
        let hosted = try await openPullInCard(
            dryRunName: "capture-offer-close-preview.json",
            draft: "!sase:bar"
        )
        defer { hosted.tearDown() }

        XCTAssertFalse(try hosted.press(7, "X", [.control, .shift]))
        _ = try await waitForFocusedField(
            identifier: pullInReasonFieldAccessibilityIdentifier,
            in: hosted
        )

        guard try await typeReason("fix [[sas", expectedKey: Self.alphaKey, in: hosted) else {
            return
        }

        try await waitUntil("LINK rows for 'fix [[sas' appear") {
            hosted.panel.contentView?.layoutSubtreeIfNeeded()
            return hosted.model.pullInLinkBandVisible
                && !hosted.model.pullInLink.isRefreshing
                && hosted.model.pullInLink.text == "fix [[sas"
                && hosted.model.pullInLink.visibleCandidates.first?.name == "sase"
        }

        let candidate = try XCTUnwrap(hosted.model.pullInLink.visibleCandidates.first)
        let targetID = CapturePullInLinkBand.clickTargetID(for: candidate.id)
        let clickPoint = try await waitForClickTarget(
            "LINK row for 'sase'",
            targetID: targetID,
            in: hosted
        )

        let fieldBeforeClick = try XCTUnwrap(
            hosted.field(identifier: pullInReasonFieldAccessibilityIdentifier)
        )
        var endedCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSControl.textDidEndEditingNotification,
            object: fieldBeforeClick,
            queue: nil
        ) { _ in
            endedCount += 1
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        try await hosted.click(windowPoint: clickPoint)
        try await waitUntil(
            "clicked LINK row inserts link",
            condition: {
                hosted.panel.contentView?.layoutSubtreeIfNeeded()
                return hosted.model.pullInChoice?.activeReasonText == "fix [[sase]]"
                    && !hosted.model.pullInLinkBandVisible
            },
            diagnostics: {
                hosted.reasonDiagnostics(
                    extra: "clickPoint=\(clickPoint), panel=\(hosted.panel.frame), "
                        + "endedCount=\(endedCount)"
                )
            }
        )
        try await hosted.flushUI()

        let field = try XCTUnwrap(
            hosted.field(identifier: pullInReasonFieldAccessibilityIdentifier)
        )
        XCTAssertEqual(endedCount, 0)
        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonKey, Self.alphaKey)
        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonText, "fix [[sase]]")
        XCTAssertTrue(field.holdsFirstResponder)
        XCTAssertEqual(
            (field.currentEditor() as? NSTextView)?.string,
            "fix [[sase]]"
        )
        XCTAssertNil(hosted.model.pullInChoice?.verdicts[Self.alphaKey])
        XCTAssertEqual(hosted.model.pullInChoice?.highlightedKey, Self.alphaKey)

        // Move focus away in AppKit; the inserted link reason must stage exactly once.
        XCTAssertTrue(hosted.panel.makeFirstResponder(nil))
        try await hosted.flushUI()

        XCTAssertEqual(endedCount, 1)
        XCTAssertNil(hosted.model.pullInChoice?.activeReasonKey)
        XCTAssertEqual(
            hosted.model.pullInChoice?.verdicts,
            [Self.alphaKey: .cancel("fix [[sase]]")]
        )
        XCTAssertEqual(
            hosted.model.pullInChoice?.stagedCancelReason(Self.alphaKey),
            "fix [[sase]]"
        )
        XCTAssertEqual(hosted.model.pullInChoice?.highlightedKey, Self.betaKey)
    }

    func testNameStageEscapeReturnsCaretAtEndWithNoSelection() async throws {
        let hosted = try await openPullInCard(
            dryRunName: "capture-offer-close-preview.json",
            draft: "!sase:bar"
        )
        defer { hosted.tearDown() }

        XCTAssertFalse(try hosted.press(7, "X", [.control, .shift]))
        _ = try await waitForFocusedField(
            identifier: pullInReasonFieldAccessibilityIdentifier,
            in: hosted
        )

        let text = "Superseded by ((api do"
        guard try await typeReason(text, expectedKey: Self.alphaKey, in: hosted) else {
            return
        }

        try await waitUntil("LINK task rows for '((api do' appear") {
            hosted.panel.contentView?.layoutSubtreeIfNeeded()
            return hosted.model.pullInLinkBandVisible
                && hosted.model.pullInLink.isTasks
                && !hosted.model.pullInLink.isRefreshing
                && hosted.model.pullInLink.text == text
                && hosted.model.pullInLink.candidates.count == 4
        }

        // Move to the ID-less row ("API doc lint") and open the NAME stage with Return.
        XCTAssertFalse(try hosted.press(125, ""))
        try await hosted.flushUI()
        if case .name? = hosted.model.pullInLink.selectedAction {
            XCTAssertEqual(hosted.model.pullInLink.selectedCandidate?.text, "API doc lint")
        } else {
            let action = String(describing: hosted.model.pullInLink.selectedAction)
            XCTFail("Expected ID-less row selected, got \(action)")
            return
        }

        XCTAssertFalse(try hosted.pressReturn())
        try await waitUntil("NAME stage block ID field takes focus") {
            hosted.panel.contentView?.layoutSubtreeIfNeeded()
            return hosted.model.pullInLinkNaming
                && CapturePanelController.findBlockIDField(in: hosted.panel.contentView)?
                    .holdsFirstResponder == true
        }
        try await hosted.flushUI()
        XCTAssertNil(hosted.model.pullInChoice?.verdicts[Self.alphaKey])

        // Esc returns focus to the reason field with the caret at the end and nothing selected.
        XCTAssertFalse(try hosted.pressEscape())
        let (field, _) = try await waitForFocusedField(
            identifier: pullInReasonFieldAccessibilityIdentifier,
            in: hosted
        )
        try await hosted.flushUI()

        XCTAssertFalse(hosted.model.pullInLinkNaming)
        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonKey, Self.alphaKey)
        XCTAssertEqual(hosted.model.pullInChoice?.activeReasonText, text)
        XCTAssertTrue(field.holdsFirstResponder)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertEqual(editor.string, text)
        XCTAssertEqual(
            editor.selectedRange(),
            NSRange(location: (text as NSString).length, length: 0)
        )
        XCTAssertNil(hosted.model.pullInChoice?.verdicts[Self.alphaKey])
    }

    func testTypingTwoLettersInFilterOffersGivesTwoLetterFilter() async throws {
        let hosted = try await openPullInCard(
            dryRunName: "capture-offer-close-preview.json",
            draft: "!sase:bar"
        )
        defer { hosted.tearDown() }

        hosted.model.focusPullInChoiceFilter()
        let (field, _) = try await waitForFocusedField(
            identifier: pullInFilterFieldAccessibilityIdentifier,
            in: hosted
        )

        var endedCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSControl.textDidEndEditingNotification,
            object: field,
            queue: nil
        ) { _ in
            endedCount += 1
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        var expected = ""
        for character in "al" {
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            editor.insertText(String(character), replacementRange: editor.selectedRange())
            expected.append(character)
            try await hosted.flushUI()

            XCTAssertEqual(endedCount, 0)
            XCTAssertTrue(field.holdsFirstResponder)
            XCTAssertEqual((field.currentEditor() as? NSTextView)?.string, expected)
            XCTAssertEqual(hosted.model.pullInChoice?.filterText, expected)
        }
    }

    // MARK: - Helpers

    @MainActor
    private final class HostedPanel {
        let model: CapturePanelModel
        let controller: CapturePanelController
        let panel: NSPanel
        let recordURL: URL
        let writeFileURL: URL
        private var nextEventNumber = 1

        init(
            model: CapturePanelModel,
            controller: CapturePanelController,
            panel: NSPanel,
            recordURL: URL,
            writeFileURL: URL
        ) {
            self.model = model
            self.controller = controller
            self.panel = panel
            self.recordURL = recordURL
            self.writeFileURL = writeFileURL
        }

        var draftEditor: NSTextView? { Self.findDraftEditor(in: panel.contentView) }

        var writeCallCount: Int {
            let record = (try? String(contentsOf: recordURL, encoding: .utf8)) ?? ""
            return record.components(separatedBy: "argv=")
                .dropFirst()
                .filter { $0.hasPrefix("capture ") && !$0.contains("--dry-run") }
                .count
        }

        func field(identifier: String) -> CapturePickerFilterNSTextField? {
            CapturePanelController.findPickerFilterField(
                in: panel.contentView,
                identifier: identifier,
                firstResponder: panel.firstResponder
            )
        }

        /// Sends a key-down through the panel monitor first, then AppKit.
        /// Returns whether AppKit received the event.
        @discardableResult
        func press(
            _ code: UInt16,
            _ characters: String,
            _ modifiers: NSEvent.ModifierFlags = [],
            isRepeat: Bool = false
        ) throws -> Bool {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown,
                    location: .zero,
                    modifierFlags: modifiers,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber,
                    context: nil,
                    characters: characters,
                    charactersIgnoringModifiers: characters,
                    isARepeat: isRepeat,
                    keyCode: code
                )
            )
            guard let passed = controller.handleMonitoredEvent(event) else { return false }
            panel.sendEvent(passed)
            return true
        }

        @discardableResult
        func pressReturn(_ modifiers: NSEvent.ModifierFlags = []) throws -> Bool {
            try press(36, "\r", modifiers)
        }

        @discardableResult
        func pressEscape() throws -> Bool {
            try press(53, "\u{1b}")
        }

        func click(windowPoint: NSPoint) async throws {
            let eventNumber = nextEventNumber
            nextEventNumber += 1
            let downTime = ProcessInfo.processInfo.systemUptime

            let down = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: .leftMouseDown,
                    location: windowPoint,
                    modifierFlags: [],
                    timestamp: downTime,
                    windowNumber: panel.windowNumber,
                    context: nil,
                    eventNumber: eventNumber,
                    clickCount: 1,
                    pressure: 1
                )
            )
            if let passed = controller.handleMonitoredEvent(down) {
                panel.sendEvent(passed)
            }
            try await Task.sleep(nanoseconds: 10_000_000)

            let up = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: .leftMouseUp,
                    location: windowPoint,
                    modifierFlags: [],
                    timestamp: downTime + 0.01,
                    windowNumber: panel.windowNumber,
                    context: nil,
                    eventNumber: eventNumber,
                    clickCount: 1,
                    pressure: 0
                )
            )
            panel.sendEvent(up)
        }

        func reasonDiagnostics(extra: String = "") -> String {
            let field = field(identifier: pullInReasonFieldAccessibilityIdentifier)
            return "activeKey=\(String(describing: model.pullInChoice?.activeReasonKey)), "
                + "activeText=\(String(describing: model.pullInChoice?.activeReasonText)), "
                + "verdicts=\(String(describing: model.pullInChoice?.verdicts)), "
                + "holdsFirstResponder=\(String(describing: field?.holdsFirstResponder)), "
                + "firstResponder=\(String(describing: panel.firstResponder.map { type(of: $0) })), "
                + extra
        }

        /// Lets SwiftUI commit view updates and queued focus retries run.
        func flushUI() async throws {
            for _ in 0..<3 {
                panel.contentView?.layoutSubtreeIfNeeded()
                try await Task.sleep(nanoseconds: 15_000_000)
                await withCheckedContinuation { continuation in
                    DispatchQueue.main.async {
                        continuation.resume()
                    }
                }
            }
            panel.contentView?.layoutSubtreeIfNeeded()
        }

        func tearDown() {
            model.prepareForDismissal()
            panel.orderOut(nil)
            try? FileManager.default.removeItem(at: recordURL)
            try? FileManager.default.removeItem(at: writeFileURL)
        }

        private static func findDraftEditor(in view: NSView?) -> NSTextView? {
            guard let view else { return nil }
            if let textView = view as? NSTextView, textView.isEditable, !textView.isFieldEditor {
                return textView
            }
            for subview in view.subviews {
                if let found = findDraftEditor(in: subview) {
                    return found
                }
            }
            return nil
        }
    }

    private func openPullInCard(
        dryRunName: String,
        draft: String,
        writeName: String = "capture-offer-close-write.json",
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> HostedPanel {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("pull-in-reason-hosted-record-\(UUID().uuidString)")
        let writeFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("pull-in-reason-hosted-write-\(UUID().uuidString)")
        try fixtureText(writeName).write(to: writeFileURL, atomically: true, encoding: .utf8)

        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "BOB_DIR": "/tmp/pull-in-reason-hosted-\(UUID().uuidString)",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                    "FAKE_BOB_CAPTURE_DRY_RUN_STDOUT": try fixtureText(dryRunName),
                    "FAKE_BOB_CAPTURE_WRITE_STDOUT_FILE": writeFileURL.path,
                    "FAKE_BOB_CAPTURE_WRITE_EXIT": "0",
                ]
            ),
            debounceNanoseconds: 0
        )
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let hosted = HostedPanel(
            model: model,
            controller: controller,
            panel: panel,
            recordURL: recordURL,
            writeFileURL: writeFileURL
        )
        controller.show()
        try await waitUntil("draft editor is mounted", file: file, line: line) {
            panel.contentView?.layoutSubtreeIfNeeded()
            return hosted.draftEditor != nil
        }

        model.plainDraft = draft
        model.preview()
        try await waitUntil("preview settles with pull-in offers", file: file, line: line) {
            !model.isPreviewing && model.previewResults.first?.pullIn?.supported == true
        }
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        try await waitUntil("pull-in choice card opens", file: file, line: line) {
            panel.contentView?.layoutSubtreeIfNeeded()
            return model.pullInChoiceVisible
        }
        try await hosted.flushUI()
        return hosted
    }

    private func waitForFocusedField(
        identifier: String,
        in hosted: HostedPanel,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> (CapturePickerFilterNSTextField, NSTextView) {
        try await waitUntil("focused field \(identifier)", file: file, line: line) {
            hosted.panel.contentView?.layoutSubtreeIfNeeded()
            guard let field = hosted.field(identifier: identifier),
                field.holdsFirstResponder,
                field.currentEditor() is NSTextView
            else {
                return false
            }
            return true
        }
        let field = try XCTUnwrap(hosted.field(identifier: identifier), file: file, line: line)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, file: file, line: line)
        return (field, editor)
    }

    @discardableResult
    private func typeReason(
        _ text: String,
        expectedKey: String,
        in hosted: HostedPanel,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> Bool {
        var expected = ""
        for character in text {
            let liveField = try XCTUnwrap(
                hosted.field(identifier: pullInReasonFieldAccessibilityIdentifier),
                file: file,
                line: line
            )
            let editor = try XCTUnwrap(
                liveField.currentEditor() as? NSTextView,
                file: file,
                line: line
            )
            editor.insertText(String(character), replacementRange: editor.selectedRange())
            expected.append(character)
            try await hosted.flushUI()

            let activeKey = hosted.model.pullInChoice?.activeReasonKey
            let detail =
                "after typing '\(character)' (expected '\(expected)'): "
                + "activeReasonKey=\(String(describing: activeKey)), "
                + "verdict=\(String(describing: hosted.model.pullInChoice?.verdicts[expectedKey]))"
            XCTAssertEqual(activeKey, expectedKey, detail, file: file, line: line)
            XCTAssertTrue(liveField.holdsFirstResponder, detail, file: file, line: line)
            XCTAssertEqual(
                hosted.model.pullInChoice?.activeReasonText,
                expected,
                detail,
                file: file,
                line: line
            )
            XCTAssertEqual(
                (liveField.currentEditor() as? NSTextView)?.string,
                expected,
                detail,
                file: file,
                line: line
            )
            if activeKey != expectedKey || !liveField.holdsFirstResponder {
                return false
            }
        }
        return true
    }

    private func waitForClickTarget(
        _ what: String,
        targetID: String,
        in hosted: HostedPanel,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> NSPoint {
        var found: NSPoint?
        try await waitUntil(
            what,
            timeout: timeout,
            file: file,
            line: line,
            condition: {
                hosted.panel.contentView?.layoutSubtreeIfNeeded()
                guard let contentView = hosted.panel.contentView,
                    let target = Self.findClickTarget(id: targetID, in: contentView),
                    !target.isHiddenOrHasHiddenAncestor
                else {
                    return false
                }
                let visible = target.visibleRect.intersection(target.bounds)
                guard !visible.isNull, visible.width > 0, visible.height > 0 else {
                    return false
                }
                let windowPoint = target.convert(
                    NSPoint(x: visible.midX, y: visible.midY),
                    to: nil
                )
                let hitPoint =
                    contentView.superview?.convert(windowPoint, from: nil) ?? windowPoint
                guard contentView.hitTest(hitPoint) === target else {
                    return false
                }
                found = windowPoint
                return true
            },
            diagnostics: {
                guard let contentView = hosted.panel.contentView else {
                    return "panel=\(hosted.panel.frame), contentView=nil"
                }
                let targets = Self.allClickTargets(in: contentView).map { view -> String in
                    let visible = view.visibleRect.intersection(view.bounds)
                    let pt =
                        visible.isNull
                        ? NSPoint.zero
                        : view.convert(NSPoint(x: visible.midX, y: visible.midY), to: nil)
                    let hitPt = contentView.superview?.convert(pt, from: nil) ?? pt
                    let hit =
                        contentView.hitTest(hitPt).map { String(describing: type(of: $0)) }
                        ?? "nil"
                    return "\(view.clickTargetID)@bounds=\(view.bounds) "
                        + "rawVisible=\(view.visibleRect) visible=\(visible) "
                        + "winPt=\(pt) hit=\(hit)"
                }
                return "expected=\(targetID), panel=\(hosted.panel.frame), "
                    + "targets=\(targets.joined(separator: " | "))"
            }
        )
        return try XCTUnwrap(found, "Missing click target for \(what)", file: file, line: line)
    }

    private static func findClickTarget(
        id: String,
        in view: NSView
    ) -> NonFocusingClickNSView? {
        if let target = view as? NonFocusingClickNSView, target.clickTargetID == id {
            return target
        }
        for subview in view.subviews {
            if let found = findClickTarget(id: id, in: subview) {
                return found
            }
        }
        return nil
    }

    private static func allClickTargets(in view: NSView) -> [NonFocusingClickNSView] {
        var result: [NonFocusingClickNSView] = []
        if let target = view as? NonFocusingClickNSView {
            result.append(target)
        }
        for subview in view.subviews {
            result.append(contentsOf: allClickTargets(in: subview))
        }
        return result
    }

    private func waitUntil(
        _ what: String,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @MainActor () -> Bool
    ) async throws {
        try await waitUntil(
            what,
            timeout: timeout,
            file: file,
            line: line,
            condition: condition,
            diagnostics: nil
        )
    }

    private func waitUntil(
        _ what: String,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        condition: @MainActor () -> Bool,
        diagnostics: (@MainActor () -> String)?
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let detail = diagnostics.map { " (\($0()))" } ?? ""
        XCTFail("Timed out waiting for \(what)\(detail)", file: file, line: line)
    }

    private func fakeBobPath() -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func fixtureText(_ name: String) throws -> String {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        return try String(contentsOf: fixtures.appendingPathComponent(name), encoding: .utf8)
    }
}
